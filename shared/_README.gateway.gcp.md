With [the infrastructure](#deploy-with-the-infrastructure), call the API Gateway URL without an
`/api` prefix. Send the `x-api-key` header on resource routes. The gateway allows
`GET /openapi.json`{% if health_endpoint %} and `GET /{{ health_endpoint }}`{% endif %} without a key. Direct function calls require a Cloud Run Invoker identity token.
