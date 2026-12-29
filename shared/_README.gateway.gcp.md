With [the infrastructure](#deploy-with-the-infrastructure), call the API Gateway URL without an
`/api` prefix. Send the `x-api-key` header on resource routes{% if health_endpoint %}. The gateway allows
`GET /{{ health_endpoint }}` without a key{% endif %}. Direct function calls require a Cloud Run Invoker identity token.
