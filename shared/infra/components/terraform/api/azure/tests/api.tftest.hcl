mock_provider "azurerm" {
  source          = "./tests/mocks/azurerm"
  override_during = plan
}

mock_provider "azuread" {
  source          = "./tests/mocks/azuread"
  override_during = plan
}

mock_provider "azapi" {
  override_during = plan
}

override_module {
  target = module.naming
  outputs = {
    names = { for key, name in {
      operational_insights_workspace                = "log-kitten-claws-dev"
      component                                     = "appikittenclawsdev"
      server_farm                                   = "asp-kitten-claws-dev"
      registry                                      = "crkittenclawsdev"
      managed_environment                           = "caekittenclawsdev"
      private_dns_zone_virtual_network_link         = "private-dns-zone-virtual-network-link-kitten-claws-dev"
      database_account_cosmos_db_for_no_sql_account = "cosno-kitten-claws-dev"
      api_management_service                        = "apim-kitten-claws-dev"
      virtual_network                               = "vnet-kitten-claws-dev"
      network_security_group                        = "nsg-kitten-claws-dev"
      storage_account                               = "stkittenclawsdev"
      site_function_app                             = "func-kitten-claws-dev"
      container_app                                 = "ca-kitten-claws-dev"
      monitor_diagnostic_setting                    = "mds-kitten-claws-dev"
    } : key => { name = name, name_unique = strcontains(name, "-") ? "${name}-9096" : "${name}9096" } }
  }
}

override_module {
  target = module.role_naming
  outputs = {
    names = { for key, slug in {
      resource_group         = "rg"
      private_endpoint       = "pep"
      user_assigned_identity = "id"
      network_security_group = "nsg"
      virtual_network_subnet = "snet"
      lock                   = "lock"
    } : key => { name = "${slug}-kitten-claws-dev-role" } }
  }
}

variables {
  name   = "kitten-claws"
  stage  = "dev"
  region = "eastus"

  owner = {
    name  = "Kitten Claws"
    email = "admin@example.com"
  }

  compute = {
    hosting = "flex_consumption"
    sku     = "FC1"
    runtime = { name = "python", version = "{{ runtime.python }}" }
    app_settings = {
      Cosmos_Db_Uri               = "$${database_endpoint}"
      Cosmos_Db_Database_Name     = "$${database_name}"
      ConnectionStrings__CosmosDb = "AccountEndpoint=$${database_endpoint};"
      Container_Name_zoo_records  = "zoo-records"
    }
  }

  database = {
    capacity   = "serverless"
    containers = [{ name = "animals" }, { name = "zoo-records" }]
  }

  gateway = {
    sku          = "Developer"
    openapi_file = "tests/contract.yaml"
  }
}

run "flex_consumption_defaults" {
  command = plan

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].site_config[0].application_insights_connection_string == azurerm_application_insights.this.connection_string
    error_message = "The function app reports to Application Insights."
  }

  assert {
    condition     = toset(keys(azurerm_monitor_diagnostic_setting.logs)) == toset(["app", "gateway", "database"]) && alltrue([for setting in azurerm_monitor_diagnostic_setting.logs : setting.log_analytics_workspace_id == azurerm_log_analytics_workspace.this.id])
    error_message = "The function app, API Management and Cosmos DB send their logs to the Log Analytics workspace."
  }

  assert {
    condition     = length(azurerm_function_app_flex_consumption.this) == 1 && length(azurerm_linux_function_app.this) == 0 && length(azurerm_container_app.this) == 0
    error_message = "Flex Consumption hosting creates exactly one Flex Consumption app."
  }

  assert {
    condition     = azurerm_service_plan.this[0].sku_name == "FC1"
    error_message = "The plan uses the FC1 SKU."
  }

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].runtime_name == "python" && azurerm_function_app_flex_consumption.this[0].runtime_version == "{{ runtime.python }}"
    error_message = "The runtime comes from compute.runtime."
  }

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].virtual_network_subnet_id == azurerm_subnet.app.id
    error_message = "The app reaches Cosmos DB through the virtual network."
  }

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].site_config[0].ip_restriction_default_action == "Deny"
    error_message = "The API is not reachable publicly; only its private endpoint answers."
  }

  assert {
    condition     = length(azurerm_private_endpoint.app) == 1
    error_message = "The app gets a private endpoint for API Management."
  }

  assert {
    condition     = azurerm_storage_account.this.shared_access_key_enabled == false && azurerm_storage_account.this.network_rules[0].default_action == "Deny"
    error_message = "The storage account uses Entra ID only and admits only the app subnet."
  }

  assert {
    condition     = azurerm_storage_container.deployments[0].name == "deployments"
    error_message = "Flex Consumption gets a deployment container."
  }

  assert {
    condition     = toset(keys(azurerm_subnet_network_security_group_association.default)) == toset(["app", "endpoints"])
    error_message = "Every subnet has a network security group."
  }
}

