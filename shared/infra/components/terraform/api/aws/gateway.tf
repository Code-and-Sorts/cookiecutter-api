locals {
  # Keep Lambda resource keys stable, independent of the published operation IDs.
  operation_handlers = {
    for key, config in var.compute.runtime.handlers : config.operation_id => key
    if config.operation_id != null
  }
  targets = {
    for route in local.operations : route.operation.operationId => (
      length(local.operation_handlers) == 0 ? "api" : lookup(local.operation_handlers, route.operation.operationId, null)
    )
  }

  openapi = {
    openapi    = "3.0.3"
    info       = { title = local.prefix, version = local.contract.info.version, contact = var.owner }
    components = { securitySchemes = local.contract.components.securitySchemes }
    paths = {
      for path, methods in local.import_paths : path => {
        for method, operation in methods : method => merge(operation, {
          # REST API Gateway ignores root-level security.
          security = try(local.contract.paths[path][method].security, local.contract.security)
          "x-amazon-apigateway-integration" = {
            type       = "aws_proxy"
            httpMethod = "POST"
            uri        = try(aws_lambda_function.api[local.targets[operation.operationId]].invoke_arn, null)
          }
        })
      }
    }
  }
}

resource "aws_api_gateway_rest_api" "api" {
  name              = local.prefix
  body              = jsonencode(local.openapi)
  put_rest_api_mode = "overwrite"
  fail_on_warnings  = true
  api_key_source    = "HEADER"

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  lifecycle {
    create_before_destroy = true

    precondition {
      condition     = local.contract_valid
      error_message = "Use the generated OpenAPI contract. Only OpenAPI and optional health may be public."
    }

    precondition {
      condition     = toset(values(local.targets)) == toset(keys(local.functions))
      error_message = "Configure one shared api handler or exactly one Lambda handler per OpenAPI operation ID."
    }
  }
}

resource "aws_lambda_permission" "gateway" {
  for_each = local.functions

  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api[each.key].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.api.execution_arn}/${var.stage}/*/*"
}

resource "aws_api_gateway_deployment" "api" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  triggers    = { spec = sha256(aws_api_gateway_rest_api.api.body) }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_cloudwatch_log_group" "gateway" {
  name              = "/aws/apigateway/${local.prefix}"
  retention_in_days = 365
}

resource "aws_api_gateway_stage" "api" {
  rest_api_id          = aws_api_gateway_rest_api.api.id
  deployment_id        = aws_api_gateway_deployment.api.id
  stage_name           = var.stage
  xray_tracing_enabled = true

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.gateway.arn
    format = jsonencode({
      requestId = "$context.requestId"
      method    = "$context.httpMethod"
      path      = "$context.resourcePath"
      status    = "$context.status"
      latency   = "$context.responseLatency"
    })
  }

  depends_on = [aws_lambda_permission.gateway]
}

resource "aws_api_gateway_method_settings" "api" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  stage_name  = aws_api_gateway_stage.api.stage_name
  method_path = "*/*"

  settings {
    logging_level      = "ERROR"
    metrics_enabled    = true
    data_trace_enabled = false
  }
}

resource "aws_api_gateway_api_key" "api" {
  name = local.prefix
}

resource "aws_api_gateway_usage_plan" "api" {
  name = local.prefix

  api_stages {
    api_id = aws_api_gateway_rest_api.api.id
    stage  = aws_api_gateway_stage.api.stage_name
  }
}

resource "aws_api_gateway_usage_plan_key" "api" {
  key_id        = aws_api_gateway_api_key.api.id
  key_type      = "API_KEY"
  usage_plan_id = aws_api_gateway_usage_plan.api.id
}
