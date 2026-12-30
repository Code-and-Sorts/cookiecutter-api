locals {
  api_tables = { for container in var.database.containers : container.name => var.database.throughput }
  extra_tables = merge([
    for database, config in var.database.databases : {
      for container in config.containers : "${database}.${container.name}" => coalesce(config.throughput, var.database.throughput)
    }
  ]...)
  provisioned = var.database.capacity == "provisioned"
}

resource "aws_dynamodb_table" "this" {
  for_each = merge(local.api_tables, local.extra_tables)

  name                        = "${local.prefix}.${each.key}"
  billing_mode                = local.provisioned ? "PROVISIONED" : "PAY_PER_REQUEST"
  read_capacity               = local.provisioned ? each.value : null
  write_capacity              = local.provisioned ? each.value : null
  deletion_protection_enabled = var.database.delete_lock
  hash_key                    = "id"

  attribute {
    name = "id"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }

  server_side_encryption {
    enabled = true
  }

  lifecycle {
    prevent_destroy = true
  }
}
