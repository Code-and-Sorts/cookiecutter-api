"""Compare generated API contracts before linting one copy of each distinct document."""

import json
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory

import yaml
from copier import run_copy

from copier_config import REPOSITORY, default
from render_template import FIXTURES


def check_sam(project: Path, paths: dict, handlers: dict):
    # SAM uses CloudFormation tags. BaseLoader reads the route strings without evaluating them.
    (template,) = project.rglob("template.yaml")
    sam = yaml.load(template.read_text(encoding="utf-8"), Loader=yaml.BaseLoader)
    default_key = sam["Globals"]["Api"]["Auth"]["ApiKeyRequired"]
    registered = {}
    for function in sam["Resources"].values():
        if function["Type"] != "AWS::Serverless::Function":
            continue
        for event in function["Properties"]["Events"].values():
            if event["Type"] == "Api":
                route = event["Properties"]
                key = (route["Path"], route["Method"].lower())
                assert key not in registered, (project, key)
                if handlers:
                    operation_id = paths[key[0]][key[1]]["operationId"]
                    target = handlers.get(operation_id, handlers.get(None))
                    assert target == function["Properties"]["Handler"], (project, key, target)
                registered[key] = route.get("Auth", {}).get("ApiKeyRequired", default_key) == "true"
    expected = {
        (path, method): operation.get("security") != []
        for path, entry in paths.items()
        for method, operation in entry.items() if method != "parameters"
    }
    assert registered == expected, (project, registered.items() ^ expected.items())


def check_document(project: Path, cloud: str, infrastructure: bool) -> dict:
    spec = yaml.safe_load((project / "openapi.yaml").read_text(encoding="utf-8"))
    (packaged,) = project.rglob("openapi.json")
    assert spec == json.loads(packaged.read_text(encoding="utf-8")), project
    assert spec["openapi"].startswith("3.1."), project
    credential = spec["components"]["securitySchemes"]["Credential"]
    if cloud == "gcp" and not infrastructure:
        assert credential["type"] == "http" and credential["scheme"] == "bearer", project
    else:
        key = "x-functions-key" if cloud == "azure" and not infrastructure else "x-api-key"
        assert credential == {"type": "apiKey", "name": key, "in": "header"}, project
    answers = yaml.safe_load((project / ".copier-answers.yml").read_text(encoding="utf-8"))
    methods = {
        "list": "get", "get_by_id": "get", "create": "post",
        "update": "patch", "replace": "put", "delete": "delete",
    }
    expected = {("/openapi.json", "get")}
    if health := answers.get("health_endpoint"):
        expected.add((f"/{health}", "get"))
    for resource in answers["resources"]:
        for op in resource["operations"]:
            suffix = "" if op in ("list", "create") else "/{id}"
            expected.add((f"/{resource['endpoint']}{suffix}", methods[op]))
    actual = {(path, key) for path, item in spec["paths"].items() for key in item if key != "parameters"}
    assert expected == actual, (project, expected ^ actual)
    for path, method in actual:
        operation = spec["paths"][path][method]
        if cloud == "gcp" and not infrastructure:
            assert {"401", "403"} <= operation["responses"].keys(), (project, path)
        public = path in ("/openapi.json", f"/{health}") and (infrastructure or cloud != "gcp")
        assert operation.get("security", spec["security"]) == ([] if public else [{"Credential": []}]), (project, path)
    ids = [spec["paths"][path][method]["operationId"] for path, method in actual]
    assert len(ids) == len(set(ids)), project
    handlers = {}
    if infrastructure:
        catalog = yaml.safe_load((project / "infra/stacks/catalog/api.yaml").read_text(encoding="utf-8"))
        config = catalog["components"]["terraform"]["api"]["vars"]
        assert not {"routes", "health_endpoint"}.intersection(config.get("gateway", {})), project
        if cloud == "aws":
            functions = config["compute"]["runtime"]["handlers"]
            handlers = {f.get("operation_id"): f["handler"] for f in functions.values()}
            assert len(handlers) == len(functions) and handlers.keys() in ({None}, set(ids)), project
    if cloud == "aws":
        check_sam(project, spec["paths"], handlers)
    return spec


def main():
    languages = yaml.safe_load((REPOSITORY / "copier.yml").read_text())["language"]["choices"]
    with TemporaryDirectory() as output:
        documents = []
        for service, options in default("infra_clouds").items():
            cloud = options["slug"]
            cases = [("single", False), ("multi", False), ("edge", False), ("single", True)]
            if cloud == "aws":
                cases.append(("edge", True))  # Check Lambda bindings for every operation, including PUT.
            for fixture, infra in cases:
                name = f"{cloud}-{fixture}{'-infra' if infra else ''}"
                data = {"cloud_service": service, "include_infrastructure": infra}
                if fixture != "single":
                    data.update(yaml.safe_load((FIXTURES / f"{fixture}-resources.yml").read_text()))
                if fixture == "multi":
                    data["project_description"] = "Café 🍊"
                reference = None
                for language in languages.values():
                    project = Path(output) / name / language
                    run_copy(
                        str(REPOSITORY), project, vcs_ref="HEAD", data={**data, "language": language},
                        defaults=True, unsafe=True, quiet=True,
                    )
                    spec = check_document(project, cloud, infra)
                    if reference is None:
                        reference = spec
                        documents.append(project / "openapi.yaml")
                    else:
                        assert spec == reference, f"{name} differs for {language}"
        subprocess.run(
            ["npx", "--yes", "@redocly/cli@2.99.0", "lint", "--extends=spec", *documents],
            check=True,
        )


if __name__ == "__main__":
    main()
