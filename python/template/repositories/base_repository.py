import uuid
{%- if cloud_service == 'Azure Function App' %}
from azure.core import MatchConditions
from azure.cosmos.aio import ContainerProxy
from azure.cosmos.exceptions import CosmosAccessConditionFailedError, CosmosResourceNotFoundError
{%- endif %}
{%- if cloud_service == 'GCP Cloud Function' %}
from google.api_core.retry_async import AsyncRetry
from google.cloud.firestore import DELETE_FIELD, AsyncCollectionReference, DocumentSnapshot, FieldFilter, LastUpdateOption
from google.cloud.firestore_v1.field_path import FieldPath
{%- endif %}
{%- if cloud_service == 'AWS Lambda' %}
from contextlib import asynccontextmanager
from datetime import datetime, timedelta
import aioboto3
from boto3.dynamodb.conditions import Attr
from botocore.config import Config
from botocore.exceptions import ClientError
{%- endif %}
from typing import ClassVar, List
from models import BaseResponse, generate_utc_timestamp
from errors import NotFoundError

type _Version = {{ "DocumentSnapshot" if cloud_service == "GCP Cloud Function" else "str" }}

_CREATION_FIELDS = ("createdTimestamp", "createdBy")


def _user_fields(user_id: str | None, *fields: str) -> dict:
    return {field: user_id for field in fields} if user_id else {}
{%- if cloud_service == 'GCP Cloud Function' %}

# The SDK retries for up to 300 s by default; keep each call inside the request deadline.
FIRESTORE_CALL_OPTIONS = {
    "retry": AsyncRetry(initial=0.1, maximum=1.0, multiplier=2.0, timeout=5.0),
    "timeout": 3.0,
}
{%- endif %}
{%- if cloud_service == 'AWS Lambda' %}

# Keep each DynamoDB call inside the request deadline.
DYNAMODB_CONFIG = Config(
    connect_timeout=1,
    read_timeout=2,
    retries={"total_max_attempts": 2, "mode": "standard"},
)
{%- endif %}


