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
    runtime      = { name = "python", version = "3.14", handlers = { api = { handler = "lambda_app.lambda_handler" } } }
    app_settings = { DYNAMODB_TABLE_NAME_PETS = "$${tables[\"pets\"]}" }
  }
  database = {
    capacity   = "serverless"
    containers = [{ name = "pets" }]
  }
  gateway = { sku = "regional", openapi_file = "tests/contract.yaml" }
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
      local.openapi.openapi == "3.0.3" &&
      jsondecode(aws_api_gateway_rest_api.api.body).paths["/cats"].get.operationId == "listCat" &&
      tolist(keys(local.openapi.paths["/cats"])) == tolist(["get", "post"]) &&
      tolist(keys(local.openapi.paths["/cats/{id}"])) == tolist(["delete", "get", "patch", "put"]) &&
      tolist(keys(local.openapi.paths["/dogs/{id}"])) == tolist(["delete"]) &&
      !contains(keys(local.openapi.paths), "/dogs") &&
      local.openapi.paths["/cats/{id}"].get.parameters[0].name == "id" &&
      local.openapi.paths["/cats"].get.parameters[0].name == "limit" &&
      !contains(keys(local.openapi.paths["/cats"].get.parameters[0].schema), "default") &&
      local.openapi.paths["/cats/{id}"].patch.parameters[1].name == "X-User-Id" &&
      local.openapi.paths["/cats/{id}"].patch.responses["400"].description == "Invalid input" &&
      local.openapi.paths["/dogs/{id}"].delete["x-amazon-apigateway-integration"].type == "aws_proxy" &&
      length(local.openapi.paths["/openapi.json"].get.security) == 0 &&
      length(local.openapi.paths["/ready"].get.security) == 0 &&
      length(local.openapi.paths["/cats"].get.security) == 1 &&
      local.openapi.components.securitySchemes.Credential.name == "x-api-key"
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
      runtime = {
        name    = "dotnet"
        version = "10"
        handlers = {
          Cat_list   = { handler = "list", operation_id = "listCat" }
          Cat_create = { handler = "create", operation_id = "createCat" }
          openapi    = { handler = "docs", operation_id = "getApiDescription" }
        }
      }
    }
    gateway = { sku = "regional", openapi_file = "tests/minimal.yaml" }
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
      local.targets.getApiDescription == "openapi" &&
      local.targets.listCat == "Cat_list" && local.targets.createCat == "Cat_create" &&
      aws_lambda_function.api["Cat_list"].reserved_concurrent_executions == 5 &&
      aws_lambda_function.api["Cat_list"].handler == "list" &&
      local.openapi.paths["/cats"].post["x-amazon-apigateway-integration"].uri == aws_lambda_function.api["Cat_create"].invoke_arn &&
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
    compute  = { hosting = "lambda", sku = "FC1", runtime = { name = "provided", version = ".al2023", handlers = { api = { handler = "bootstrap" } } } }
    database = { capacity = "provisioned", throughput = 0, containers = [] }
    gateway  = { sku = "regional", capacity = 2, openapi_file = "tests/contract.yaml" }
  }

  expect_failures = [var.network, var.compute, var.database, var.gateway]
}

run "reject_invalid_partition_key" {
  command = plan

  variables {
    database = { capacity = "serverless", containers = [{ name = "pets", partition_key = ["/other"] }] }
  }

  expect_failures = [var.database]
}

run "reject_unprotected_resource" {
  command = plan

  variables {
    gateway = { sku = "regional", openapi_file = "tests/insecure.yaml" }
  }

  expect_failures = [aws_api_gateway_rest_api.api]
}

run "reject_handler_drift" {
  command = plan

  variables {
    compute = {
      hosting = "lambda"
      sku     = "512Mi"
      runtime = {
        name    = "dotnet"
        version = "10"
        handlers = {
          Cat_list = { handler = "list", operation_id = "listCat" }
          openapi  = { handler = "docs", operation_id = "getApiDescription" }
        }
      }
    }
    gateway = { sku = "regional", openapi_file = "tests/minimal.yaml" }
  }

  expect_failures = [aws_api_gateway_rest_api.api]
}
