mock_provider "google" {
  override_during = plan

  mock_resource "google_cloudfunctions2_function" {
    defaults = { service_config = { uri = "https://api.run.app" } }
  }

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

override_resource {
  target          = google_service_account.api["gw"]
  override_during = plan
  values = {
    email  = "gateway@example-project.iam.gserviceaccount.com"
    member = "serviceAccount:gateway@example-project.iam.gserviceaccount.com"
  }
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
  gateway  = { sku = "standard", openapi_file = "tests/contract.yaml" }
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
      local.openapi.openapi == local.contract.openapi &&
      local.openapi.paths == local.contract.paths &&
      local.openapi.components.securitySchemes.Credential.name == "x-api-key" &&
      length(local.openapi.security) == 1 &&
      length(local.openapi.paths["/ready"].get.security) == 0 &&
      length(local.openapi.paths["/openapi.json"].get.security) == 0 &&
      !contains(keys(local.openapi), "servers")
    )
    error_message = "Import the OpenAPI contract and API key requirements without its relative server URL."
  }

  assert {
    condition = (
      local.openapi["x-google-backend"] == "api" &&
      local.openapi["x-google-api-management"].backends.api.pathTranslation == "APPEND_PATH_TO_ADDRESS" &&
      local.openapi["x-google-api-management"].backends.api.address == google_cloudfunctions2_function.api.service_config[0].uri &&
      local.openapi["x-google-api-management"].backends.api.jwtAudience == google_cloudfunctions2_function.api.service_config[0].uri &&
      google_api_gateway_api_config.api.gateway_config[0].backend_config[0].google_service_account == google_service_account.api["gw"].email &&
      google_cloud_run_v2_service_iam_member.gateway.role == "roles/run.invoker"
    )
    error_message = "Forward the full path to the Cloud Run function using the gateway service account."
  }
}

run "locked_databases_without_health" {
  command = plan

  variables {
    stage    = "prod"
    database = { capacity = "serverless", containers = [], delete_lock = true, databases = { reporting = {} } }
    gateway  = { sku = "standard", openapi_file = "tests/minimal.yaml" }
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

run "reject_insecure_contract" {
  command = plan

  variables {
    gateway = { sku = "standard", openapi_file = "tests/insecure.yaml" }
  }

  expect_failures = [google_api_gateway_api_config.api]
}

run "reject_operation_backend_override" {
  command = plan

  variables {
    gateway = { sku = "standard", openapi_file = "tests/redirect.yaml" }
  }

  expect_failures = [google_api_gateway_api_config.api]
}

run "reject_unchecked_path_reference" {
  command = plan

  variables {
    gateway = { sku = "standard", openapi_file = "tests/reference.yaml" }
  }

  expect_failures = [google_api_gateway_api_config.api]
}

run "invalid_tiers" {
  command = plan

  variables {
    compute  = { hosting = "cloud_run_function", sku = "FC1", runtime = { name = "nodejs", version = "24" } }
    gateway  = { sku = "standard", capacity = 2 }
    database = { capacity = "provisioned", containers = [] }
    network  = { address_space = "10.0.0.0/28" }
  }

  expect_failures = [var.compute, var.gateway, var.database, var.network]
}