run "app_settings_are_templated" {
  command = plan

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].app_settings["Cosmos_Db_Uri"] == "https://cosmos.documents.azure.com:443/"
    error_message = "$${database_endpoint} is replaced by the Cosmos DB endpoint."
  }

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].app_settings["Cosmos_Db_Database_Name"] == "kitten-claws"
    error_message = "$${database_name} is replaced by the database name."
  }

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].app_settings["ConnectionStrings__CosmosDb"] == "AccountEndpoint=https://cosmos.documents.azure.com:443/;"
    error_message = "Placeholders are replaced inside longer values."
  }

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].app_settings["Container_Name_zoo_records"] == "zoo-records"
    error_message = "Plain values pass through."
  }

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].app_settings["AZURE_CLIENT_ID"] == "22222222-2222-2222-2222-222222222222"
    error_message = "The app is told which managed identity to use."
  }

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].app_settings["AzureWebJobsStorage__credential"] == "managedidentity"
    error_message = "The host reaches storage with its managed identity."
  }

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].app_settings["OTEL_SERVICE_NAME"] == "kitten-claws" && azurerm_function_app_flex_consumption.this[0].app_settings["OTEL_RESOURCE_ATTRIBUTES"] == "deployment.environment.name=dev,cloud.region=eastus,cloud.platform=azure_functions"
    error_message = "Every log record names the service, stage, region and platform it came from."
  }
}

run "database_is_private_and_keyless" {
  command = plan

  assert {
    condition     = azurerm_cosmosdb_account.this.public_network_access_enabled == false && azurerm_cosmosdb_account.this.local_authentication_enabled == false
    error_message = "Cosmos DB has no public access and no keys."
  }

  assert {
    condition     = [for c in azurerm_cosmosdb_account.this.capabilities : c.name] == ["EnableServerless"]
    error_message = "Serverless capacity sets the EnableServerless capability."
  }

  assert {
    condition     = keys(azurerm_cosmosdb_sql_database.this) == [var.name] && length(azurerm_cosmosdb_sql_database.this[var.name].autoscale_settings) == 0
    error_message = "The API's database is named after the project and has no autoscale throughput when serverless."
  }

  assert {
    condition     = toset([for c in azurerm_cosmosdb_sql_container.this : c.name]) == toset(["animals", "zoo-records"]) && alltrue([for c in azurerm_cosmosdb_sql_container.this : c.database_name == var.name])
    error_message = "One container per container id, in the API's database."
  }

  assert {
    condition     = alltrue([for c in azurerm_cosmosdb_sql_container.this : c.partition_key_paths == tolist(["/id"]) && c.partition_key_kind == "Hash"])
    error_message = "Containers are partitioned by /id, as the emulator bootstrap creates them."
  }

  assert {
    condition     = endswith(azurerm_cosmosdb_sql_role_assignment.api.role_definition_id, "/sqlRoleDefinitions/00000000-0000-0000-0000-000000000002")
    error_message = "The API identity gets the Cosmos DB Built-in Data Contributor role."
  }

  assert {
    condition     = length(azurerm_management_lock.database) == 0
    error_message = "No delete lock unless asked for."
  }
}

