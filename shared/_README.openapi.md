## OpenAPI

[openapi.yaml](openapi.yaml) describes the enabled operations, request and response schemas,
authentication and optional health check. Read the same OpenAPI 3.1 document as JSON at
`GET {{ '/api' if cloud_service == 'Azure Function App' else '' }}/openapi.json`{% if cloud_service == 'AWS Lambda' %} relative to the API Gateway stage URL{% endif %}.
{% if cloud_service == 'GCP Cloud Function' and not include_infrastructure -%}
The deployed function requires an invoker identity token for this route too.
{% else -%}
This endpoint is public. Keep secrets out of the description and examples.
{% endif %}
To preview the specification locally, run this command from the project root and open `redoc-static.html`.

```sh
npx @redocly/cli@2.99.0 build-docs openapi.yaml
```

Copier generates [the packaged JSON]({{ project_class_name ~ '.Api/' if language == 'dotnet' else '' }}openapi.json) alongside the YAML.
If you edit the YAML after generation, refresh the JSON and rebuild before deploying.

```sh
npx @redocly/cli@2.99.0 bundle openapi.yaml --output {{ project_class_name ~ '.Api/' if language == 'dotnet' else '' }}openapi.json
```
