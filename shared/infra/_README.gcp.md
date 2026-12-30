## Google Cloud

```
client ──x-api-key──▶ API Gateway ──ID token──▶ Cloud Run function ──IAM──▶ Firestore
```

Terraform imports the OpenAPI 3.1 contract into API Gateway. It replaces the relative server URL with
a Google backend that forwards the full request path to the function using the gateway identity.

API Gateway publishes only the configured methods and paths, without a prefix. The API key is
restricted to the gateway's managed service. It identifies a calling project and does not authenticate
a user. The gateway allows `GET /openapi.json`{% if health_endpoint %} and `GET /{{ health_endpoint }}`{% endif %} without a key.
The gateway's service account has `roles/run.invoker` on the function. Direct calls to the
function URL require IAM, including OpenAPI{% if health_endpoint %} and health{% endif %}. Check inherited invoker
grants if you need the gateway to be the sole caller.

The function sends outbound traffic through a dedicated VPC subnet with Private Google Access.
The subnet defaults to `10.20.0.0/16`. Set `network.address_space` to change it. There is no Cloud NAT,
so add an egress path if your app calls external services. The runtime service account has
`roles/datastore.user` scoped to the stack's own Firestore Native database. Firestore creates a
collection on first write. Resources sharing a container use the same collection. Add other databases
with `database.databases` (for example, `reporting: {}` under that key). The runtime gets no grant on them.

### Stack settings

- Pick a region that supports API Gateway, Cloud Run functions and Firestore, such as `us-central1`.
- `compute.hosting` is `cloud_run_function`. Set `compute.sku` to `256Mi`, `512Mi`, `1Gi`, `2Gi`,
  `4Gi` or `8Gi`. The default scaling range is `min_instances: 0` to `max_instances: 100`.
- Keep `database.capacity: serverless`, `gateway.sku: standard` and `gateway.capacity: 1`.
  Google manages scaling for both services.

### One-time setup

1. Choose a billing-enabled project for each environment. Enable the Service Usage and Cloud Resource
   Manager APIs before the first plan. Terraform enables the application APIs. Use separate projects
   for isolation, especially for production.
2. Create a globally unique, private Cloud Storage bucket for state. Set `terraform.backend.gcs.bucket`
   in `stacks/catalog/defaults.yaml` to its name. Enable object versioning and uniform bucket-level
   access. Atmos selects a workspace per stage. To isolate state buckets, override that same field in
   each deploy stack. State contains the API key. Limit access to trusted operators and the deployment
   identity, which needs Storage Object Admin on its state bucket.
3. For GitHub Actions, set up [Workload Identity Federation](https://cloud.google.com/iam/docs/workload-identity-federation-with-deployment-pipelines#github-actions)
   and grant the repository principal `roles/iam.workloadIdentityUser` on the deployment service account.
   Restrict the provider to your organization and repository and restrict production access to protected
   branches. Allow only deployments from those branches to impersonate the deployer. Configure the GitHub environments with `GCP_PROJECT_ID`, `GCP_WORKLOAD_IDENTITY_PROVIDER`
   (full provider resource name) and `GCP_SERVICE_ACCOUNT` (email). In the first environment set
   `GCP_PLAN_SERVICE_ACCOUNT` to a separate service account with read access and permission to
   acquire and release state locks. Grant federation to that identity for reviewed pull requests.
   Require approval before running plans because pull requests can change Terraform and read state.
4. The deployer needs access to enable APIs, manage project IAM bindings and service accounts, act as
   the build, runtime and gateway identities, and administer the VPC and firewall, source bucket,
   Firestore databases, Cloud Run functions, Cloud Run IAM, API Gateway and API keys. Grant these
   permissions only in the target project.

Run `bash infra/scripts/prepare-function.sh` from the project root before each local plan or deployment.
It requires Bash and rsync{% if language == 'python' %}, plus Make and uv for `make requirements`{% elif language == 'go' %}, plus Go for `go mod tidy`{% endif %}.
It stages the function files under `infra/.function/`. Update the script when adding source directories.
Terraform archives that directory, uploads the content-addressed ZIP to a private versioned bucket and
deploys the function through Cloud Build. The workflow runs these steps automatically.
Use Cloud Logging for gateway requests, function logs, build logs and VPC flow logs.

### Checkov exceptions

- `CKV_GCP_124` allows API Gateway to reach the function's HTTPS endpoint. Cloud Run checks the
  gateway identity on every invocation.
- `CKV_GCP_62` skips legacy bucket access logs for the source archive. Enable Cloud Audit Logs
  Data Access for Cloud Storage in the project if you need object read and write logs.