run "provisioned_database" {
  command = plan

  variables {
    database = {
      capacity    = "provisioned"
      throughput  = 800
      containers  = [{ name = "animals" }]
      delete_lock = true
    }
  }

  assert {
    condition     = length(azurerm_cosmosdb_account.this.capabilities) == 0
    error_message = "Provisioned capacity is not serverless."
  }

  assert {
    condition     = azurerm_cosmosdb_sql_database.this[var.name].throughput == 800
    error_message = "Provisioned throughput is shared by the database."
  }

  assert {
    condition     = length(azurerm_management_lock.database) == 1
    error_message = "delete_lock locks the account."
  }
}

run "autoscale_database" {
  command = plan

  variables {
    database = {
      capacity   = "autoscale"
      throughput = 4000
      containers = [{ name = "animals" }]
    }
  }

  assert {
    condition     = azurerm_cosmosdb_sql_database.this[var.name].autoscale_settings[0].max_throughput == 4000
    error_message = "Autoscale sets the maximum throughput."
  }
}

run "additional_databases" {
  command = plan

  variables {
    database = {
      capacity   = "provisioned"
      throughput = 400
      containers = [{ name = "animals" }]
      databases = {
        reporting = { throughput = 1000, containers = [{ name = "events" }, { name = "animals" }] }
        archive   = {}
      }
    }
  }

  assert {
    condition     = toset(keys(azurerm_cosmosdb_sql_database.this)) == toset([var.name, "reporting", "archive"])
    error_message = "Every database in database.databases is created beside the API's."
  }

  assert {
    condition     = azurerm_cosmosdb_sql_database.this["reporting"].throughput == 1000 && azurerm_cosmosdb_sql_database.this["archive"].throughput == 400
    error_message = "A database's throughput defaults to database.throughput."
  }

  assert {
    condition     = toset(keys(azurerm_cosmosdb_sql_container.this)) == toset(["${var.name}/animals", "reporting/events", "reporting/animals"])
    error_message = "Containers belong to their database, so two databases can hold the same container id."
  }

  assert {
    condition     = azurerm_cosmosdb_sql_container.this["reporting/events"].database_name == "reporting"
    error_message = "A container is created in its own database."
  }
}

run "hierarchical_partition_key" {
  command = plan

  variables {
    database = {
      capacity   = "serverless"
      containers = [{ name = "animals" }]
      databases = {
        reporting = { containers = [{ name = "events", partition_key = ["/tenantId", "/userId", "/sessionId"] }] }
      }
    }
  }

  assert {
    condition     = azurerm_cosmosdb_sql_container.this["reporting/events"].partition_key_kind == "MultiHash" && azurerm_cosmosdb_sql_container.this["reporting/events"].partition_key_paths == tolist(["/tenantId", "/userId", "/sessionId"])
    error_message = "Two or three partition key paths make a hierarchical (MultiHash) key."
  }

  assert {
    condition     = azurerm_cosmosdb_sql_container.this["${var.name}/animals"].partition_key_kind == "Hash" && azurerm_cosmosdb_sql_container.this["${var.name}/animals"].partition_key_paths == tolist(["/id"])
    error_message = "A container without partition_key is partitioned by /id."
  }
}

run "rejects_more_than_three_partition_key_paths" {
  command = plan

  variables {
    database = {
      capacity   = "serverless"
      containers = [{ name = "animals", partition_key = ["/a", "/b", "/c", "/d"] }]
    }
  }

  expect_failures = [var.database]
}

run "rejects_a_partition_key_path_without_a_slash" {
  command = plan

  variables {
    database = {
      capacity   = "serverless"
      containers = [{ name = "animals", partition_key = ["tenantId"] }]
    }
  }

  expect_failures = [var.database]
}

run "rejects_a_database_named_like_the_api" {
  command = plan

  variables {
    database = {
      capacity   = "serverless"
      containers = [{ name = "animals" }]
      databases  = { "kitten-claws" = {} }
    }
  }

  expect_failures = [var.database]
}

