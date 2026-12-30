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
      length(flatten([for path in values(local.openapi.paths) : keys(path)])) ==
      length(flatten(var.gateway.routes[*].operations)) + 1 + (var.gateway.health_endpoint == "" ? 0 : 1)
    )
    error_message = "The gateway must publish exactly the enabled operations, OpenAPI and optional health check."
  }
}
