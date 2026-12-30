{%- set stacks = path_environments | map(attribute='name') | list -%}
# Infrastructure

[Atmos](https://atmos.tools/) stacks and a Terraform component that deploy {{ project_name }} to {{ infra_cloud.name }}.
Every stack (environment) gets the same resources. Only its region and tiers differ. Send the API key in the
`x-api-key` header for resource routes. The gateway allows public access to the OpenAPI description{% if health_endpoint %} and health check{% endif %}.

## Layout

```
infra/
├── atmos.yaml
├── stacks/
│   ├── catalog/defaults.yaml      # Terraform state backend and shared tags
│   ├── catalog/api.yaml           # the api component: runtime, app settings and containers
│   └── deploy/<stage>.yaml        # one stack per environment: region and tiers
└── components/terraform/api/      # the Terraform component, with its tests in tests/
```

Run Atmos from `infra/`. The `api` component takes the same variables on every cloud: `name`, `stage`, `region`,
`owner`, `network`, `compute` (`hosting`, `sku`, `runtime`, scaling, `app_settings`), `database` (`capacity`,
{% if cloud_service != 'GCP Cloud Function' %}`throughput`, {% endif %}`containers`, `databases`, `delete_lock`) and `gateway` (`sku`, `capacity`).

## Gateway routes

Terraform reads [the generated OpenAPI contract](../openapi.yaml) from the project root at plan time.
The paths, HTTP methods and optional health check come from this document for every stack. Change
`resources` or `health_endpoint` in Copier and regenerate to update the code and contract together.
For manual edits, keep the handlers and [packaged JSON](../README.md#openapi) in sync before deploying.
The plan rejects anonymous resource operations. Only the description and optional health GET may omit the key.

## Stacks

| Stack | Region | Hosting | SKU | Database | Gateway |
|---|---|---|---|---|---|
{%- for e in path_environments %}
| `{{ e.name }}` | {{ e.region }} | {{ e.compute_hosting }} | {{ e.compute_sku }} | {{ e.database_capacity }}{% if e.database_throughput %} ({{ e.database_throughput }}){% endif %} | {{ e.gateway_sku }} ×{{ e.gateway_capacity }} |
{%- endfor %}

Change a stack's tiers in `stacks/deploy/<stage>.yaml`, or add a stack by copying one. `database.delete_lock`
also stops deletes from outside Terraform, such as the portal, and is on by default for a stack named `prod`.

{% if cloud_service == 'Azure Function App' -%}
`database.databases` adds databases beside the API's own, which is named after the project and holds
`database.containers`. Each has its own `containers` and `throughput` (default `database.throughput`) and shares the
stack's capacity; the API only reads its own database. Each container has a `name` and a `partition_key`: one path
(default `/id`), or two or three paths for a hierarchical key. Keep `/id` on the API's own containers, which it reads
and writes by id. In `stacks/deploy/<stage>.yaml`, or in `stacks/catalog/api.yaml` for every stack:

```yaml
components:
  terraform:
    api:
      vars:
        database:
          databases:
            reporting:
              throughput: 1000
              containers:
                - name: events
                  partition_key: ["/tenantId", "/userId"]
```
{% endif -%}

`.github/workflows/deploy.yml` plans `{{ stacks[0] }}` on pull requests, and on `main` deploys
{% for s in stacks %}`{{ s }}`{{ ' then ' if not loop.last }}{% endfor %}. Each job applies the stack and deploys the code{% if health_endpoint %}, then calls the health check{% endif %}. Each stack is a GitHub environment
holding the deployment identity's variables (see the one-time setup below); add required reviewers to the stacks
that need an approval.

## Run it yourself

With [Atmos](https://atmos.tools/install/) and Terraform installed and signed in to {{ infra_cloud.name }}:

```console
{%- if cloud_service == 'GCP Cloud Function' %}
export GOOGLE_PROJECT=your-project-id
gcloud auth application-default login
bash infra/scripts/prepare-function.sh
{%- elif cloud_service == 'AWS Lambda' %}
export AWS_PROFILE=your-profile
bash infra/scripts/prepare-function.sh
{%- endif %}
cd infra
{%- if cloud_service == 'Azure Function App' %}
export ARM_SUBSCRIPTION_ID=<subscription-id>
{%- endif %}
atmos terraform plan api -s {{ stacks[0] }}
atmos terraform deploy api -s {{ stacks[0] }}
```

From the project root, read the API URL and key and call the gateway.

```console
cd infra/components/terraform/api
terraform output -raw api_url
terraform output -raw api_key
curl -H "x-api-key: <key>" "<api_url>/{{ resources[0].endpoint }}"
```

## Tests

The component's tests plan against mocked providers, so they need no cloud account:

```console
cd infra/components/terraform/api
terraform init -backend=false
terraform test
```

`tests/stacks` plans one stack's real variables the same way:

```console
cd infra
atmos terraform generate varfile api -s {{ stacks[0] }} -f /tmp/{{ stacks[0] }}.tfvars.json
cd components/terraform/api
terraform test -test-directory=tests/stacks -var-file=/tmp/{{ stacks[0] }}.tfvars.json
```

## Destroy

{% if cloud_service == 'GCP Cloud Function' -%}
The Firestore databases and source bucket have `lifecycle { prevent_destroy = true }`. Before a deliberate
teardown, back up the data, apply with `database.delete_lock: false`, and empty the source bucket
including object versions. Remove the lifecycle guards only in a temporary local checkout.
{% elif cloud_service == 'AWS Lambda' -%}
DynamoDB tables have `lifecycle { prevent_destroy = true }`. For a deliberate teardown, back up the data
and apply with `database.delete_lock: false` first. Remove the lifecycle guard only in a temporary local checkout.
{% else -%}
The database, its containers and the storage account carry `lifecycle { prevent_destroy = true }`, so Terraform
refuses any plan that would delete or replace them, including one that drops a container no resource uses any
more. To tear a stack down on purpose, delete those `lifecycle` blocks in `components/terraform/api` in a local
checkout, never in a commit.
{% endif -%}

```console
cd infra
atmos terraform destroy api -s <stage>
```
{%- set cloud_section %}{% include 'shared/infra/_README.' ~ infra_cloud.slug ~ '.md' %}{% endset %}

{{ cloud_section.strip() }}