run "rejects_too_little_throughput_in_another_database" {
  command = plan

  variables {
    database = {
      capacity   = "provisioned"
      throughput = 400
      containers = [{ name = "animals" }]
      databases  = { reporting = { throughput = 450 } }
    }
  }

  expect_failures = [var.database]
}

run "premium_hosting" {
  command = plan

  variables {
    compute = {
      hosting       = "premium"
      sku           = "EP2"
      runtime       = { name = "dotnet-isolated", version = "{{ runtime.dotnet }}.0" }
      min_instances = 2
    }
  }

  assert {
    condition     = length(azurerm_linux_function_app.this) == 1 && length(azurerm_function_app_flex_consumption.this) == 0
    error_message = "Premium hosting creates a Linux function app."
  }

  assert {
    condition     = azurerm_service_plan.this[0].sku_name == "EP2"
    error_message = "The plan uses the chosen Elastic Premium SKU."
  }

  assert {
    condition     = azurerm_linux_function_app.this[0].site_config[0].application_stack[0].use_dotnet_isolated_runtime == true
    error_message = "dotnet-isolated selects the isolated worker."
  }

  assert {
    condition     = azurerm_linux_function_app.this[0].site_config[0].elastic_instance_minimum == 2
    error_message = "min_instances keeps Premium instances warm."
  }

  assert {
    condition     = azurerm_linux_function_app.this[0].site_config[0].application_insights_connection_string == azurerm_application_insights.this.connection_string
    error_message = "The function app reads the Application Insights connection string its logs export to."
  }

  assert {
    condition     = azurerm_linux_function_app.this[0].app_settings["WEBSITE_CONTENTOVERVNET"] == "1" && azurerm_linux_function_app.this[0].app_settings["WEBSITE_CONTENTSHARE"] == "content"
    error_message = "Premium reads its content share over the virtual network."
  }

  assert {
    condition     = azurerm_storage_account.this.shared_access_key_enabled == true
    error_message = "The Premium content share needs the account key."
  }

  assert {
    condition     = !contains(keys(azurerm_linux_function_app.this[0].app_settings), "AzureWebJobsStorage__credential")
    error_message = "Premium uses the key-based storage connection."
  }

  assert {
    condition     = azurerm_subnet.app.delegation[0].service_delegation[0].name == "Microsoft.Web/serverFarms"
    error_message = "Plan-based apps integrate through a Microsoft.Web/serverFarms subnet."
  }
}

run "app_service_hosting" {
  command = plan

  variables {
    compute = {
      hosting = "app_service"
      sku     = "P1v3"
      runtime = { name = "custom", version = "1.0" }
    }
  }

  assert {
    condition     = azurerm_linux_function_app.this[0].site_config[0].always_on == true
    error_message = "Dedicated plans keep the app loaded."
  }

  assert {
    condition     = azurerm_linux_function_app.this[0].site_config[0].application_stack[0].use_custom_runtime == true
    error_message = "custom selects a custom handler."
  }

  assert {
    condition     = azurerm_linux_function_app.this[0].storage_uses_managed_identity == true
    error_message = "Dedicated plans reach storage with the managed identity."
  }
}

