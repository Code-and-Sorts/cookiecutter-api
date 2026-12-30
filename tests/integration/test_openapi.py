"""Exercise the contract the deployed API gives to clients, including partial resources."""

import json

import pytest
import yaml
from jsonschema import Draft202012Validator, FormatChecker

from api import BODY_OPERATIONS, ITEM_OPERATIONS, OPERATIONS, ROUTES, unique_name
from test_validation import INVALID_BODIES


@pytest.fixture(scope="module")
def description(api, pytestconfig):
    response = api.http.get("/openapi.json")
    assert response.status_code == 200, response.text
    assert response.headers["content-type"].split(";")[0] == "application/json"
    document = response.json()
    assert document == yaml.safe_load((pytestconfig.option.project_dir / "openapi.yaml").read_text(encoding="utf-8"))
    assert document["openapi"].startswith("3.1.")
    return document


def schema_validator(document, content):
    # Resolve local references against the served document, including refs inside array items.
    schema = content["application/json"]["schema"]
    return Draft202012Validator(document, format_checker=FormatChecker()).evolve(schema=schema)


def test_metadata_routes(description, api, project):
    paths = description["paths"]
    expected = {"/openapi.json"}
    if project.health_endpoint:
        health = f"/{project.health_endpoint}"
        expected.add(health)
        content = paths[health]["get"]["responses"]["200"]["content"]
        schema_validator(description, content).validate(api.http.get(health).json())
    for path in expected:
        assert paths[path].keys() == {"get"}
    for resource in project.resources:
        for operation in resource.operations:
            expected.add(operation_path(resource, operation))
    assert paths.keys() == expected


def operation_path(resource, operation):
    _, item = ROUTES[operation]
    return "/" + resource.endpoint + ("/{id}" if item else "")


@pytest.mark.each_operation(*OPERATIONS)
def test_documented_operation(description, api, resource, operation, make_record):
    method, item = ROUTES[operation]
    path = operation_path(resource, operation)
    entry = description["paths"][path][method.lower()]
    item_id = make_record(resource, user_id="owner")["id"] if item else None
    if operation == "list":
        make_record(resource)
    kwargs = {}
    if operation in BODY_OPERATIONS:
        body = {"name": unique_name(resource)}
        validator = schema_validator(description, entry["requestBody"]["content"])
        validator.validate(body)
        assert validator.is_valid({}) == (operation == "update")
        # The same cases are sent to the real validators by test_validation.
        for key, raw in INVALID_BODIES.items():
            if key not in ("malformed", "empty"):
                assert not validator.is_valid(json.loads(raw)), key
        kwargs["json"] = body
    else:
        assert "requestBody" not in entry

    response = api.send(operation, resource, item_id, user_id="caller", **kwargs)
    assert response.status_code == (201 if operation == "create" else 200), response.text
    if operation == "list":
        assert response.json(), "Expected a record to exercise the array item schema"
    content = entry["responses"][str(response.status_code)]["content"]
    schema_validator(description, content).validate(response.json())


def test_disabled_operation_is_undocumented(description, resource, disabled_operation):
    method, _ = ROUTES[disabled_operation]
    path = operation_path(resource, disabled_operation)
    assert method.lower() not in description["paths"].get(path, {})


@pytest.mark.each_operation(*ITEM_OPERATIONS)
def test_documented_not_found(description, api, resource, operation):
    response = api.send(operation, resource)
    check_error(description, resource, operation, response, 404)


@pytest.mark.each_operation(*BODY_OPERATIONS)
def test_documented_bad_request(description, api, resource, operation, make_record):
    item_id = None if operation == "create" else make_record(resource)["id"]
    response = api.send(operation, resource, item_id, json={"name": ""})
    check_error(description, resource, operation, response, 400)


def check_error(description, resource, operation, response, status):
    assert response.status_code == status, response.text
    method, _ = ROUTES[operation]
    path = operation_path(resource, operation)
    entry = description["paths"][path][method.lower()]["responses"][str(status)]
    name = entry["$ref"].removeprefix("#/components/responses/")
    content = description["components"]["responses"][name]["content"]
    schema_validator(description, content).validate(response.json())
