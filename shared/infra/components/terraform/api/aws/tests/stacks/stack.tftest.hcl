mock_provider "aws" {
  source          = "./tests/mocks/aws"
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
      local.app_settings["DYNAMODB_TABLE_NAME_${upper(replace(container.name, "-", "_"))}"] == aws_dynamodb_table.this[container.name].name
    ])
    error_message = "Each table setting must name the DynamoDB table in this stack."
  }

  assert {
    condition = (
      length(local.routes) == length(flatten(var.gateway.routes[*].operations)) + 1 + (var.gateway.health_endpoint == "" ? 0 : 1) &&
      toset(values(local.targets)) == toset(keys(aws_lambda_function.api)) &&
      alltrue([for id, route in local.routes : length(local.openapi.paths[route.path][route.method].security) == (contains(["openapi", "health"], id) ? 0 : 1)])
    )
    error_message = "Every enabled route needs a handler. Only OpenAPI and health can omit the API key."
  }
}
