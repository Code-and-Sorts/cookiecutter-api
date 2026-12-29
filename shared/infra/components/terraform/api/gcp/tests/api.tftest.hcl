mock_provider "google" {
  override_during = plan

  mock_data "google_project" {
    defaults = { id = "projects/example-project" }
  }
}
mock_provider "google-beta" {
  override_during = plan
}
mock_provider "archive" {
  override_during = plan
}

variables {
  name   = "kittens"
  region = "us-central1"
  stage  = "dev"
  owner  = { name = "Alice", email = "alice@example.com" }
  compute = {
    hosting = "cloud_run_function"
    sku     = "512Mi"
    runtime = { name = "python", version = "314" }
    app_settings = {
      GCP_PROJECT_ID     = "$${project_id}"
      FIRESTORE_DATABASE = "$${database_name}"
    }
  }
  database = { capacity = "serverless", containers = [{ name = "cats" }] }
  gateway = {
    sku             = "standard"
    health_endpoint = "ready"
    routes = [
      { name = "Cat", endpoint = "cats", operations = ["list", "get_by_id", "create", "update", "replace", "delete"] },
      { name = "Dog", endpoint = "dogs", operations = ["delete"] }
    ]
  }
}

run "function_and_gateway" {
  command = plan

  assert {
    condition = (
      google_cloudfunctions2_function.api.build_config[0].runtime == "python314" &&
      google_cloudfunctions2_function.api.build_config[0].entry_point == "api" &&
      google_cloudfunctions2_function.api.service_config[0].environment_variables["GCP_PROJECT_ID"] == "example-project" &&
      google_cloudfunctions2_function.api.service_config[0].environment_variables["FIRESTORE_DATABASE"] == google_firestore_database.this["kittens"].name &&
      google_cloudfunctions2_function.api.service_config[0].environment_variables["OTEL_RESOURCE_ATTRIBUTES"] == "deployment.environment.name=dev,cloud.region=us-central1,cloud.platform=gcp_cloud_functions" &&
      google_compute_subnetwork.api.private_ip_google_access &&
      google_cloudfunctions2_function.api.service_config[0].direct_vpc_egress == "VPC_EGRESS_ALL_TRAFFIC"
    )
    error_message = "The function must use the selected runtime, project, database and private Google access."
  }

  assert {
    condition = (
      local.openapi.securityDefinitions.api_key.name == "x-api-key" &&
      length(local.openapi.security) == 1 && length(local.openapi.paths["/ready"].get.security) == 0 &&
      length(local.openapi.paths["/openapi.json"].get.security) == 0 &&
      tolist(keys(local.openapi.paths["/cats"])) == tolist(["get", "post"]) &&
      tolist(keys(local.openapi.paths["/cats/{id}"])) == tolist(["delete", "get", "patch", "put"]) &&
      tolist(keys(local.openapi.paths["/dogs/{id}"])) == tolist(["delete"]) &&
      !contains(keys(local.openapi.paths), "/dogs") &&
      local.openapi.paths["/cats/{id}"].get.parameters[0].name == "id" &&
      google_cloud_run_v2_service_iam_member.gateway.role == "roles/run.invoker"
    )
    error_message = "Forward only enabled routes. Require a key except for OpenAPI and health."
  }
}

run "locked_databases_without_health" {
  command = plan

  variables {
    stage    = "prod"
    database = { capacity = "serverless", containers = [], delete_lock = true, databases = { reporting = {} } }
    gateway  = { sku = "standard", routes = [{ name = "Cat", endpoint = "cats", operations = ["list"] }] }
  }

  assert {
    condition = (
      length(google_firestore_database.this) == 2 &&
      alltrue([for db in google_firestore_database.this : db.delete_protection_state == "DELETE_PROTECTION_ENABLED"]) &&
      tolist(keys(local.openapi.paths)) == tolist(["/cats", "/openapi.json"])
    )
    error_message = "Protect every database and omit health when disabled."
  }
}

run "reject_open_resource_route" {
  command = plan

  variables {
    gateway = {
      sku             = "standard"
      health_endpoint = "cats"
      routes          = [{ name = "Cat", endpoint = "cats", operations = ["list"] }]
    }
  }

  expect_failures = [var.gateway]
}

run "invalid_tiers" {
  command = plan

  variables {
    compute  = { hosting = "cloud_run_function", sku = "FC1", runtime = { name = "nodejs", version = "24" } }
    gateway  = { sku = "standard", capacity = 2, routes = [] }
    database = { capacity = "provisioned", containers = [] }
    network  = { address_space = "10.0.0.0/28" }
  }

  expect_failures = [var.compute, var.gateway, var.database, var.network]
}

run "reject_openapi_collision" {
  command = plan

  variables {
    gateway = {
      sku    = "standard"
      routes = [{ name = "Cat", endpoint = "openapi.json", operations = ["list"] }]
    }
  }

  expect_failures = [var.gateway]
}
