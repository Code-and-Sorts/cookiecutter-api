## AWS

```
client ──x-api-key──▶ API Gateway ──proxy event──▶ Lambda ──VPC endpoint──▶ DynamoDB
```

Use the `api_url` output as the base URL. It includes the stage. The regional REST API exposes only
the configured operations, with `{id}` on item routes. Resource routes require the usage plan's API key
in `x-api-key`. The gateway allows `GET /openapi.json`{% if health_endpoint %} and `GET /{{ health_endpoint }}`{% endif %} without a key. Keys identify clients for usage
tracking. Add an authorizer if you need authenticated users.

Terraform builds an OpenAPI 3.0.3 import for the REST API from the 3.1 contract. It sets the API key
requirement per operation and adds Lambda proxy integrations. The application validates request bodies.

{% if language == 'dotnet' -%}
The deployment creates one function per operation, including OpenAPI{% if health_endpoint %} and health{% endif %}.
The functions share a ZIP. Each entry in `compute.runtime.handlers` pairs the OpenAPI `operation_id`
with the Lambda Annotations `handler` in `{{ project_class_name }}.Api/template.yaml`.
Keep the map keys stable when changing an operation ID so Terraform keeps the same function.
{% else -%}
One Lambda function handles every route, with the same entry point as `template.yaml`.
{% endif -%}
Use SAM for local runs. Deploy through Atmos to keep Terraform in charge of the API, tables and code.

### One-time setup

1. In the state account, create a private, versioned S3 bucket in `{{ infra_region }}`. Set its globally
   unique name in `stacks/catalog/defaults.yaml`. Keep encryption and `use_lockfile` enabled. Atmos
   selects a workspace for each stage. Grant the roles below bucket listing and access to their state
   and lock objects, including deletion of the lock. See the
   [S3 backend permissions](https://developer.hashicorp.com/terraform/language/backend/s3#permissions-required).
   Restrict state access because the API key is in state.
2. In each target account and region, [configure API Gateway's CloudWatch Logs role](https://docs.aws.amazon.com/apigateway/latest/developerguide/set-up-logging.html)
   before the first deploy. This setting is shared by all REST APIs in that region, so individual stacks
   leave it under account administration.
3. Configure [GitHub OIDC federation](https://docs.github.com/actions/deployment/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services)
   with audience `sts.amazonaws.com`. Restrict each role's trust to your repository and GitHub
   environment. Set the environment variable `AWS_DEPLOY_ROLE_ARN` for each GitHub environment
   and `AWS_PLAN_ROLE_ARN` for the first one. The plan role needs read access and state locking.
   The deployment role also needs to manage Lambda, API Gateway, DynamoDB, VPC resources, log
   groups and the two service roles, including passing those roles to Lambda and VPC Flow Logs.
   Protect environments with required reviewers and restrict deployment to trusted branches.
   Review pull request changes before allowing access to state or credentials.

### Stack settings

- `compute.hosting: lambda`. Choose `128Mi`, `256Mi`, `512Mi`, `1024Mi`, `2048Mi`, `4096Mi`,
  `8192Mi` or `10240Mi` for `compute.sku`. A positive `max_instances` reserves concurrency per
  function. The default `-1` uses the shared pool.
- `database.capacity: serverless` uses on-demand billing. With `provisioned`, `throughput` sets both
  read and write capacity units per table (default 5). Each unique container gets a table with a
  string `id` partition key and point-in-time recovery. The stack prefixes table names and passes
  them to the function in `DYNAMODB_TABLE_NAME_*`. `database.databases` adds groups of tables
  outside the API's permissions, each with its own `containers` and optional `throughput`.
- Keep `gateway.sku: regional` and `gateway.capacity: 1`. API Gateway manages scaling.
- `network.address_space` defaults to `10.20.0.0/16`. The function runs in two private subnets.
  The security group allows HTTPS to the regional DynamoDB prefix list. The execution role
  grants GetItem, PutItem and Scan on the API tables through the VPC endpoint. There is no NAT.
  External services, including external telemetry collectors, need additional network access.

### Packaging and operations

Run `bash infra/scripts/prepare-function.sh` from the project root before a local plan or apply.
Use Bash and rsync with {% if language == 'python' %}Make and uv. The script reuses SAM's Make target to install Linux wheels{% elif language == 'typescript' %}Node.js {{ runtime.node }} and Corepack. The build runs Yarn and then focuses the workspace on production dependencies. Run `yarn install` to restore development dependencies{% elif language == 'go' %}Go {{ runtime.go }}. The script builds a Linux amd64 `bootstrap`{% else %}the .NET {{ runtime.dotnet }} SDK. The script publishes for Linux x64{% endif %}.
Terraform zips `infra/.function/` and redeploys on a content hash change. GitHub Actions prepares
the package automatically. The `function_names` output maps handlers to CloudWatch log groups
under `/aws/lambda/`. Gateway access logs and rejected VPC flows use `/aws/apigateway/` and
`/aws/vpc/`. API Gateway and Lambda use X-Ray tracing.

### Checkov exceptions

- `CKV_AWS_116` covers asynchronous invocation failures. This API uses synchronous Lambda proxy calls.
- `CKV_AWS_119`, `CKV_AWS_158` and `CKV_AWS_173` require customer-managed keys. DynamoDB,
  CloudWatch Logs and Lambda use service-managed encryption. The generated environment contains no secrets.
- `CKV_AWS_120` and `CKV_AWS_225` request stage and method caching. Caching can serve stale data after writes.
- `CKV_AWS_272` requires an AWS Signer profile and signing process. The workflow deploys the built ZIP directly.
- `CKV_AWS_394` requests fixed zone IDs. The component chooses the first two available standard zones
  in the target account. Review subnet replacements if zone availability changes.
- `CKV2_AWS_29` requires a WAF. Attach a web ACL suited to your traffic if needed.
- `CKV2_AWS_51` covers client certificates for HTTP backends. API Gateway invokes Lambda through IAM.