run "container_app_hosting" {
  command = plan

  variables {
    compute = {
      hosting       = "container_app"
      sku           = "D4"
      runtime       = { name = "node", version = "{{ runtime.node }}" }
      max_instances = 5
      cpu           = 1.25
    }
  }

  assert {
    condition     = azurerm_container_app.this[0].template[0].container[0].cpu == 1.25 && azurerm_container_app.this[0].template[0].container[0].memory == "2.5Gi"
    error_message = "The container gets compute.cpu vCPUs and twice that in GiB of memory."
  }

  assert {
    condition     = toset(keys(azurerm_monitor_diagnostic_setting.logs)) == toset(["gateway", "database"]) && azurerm_container_app_environment.this[0].log_analytics_workspace_id == azurerm_log_analytics_workspace.this.id
    error_message = "Container Apps log through their environment, so only API Management and Cosmos DB need diagnostic settings."
  }

  assert {
    condition     = length(azurerm_container_app.this) == 1 && length(azurerm_service_plan.this) == 0 && length(azurerm_private_endpoint.app) == 0
    error_message = "Container Apps hosting replaces the plan, function app and its private endpoint."
  }

  assert {
    condition     = azurerm_container_app_environment.this[0].internal_load_balancer_enabled == true
    error_message = "The Container Apps environment is internal."
  }

  assert {
    condition     = azurerm_container_app.this[0].workload_profile_name == "dedicated" && azurerm_container_app.this[0].template[0].max_replicas == 5
    error_message = "A dedicated workload profile runs the app, scaled by compute."
  }

  assert {
    condition     = length(azapi_resource.container_app_auth) == 1
    error_message = "Container Apps authentication requires Entra ID."
  }

  assert {
    condition = { for env in azurerm_container_app.this[0].template[0].container[0].env : env.name => env.value if startswith(env.name, "APPLICATIONINSIGHTS_") || startswith(env.name, "OTEL_") } == {
      APPLICATIONINSIGHTS_CONNECTION_STRING = azurerm_application_insights.this.connection_string
      OTEL_RESOURCE_ATTRIBUTES              = "deployment.environment.name=dev,cloud.region=eastus,cloud.platform=azure_container_apps"
      OTEL_SERVICE_NAME                     = "kitten-claws"
    }
    error_message = "The container exports its logs to Application Insights and names the platform it runs on."
  }

  assert {
    condition     = length(azurerm_container_registry.this) == 1 && length(azurerm_role_assignment.api_registry) == 1
    error_message = "The app pulls its image from a registry with its identity."
  }

  assert {
    condition     = azurerm_subnet.app.delegation[0].service_delegation[0].name == "Microsoft.App/environments"
    error_message = "Container Apps environments need a Microsoft.App/environments subnet."
  }
}

run "gateway_publishes_the_routes" {
  command = plan

  assert {
    condition = (
      azurerm_api_management_api.api.import[0].content_format == "openapi+json" &&
      jsondecode(azurerm_api_management_api.api.import[0].content_value).openapi == "3.0.3" &&
      tolist(keys(jsondecode(azurerm_api_management_api.api.import[0].content_value).paths)) == tolist(["/cats", "/cats/{id}", "/dogs/{id}"])
    )
    error_message = "The native APIM import must contain only protected paths."
  }

  assert {
    condition = (
      tolist(keys(jsondecode(azurerm_api_management_api.api.import[0].content_value).paths["/cats"])) == tolist(["get", "post"]) &&
      tolist(keys(jsondecode(azurerm_api_management_api.api.import[0].content_value).paths["/cats/{id}"])) == tolist(["delete", "get", "patch", "put"]) &&
      jsondecode(azurerm_api_management_api.api.import[0].content_value).paths["/cats/{id}"].get.parameters[0].name == "id" &&
      jsondecode(azurerm_api_management_api.api.import[0].content_value).paths["/dogs/{id}"].delete.operationId == local.contract.paths["/dogs/{id}"].delete.operationId
    )
    error_message = "Preserve the contract's verbs, operation IDs and item path parameters."
  }

  assert {
    condition     = azurerm_api_management_api.api.subscription_required == true && azurerm_api_management_api.api.subscription_key_parameter_names[0].header == "x-api-key"
    error_message = "Resource routes need an API key in x-api-key."
  }

  assert {
    condition     = azurerm_api_management_api.api.service_url == "https://func.azurewebsites.net/api"
    error_message = "The gateway forwards to the app's /api routes."
  }

  assert {
    condition     = strcontains(azurerm_api_management_api_policy.api.xml_content, "<authentication-managed-identity resource=\"55555555-5555-5555-5555-555555555555\" client-id=\"22222222-2222-2222-2222-222222222222\" />")
    error_message = "The gateway authenticates to the app with an Entra ID token for its identity."
  }

  assert {
    condition = (
      !azurerm_api_management_api.public["openapi"].subscription_required &&
      azurerm_api_management_api.public["openapi"].path == "api/openapi.json" &&
      azurerm_api_management_api.public["openapi"].import[0].content_format == "openapi+json" &&
      tolist(keys(jsondecode(azurerm_api_management_api.public["openapi"].import[0].content_value).paths["/"])) == tolist(["get"]) &&
      strcontains(azurerm_api_management_api_policy.public["openapi"].xml_content, "<rewrite-uri template=\"/openapi.json\" />")
    )
    error_message = "The public OpenAPI operation must forward to the app's description."
  }

  assert {
    condition     = azurerm_api_management_api.public["health"].subscription_required == false && azurerm_api_management_api.public["health"].path == "api/ready"
    error_message = "The health check is open."
  }

  assert {
    condition     = strcontains(azurerm_api_management_api_policy.public["health"].xml_content, "<rewrite-uri template=\"/ready\" />")
    error_message = "The health API forwards to the app's health route."
  }

  assert {
    condition     = azurerm_api_management.this.sku_name == "Developer_1" && azurerm_api_management.this.virtual_network_type == "External"
    error_message = "The gateway runs in the virtual network."
  }

  assert {
    condition     = length(azurerm_subnet.gateway.delegation) == 0
    error_message = "Developer is injected into an undelegated subnet."
  }
}

