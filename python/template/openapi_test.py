import json
from pathlib import Path

import pytest
import models

SCHEMAS = json.loads(Path(__file__).with_name("openapi.json").read_bytes())["components"]["schemas"]


@pytest.mark.parametrize("key, model", [
{%- for resource in path_resources %}
{%- for operation in ['create', 'update', 'replace'] if operation in resource.operations %}
    ("{{ operation | capitalize }}.{{ resource.name }}", models.{{ resource.name ~ 'Update' if operation == 'update' else 'Base' ~ resource.name }}),
{%- endfor %}
{%- endfor %}
])
def test_request_schema_matches_pydantic(key, model):
    schema = model.model_json_schema()
    # Pydantic adds display titles and an internal default for missing PATCH fields.
    schema.pop("title", None)
    for field in schema["properties"].values():
        field.pop("title", None)
        field.pop("default", None)
    assert schema == {k: v for k, v in SCHEMAS[key].items() if k != "$schema"}


@pytest.mark.parametrize("key, model", [
{%- for resource in path_resources if resource.has_dto %}
    ("Record.{{ resource.name }}", models.{{ resource.name }}Response),
{%- endfor %}
])
def test_response_fields_match_pydantic(key, model):
    schema = model.model_json_schema()
    assert SCHEMAS[key]["properties"].keys() == schema["properties"].keys()
    assert set(SCHEMAS[key]["required"]) == set(schema["required"])
