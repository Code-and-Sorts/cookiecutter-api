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

run "stack_plans" {
  command = plan

  assert {
    condition = alltrue([
      for container in var.database.containers :
      google_cloudfunctions2_function.api.service_config[0].environment_variables["FIRESTORE_COLLECTION_${upper(replace(container.name, "-", "_"))}"] == container.name
    ])
    error_message = "The function needs a Firestore collection setting per unique container."
  }

  assert {
    condition = (
      local.openapi.openapi == local.contract.openapi &&
      local.openapi.paths == local.contract.paths &&
      local.openapi.components == local.contract.components &&
      local.openapi.security == local.contract.security &&
      google_api_gateway_api_config.api.openapi_documents[0].document[0].contents == base64encode(jsonencode(local.openapi))
    )
    error_message = "The deployed OpenAPI document must preserve the generated paths, schemas and security."
  }
}