class BaseRepository[ResponseT: BaseResponse]:
    """Protected so each resource repository exposes only its enabled operations."""

    resource_name: ClassVar[str]
    response_model: ClassVar[type[BaseResponse]]
{%- if cloud_service == 'Azure Function App' %}

    def __init__(self, container_client: ContainerProxy):
        self.container_client = container_client
{%- endif %}
{%- if cloud_service == 'GCP Cloud Function' %}

    def __init__(self, collection: AsyncCollectionReference):
        self.collection = collection
{%- endif %}
{%- if cloud_service == 'AWS Lambda' %}

    def __init__(self, session: aioboto3.Session, table_name: str, region: str):
        self.session = session
        self.table_name = table_name
        self.region = region

    @asynccontextmanager
    async def _table(self):
        async with self.session.resource("dynamodb", region_name=self.region, config=DYNAMODB_CONFIG) as dynamodb:
            yield await dynamodb.Table(self.table_name)
{%- endif %}

    def _not_found(self, item_id: str) -> NotFoundError:
        return NotFoundError.for_item(self.resource_name, item_id)

    async def _get_stored(self, item_id: str, *, for_write: bool = False) -> tuple[dict, _Version]:
{%- if cloud_service == 'Azure Function App' %}
        query = "SELECT * FROM c WHERE c.id = @id AND c.isDeleted = false"
        parameters = [
            { "name": "@id", "value": item_id }
        ]
        async for item in self.container_client.query_items(
            query=query,
            parameters=parameters
        ):
            return item, item["_etag"]

        raise self._not_found(item_id)
{%- endif %}
{%- if cloud_service == 'GCP Cloud Function' %}
        doc = await self.collection.document(item_id).get(**FIRESTORE_CALL_OPTIONS)
        if not doc.exists:
            raise self._not_found(item_id)

        data = doc.to_dict()
        if data.get('isDeleted', False):
            raise self._not_found(item_id)

        return data, doc
{%- endif %}
{%- if cloud_service == 'AWS Lambda' %}
        async with self._table() as table:
            response = await table.get_item(Key={"id": item_id}, ConsistentRead=for_write)
        item = response.get("Item")

        if not item or item.get("isDeleted", False):
            raise self._not_found(item_id)

        return item, item["updatedTimestamp"]
{%- endif %}

    async def _write(self, record: dict, version: _Version | None = None) -> None:
        """Only create omits the version captured by the read."""
{%- if cloud_service == 'Azure Function App' %}
        if version is None:
            await self.container_client.upsert_item(record)
        else:
            await self.container_client.replace_item(
                record["id"], record, etag=version, match_condition=MatchConditions.IfNotModified
            )
{%- endif %}
{%- if cloud_service == 'GCP Cloud Function' %}
        ref = self.collection.document(record["id"])
        if version is None:
            await ref.create(record, **FIRESTORE_CALL_OPTIONS)
            return
        fields = {FieldPath(key).to_api_repr(): value for key, value in record.items()}
        for key in version.to_dict().keys() - record.keys():
            fields[FieldPath(key).to_api_repr()] = DELETE_FIELD
        await ref.update(fields, option=LastUpdateOption(version.update_time), **FIRESTORE_CALL_OPTIONS)
{%- endif %}
{%- if cloud_service == 'AWS Lambda' %}
        async with self._table() as table:
            if version is None:
                await table.put_item(Item=record, ConditionExpression="attribute_not_exists(id)")
                return
            # The timestamp doubles as the version, even for two writes in one millisecond.
            if record["updatedTimestamp"] <= version:
                next_time = datetime.fromisoformat(version) + timedelta(milliseconds=1)
                record["updatedTimestamp"] = next_time.isoformat(timespec="milliseconds").replace("+00:00", "Z")
            await table.put_item(
                Item=record,
                ConditionExpression="updatedTimestamp = :version AND (attribute_not_exists(isDeleted) OR isDeleted = :live)",
                ExpressionAttributeValues={":version": version, ":live": False},
            )
{%- endif %}

    async def _get_by_id(self, item_id: str) -> ResponseT:
        stored, _ = await self._get_stored(item_id)
        return self.response_model.model_validate(stored)

    async def _get_list(self, limit: int) -> List[ResponseT]:
        limit = int(limit)
{%- if cloud_service == 'Azure Function App' %}
        query = f"SELECT * FROM c WHERE c.isDeleted = false OFFSET 0 LIMIT {limit}"
        items = [
            self.response_model.model_validate(item)
            async for item in self.container_client.query_items(query=query)
        ]
        return items
{%- endif %}
{%- if cloud_service == 'GCP Cloud Function' %}
        query = self.collection.where(filter=FieldFilter("isDeleted", "==", False)).limit(limit)
        items = []
        async for doc in query.stream(**FIRESTORE_CALL_OPTIONS):
            items.append(self.response_model.model_validate(doc.to_dict()))
        return items
{%- endif %}
{%- if cloud_service == 'AWS Lambda' %}
        # Scan's Limit counts items before the filter applies, so page until enough are found.
        items = []
        filter_exp = Attr("isDeleted").eq(False) | Attr("isDeleted").not_exists()
        async with self._table() as table:
            response = await table.scan(FilterExpression=filter_exp, Limit=limit)
            items.extend(response.get("Items", []))

            while response.get("LastEvaluatedKey") and len(items) < limit:
                response = await table.scan(
                    FilterExpression=filter_exp,
                    Limit=limit - len(items),
                    ExclusiveStartKey=response["LastEvaluatedKey"]
                )
                items.extend(response.get("Items", []))

        return [self.response_model.model_validate(item) for item in items[:limit]]
{%- endif %}

    async def _create(self, fields: dict, user_id: str | None = None) -> ResponseT:
        now = generate_utc_timestamp()
        record = {
            "id": str(uuid.uuid4()),
            **fields,
            "isDeleted": False,
            "createdTimestamp": now,
            "updatedTimestamp": now,
            **_user_fields(user_id, "createdBy", "updatedBy"),
        }
        await self._write(record)
        return self.response_model.model_validate(record)

    async def _update(self, item_id: str, changes: dict, user_id: str | None = None) -> ResponseT:
        stored, version = await self._get_stored(item_id, for_write=True)
        record = {
            **{key: value for key, value in stored.items() if key != "updatedBy"},
            **changes,
            "id": item_id,
            "updatedTimestamp": generate_utc_timestamp(),
            **_user_fields(user_id, "updatedBy"),
        }
        await self._write(record, version)
        return self.response_model.model_validate(record)

    async def _replace(self, item_id: str, fields: dict, user_id: str | None = None) -> ResponseT:
        stored, version = await self._get_stored(item_id, for_write=True)
        now = generate_utc_timestamp()
        record = {
            "id": item_id,
            **fields,
            "isDeleted": False,
            "createdTimestamp": now,
            **{field: stored[field] for field in _CREATION_FIELDS if stored.get(field)},
            "updatedTimestamp": now,
            **_user_fields(user_id, "updatedBy"),
        }
        await self._write(record, version)
        return self.response_model.model_validate(record)

    async def _delete(self, item_id: str, user_id: str | None = None) -> None:
{%- if cloud_service == 'Azure Function App' %}
        operations: list[dict] = [
            { 'op': 'set', 'path': '/isDeleted', 'value': True },
            { 'op': 'set', 'path': '/updatedTimestamp', 'value': generate_utc_timestamp() },
            # Remove fails on a missing path, so an anonymous delete sets updatedBy first.
            { 'op': 'set', 'path': '/updatedBy', 'value': user_id or "" },
        ]
        if not user_id:
            operations.append({ 'op': 'remove', 'path': '/updatedBy' })
        try:
            await self.container_client.patch_item(
                item=item_id,
                partition_key=item_id,
                patch_operations=operations,
                filter_predicate="from c WHERE c.isDeleted = false"
            )
        except CosmosAccessConditionFailedError:
            # 412: the filter predicate failed, so the item is already deleted.
            raise self._not_found(item_id) from None
        except CosmosResourceNotFoundError as error:
            # A missing database/container is a 500: it has a sub-status, or read() raises (emulator).
            if error.sub_status:
                raise
            await self.container_client.read()
            raise self._not_found(item_id) from None
{%- endif %}
{%- if cloud_service == 'GCP Cloud Function' %}
        doc_ref = self.collection.document(item_id)
        doc = await doc_ref.get(**FIRESTORE_CALL_OPTIONS)

        if not doc.exists or doc.to_dict().get('isDeleted', False):
            raise self._not_found(item_id)

        await doc_ref.update(
            {'isDeleted': True, 'updatedTimestamp': generate_utc_timestamp(), 'updatedBy': user_id or DELETE_FIELD},
            option=LastUpdateOption(doc.update_time),
            **FIRESTORE_CALL_OPTIONS
        )
{%- endif %}
{%- if cloud_service == 'AWS Lambda' %}
        update = "SET isDeleted = :val, updatedTimestamp = :updated"
        values = {":val": True, ":false": False, ":updated": generate_utc_timestamp()}
        if user_id:
            update += ", updatedBy = :user"
            values[":user"] = user_id
        else:
            update += " REMOVE updatedBy"
        try:
            async with self._table() as table:
                await table.update_item(
                    Key={"id": item_id},
                    UpdateExpression=update,
                    ConditionExpression="attribute_exists(id) AND (attribute_not_exists(isDeleted) OR isDeleted = :false)",
                    ExpressionAttributeValues=values
                )
        except ClientError as error:
            if error.response["Error"]["Code"] == "ConditionalCheckFailedException":
                raise self._not_found(item_id) from None
            raise
{%- endif %}
