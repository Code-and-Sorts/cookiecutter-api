locals {
  operations = {
    list      = { method = "get", item = false }
    get_by_id = { method = "get", item = true }
    create    = { method = "post", item = false }
    update    = { method = "patch", item = true }
    replace   = { method = "put", item = true }
    delete    = { method = "delete", item = true }
  }

  resource_routes = merge([
    for route in var.gateway.routes : {
      for op in route.operations : "${route.name}_${op}" => {
        method = local.operations[op].method
        path   = "/${route.endpoint}${local.operations[op].item ? "/{id}" : ""}"
        item   = local.operations[op].item
      }
    }
  ]...)

  routes = merge(
    local.resource_routes,
    {
      openapi = { method = "get", path = "/openapi.json", item = false }
    },
    var.gateway.health_endpoint == "" ? {} : {
      health = { method = "get", path = "/${var.gateway.health_endpoint}", item = false }
    },
  )

  targets = {
    for id in keys(local.routes) : id => contains(keys(local.functions), "api") ? "api" : id
  }

  openapi = {
    swagger = "2.0"
    info    = { title = local.prefix, version = "1.0", contact = var.owner }
    schemes = ["https"]
    securityDefinitions = {
      api_key = { type = "apiKey", name = "x-api-key", in = "header" }
    }
    paths = {
      for path in distinct([for route in local.routes : route.path]) : path => {
        for id, route in local.routes : route.method => {
          operationId = id
          parameters  = route.item ? [{ name = "id", in = "path", type = "string", required = true }] : []
          security    = contains(["health", "openapi"], id) ? [] : [{ api_key = [] }]
          responses   = { default = { description = "Lambda proxy response" } }
          "x-amazon-apigateway-integration" = {
            type       = "aws_proxy"
            httpMethod = "POST"
            uri        = aws_lambda_function.api[local.targets[id]].invoke_arn
          }
        } if route.path == path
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
