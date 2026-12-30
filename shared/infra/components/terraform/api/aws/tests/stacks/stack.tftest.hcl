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
      keys(local.contract.paths) == keys(local.openapi.paths) &&
      toset(values(local.targets)) == toset(keys(aws_lambda_function.api)) &&
      alltrue([
        for op in local.operations :
        local.openapi.paths[op.path][op.method].operationId == op.operation.operationId &&
        local.openapi.paths[op.path][op.method]["x-amazon-apigateway-integration"].uri == aws_lambda_function.api[local.targets[op.operation.operationId]].invoke_arn &&
        local.openapi.paths[op.path][op.method].security == try(op.operation.security, local.contract.security)
      ])
    )
    error_message = "Every OpenAPI operation must target its Lambda and preserve its effective API key requirement."
  }
}
