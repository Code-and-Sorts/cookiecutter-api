locals {
  tables = { for key in keys(local.api_tables) : key => aws_dynamodb_table.this[key].name }
  app_settings = merge(
    { for key, value in var.compute.app_settings : key => templatestring(value, { tables = local.tables }) },
    {
      OTEL_SERVICE_NAME = var.name
      OTEL_RESOURCE_ATTRIBUTES = join(",", [
        "deployment.environment.name=${var.stage}",
        "cloud.region=${var.region}",
        "cloud.platform=aws_lambda",
      ])
    }
  )
  functions = {
    for key, config in var.compute.runtime.handlers : key => {
      name    = "${local.prefix}-${key == "api" ? "api" : substr(sha256(key), 0, 12)}"
      handler = config.handler
    }
  }
}

data "archive_file" "function" {
  type        = "zip"
  source_dir  = "${path.module}/../../../.function"
  output_path = "${path.module}/function.zip"
}

resource "aws_cloudwatch_log_group" "function" {
  for_each = local.functions

  name              = "/aws/lambda/${each.value.name}"
  retention_in_days = 365
}

resource "aws_lambda_function" "api" {
  for_each = local.functions

  function_name                  = each.value.name
  description                    = "${var.name} ${var.stage} ${each.key}"
  role                           = aws_iam_role.function.arn
  filename                       = data.archive_file.function.output_path
  source_code_hash               = data.archive_file.function.output_base64sha256
  runtime                        = "${var.compute.runtime.name}${var.compute.runtime.version}"
  handler                        = each.value.handler
  memory_size                    = tonumber(trimsuffix(var.compute.sku, "Mi"))
  reserved_concurrent_executions = var.compute.max_instances
  timeout                        = 28

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = local.app_settings
  }

  vpc_config {
    subnet_ids         = aws_subnet.api[*].id
    security_group_ids = [aws_security_group.function.id]
  }

  depends_on = [aws_iam_role_policy.function, aws_vpc_security_group_egress_rule.database, aws_route_table_association.api]
}
