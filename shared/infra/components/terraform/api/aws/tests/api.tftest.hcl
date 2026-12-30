mock_provider "aws" {
  source          = "./tests/mocks/aws"
  override_during = plan
}

mock_provider "archive" {
  override_during = plan
}

variables {
  name   = "pets"
  stage  = "dev"
  region = "us-east-1"
  owner  = { name = "Alice", email = "alice@example.com" }
  compute = {
    hosting      = "lambda"
    sku          = "512Mi"
    runtime      = { name = "python", version = "3.14", handlers = { api = "lambda_app.lambda_handler" } }
    app_settings = { DYNAMODB_TABLE_NAME_PETS = "$${tables[\"pets\"]}" }
  }
  database = {
    capacity   = "serverless"
    containers = [{ name = "pets" }]
  }
  gateway = {
    sku             = "regional"
    health_endpoint = "ready"
    routes = [
      { name = "Cat", endpoint = "cats", operations = ["list", "get_by_id", "create", "update", "replace", "delete"] },
      { name = "Dog", endpoint = "dogs", operations = ["delete"] },
    ]
  }
}

run "single_handler" {
  command = plan

  assert {
    condition = (
      length(aws_lambda_function.api) == 1 &&
      aws_lambda_function.api["api"].runtime == "python3.14" &&
      aws_lambda_function.api["api"].memory_size == 512 &&
      local.app_settings.DYNAMODB_TABLE_NAME_PETS == aws_dynamodb_table.this["pets"].name &&
      local.app_settings.OTEL_RESOURCE_ATTRIBUTES == "deployment.environment.name=dev,cloud.region=us-east-1,cloud.platform=aws_lambda" &&
      aws_dynamodb_table.this["pets"].billing_mode == "PAY_PER_REQUEST" &&
      aws_dynamodb_table.this["pets"].hash_key == "id" &&
      aws_dynamodb_table.this["pets"].point_in_time_recovery[0].enabled
    )
    error_message = "The shared function must use the configured runtime and stage-specific on-demand table."
  }

  assert {
    condition = (
      tolist(keys(local.openapi.paths["/cats"])) == tolist(["get", "post"]) &&
      tolist(keys(local.openapi.paths["/cats/{id}"])) == tolist(["delete", "get", "patch", "put"]) &&
      tolist(keys(local.openapi.paths["/dogs/{id}"])) == tolist(["delete"]) &&
      !contains(keys(local.openapi.paths), "/dogs") &&
      local.openapi.paths["/cats/{id}"].get.parameters[0].name == "id" &&
      local.openapi.paths["/dogs/{id}"].delete["x-amazon-apigateway-integration"].type == "aws_proxy" &&
      length(local.openapi.paths["/openapi.json"].get.security) == 0 &&
      length(local.openapi.paths["/ready"].get.security) == 0 &&
      length(local.openapi.paths["/cats"].get.security) == 1 &&
      local.openapi.securityDefinitions.api_key.name == "x-api-key"
    )
    error_message = "Expose only enabled methods and allow anonymous access only to OpenAPI and health."
  }

  assert {
    condition = (
      length(aws_subnet.api) == 2 &&
      aws_subnet.api[0].availability_zone != aws_subnet.api[1].availability_zone &&
      aws_vpc_endpoint.database.service_name == "com.amazonaws.us-east-1.dynamodb" &&
      aws_vpc_security_group_egress_rule.database.to_port == 443
    )
    error_message = "Use two private subnets and a regional DynamoDB gateway endpoint."
  }
}

run "per_operation_handlers" {
  command = plan

  variables {
    stage = "prod"
    compute = {
      hosting       = "lambda"
      sku           = "1024Mi"
      max_instances = 5
      runtime       = { name = "dotnet", version = "10", handlers = { Cat_list = "list", Cat_create = "create", openapi = "docs" } }
    }
    gateway = { sku = "regional", routes = [{ name = "Cat", endpoint = "cats", operations = ["list", "create"] }] }
    database = {
      capacity    = "provisioned"
      throughput  = 10
      delete_lock = true
      containers  = [{ name = "pets" }]
      databases   = { reporting = { throughput = 3, containers = [{ name = "events" }] } }
    }
  }

  assert {
    condition = (
      length(aws_lambda_function.api) == 3 &&
      local.targets.openapi == "openapi" &&
      local.targets.Cat_list == "Cat_list" && local.targets.Cat_create == "Cat_create" &&
      aws_lambda_function.api["Cat_list"].reserved_concurrent_executions == 5 &&
      tolist(keys(local.openapi.paths)) == tolist(["/cats", "/openapi.json"])
    )
    error_message = "Route each method to its handler and omit disabled health."
  }

  assert {
    condition = (
      length(aws_dynamodb_table.this) == 2 && length(local.table_arns) == 1 &&
      aws_dynamodb_table.this["pets"].read_capacity == 10 &&
      aws_dynamodb_table.this["reporting.events"].write_capacity == 3 &&
      alltrue([for table in aws_dynamodb_table.this : table.deletion_protection_enabled && table.billing_mode == "PROVISIONED"])
    )
    error_message = "Protect all provisioned tables, override extra table capacity and restrict IAM to the API tables."
  }
}

run "invalid_settings" {
  command = plan

  variables {
    network  = { address_space = "10.0.0.0/28" }
    compute  = { hosting = "lambda", sku = "FC1", runtime = { name = "provided", version = ".al2023", handlers = { api = "bootstrap" } } }
    database = { capacity = "provisioned", throughput = 0, containers = [] }
    gateway  = { sku = "regional", capacity = 2, routes = [] }
  }

  expect_failures = [var.network, var.compute, var.database, var.gateway]
}

run "reject_invalid_key_and_health_collision" {
  command = plan

  variables {
    database = { capacity = "serverless", containers = [{ name = "pets", partition_key = ["/other"] }] }
    gateway = {
      sku             = "regional"
      health_endpoint = "cats"
      routes          = [{ name = "Cat", endpoint = "cats", operations = ["list"] }]
    }
  }

  expect_failures = [var.database, var.gateway]
}

run "reject_openapi_collision" {
  command = plan

  variables {
    gateway = {
      sku    = "regional"
      routes = [{ name = "Cat", endpoint = "openapi.json", operations = ["list"] }]
    }
  }

  expect_failures = [var.gateway]
}