run "standard_v2_gateway_without_health" {
  command = plan

  variables {
    gateway = {
      sku          = "StandardV2"
      capacity     = 2
      openapi_file = "tests/minimal.yaml"
    }
  }

  assert {
    condition     = azurerm_api_management.this.sku_name == "StandardV2_2"
    error_message = "The tier and capacity form the SKU."
  }

  assert {
    condition     = azurerm_subnet.gateway.delegation[0].service_delegation[0].name == "Microsoft.Web/serverFarms"
    error_message = "v2 tiers integrate through a delegated subnet."
  }

  assert {
    condition     = tolist(keys(azurerm_api_management_api.public)) == tolist(["openapi"])
    error_message = "No health API without a health endpoint."
  }
}

run "entra_id_guards_the_app" {
  command = plan

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].auth_settings_v2[0].require_authentication == true && azurerm_function_app_flex_consumption.this[0].auth_settings_v2[0].unauthenticated_action == "Return401"
    error_message = "Requests without a token get 401."
  }

  assert {
    condition     = azurerm_function_app_flex_consumption.this[0].auth_settings_v2[0].active_directory_v2[0].allowed_applications == tolist(["22222222-2222-2222-2222-222222222222"])
    error_message = "Only the gateway's identity is admitted."
  }

  assert {
    condition     = azuread_application.api.api[0].requested_access_token_version == 2
    error_message = "Tokens are v2, so their audience is the client id."
  }
}

run "rejects_a_sku_that_does_not_fit_the_hosting" {
  command = plan

  variables {
    compute = {
      hosting = "flex_consumption"
      sku     = "EP1"
      runtime = { name = "python", version = "{{ runtime.python }}" }
    }
  }

  expect_failures = [var.compute]
}

run "rejects_a_container_cpu_off_the_quarter_steps" {
  command = plan

  variables {
    compute = {
      hosting = "container_app"
      sku     = "Consumption"
      runtime = { name = "python", version = "{{ runtime.python }}" }
      cpu     = 0.3
    }
  }

  expect_failures = [var.compute]
}

run "rejects_a_gateway_tier_without_private_networking" {
  command = plan

  variables {
    gateway = {
      sku          = "Consumption"
      openapi_file = "tests/contract.yaml"
    }
  }

  expect_failures = [var.gateway]
}

run "rejects_too_little_autoscale_throughput" {
  command = plan

  variables {
    database = {
      capacity   = "autoscale"
      throughput = 400
      containers = [{ name = "animals" }]
    }
  }

  expect_failures = [var.database]
}

run "reject_public_resource" {
  command = plan

  variables {
    gateway = {
      sku          = "Developer"
      openapi_file = "tests/insecure.yaml"
    }
  }

  expect_failures = [azurerm_api_management_api.api]
}
