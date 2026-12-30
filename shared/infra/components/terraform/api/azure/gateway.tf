locals {
  # APIM ignores OpenAPI security requirements. Isolate anonymous GETs from the subscription-protected API.
  protected_paths = {
    for path, operations in local.import_paths : path => operations
    if !contains(values(local.public_paths), path)
  }

  backend_url = "https://${local.app_hostname}/api"
  apim_spec = {
    openapi = "3.0.3"
    servers = [{ url = local.backend_url }]
  }

  backend_policy = <<-XML
    <policies>
      <inbound>
        <base />%s
        <authentication-managed-identity resource="${azuread_application.api.client_id}" client-id="${azurerm_user_assigned_identity.gateway.client_id}" />
        <set-header name="x-api-key" exists-action="delete" />
      </inbound>
      <backend>
        <base />
      </backend>
      <outbound>
        <base />
      </outbound>
      <on-error>
        <base />
      </on-error>
    </policies>
  XML
}

resource "azurerm_api_management" "this" {
  name                 = local.names.api_management_service.name_unique
  resource_group_name  = azurerm_resource_group.this["gateway"].name
  location             = azurerm_resource_group.this["gateway"].location
  publisher_name       = var.owner.name
  publisher_email      = var.owner.email
  sku_name             = "${var.gateway.sku}_${var.gateway.capacity}"
  virtual_network_type = "External"
  tags                 = local.tags

  virtual_network_configuration {
    subnet_id = azurerm_subnet.gateway.id
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.gateway.id]
  }

  depends_on = [azurerm_subnet_network_security_group_association.gateway]
}

resource "azurerm_api_management_logger" "this" {
  name                = "appi"
  api_management_name = azurerm_api_management.this.name
  resource_group_name = azurerm_resource_group.this["gateway"].name
  resource_id         = azurerm_application_insights.this.id

  application_insights {
    connection_string = azurerm_application_insights.this.connection_string
  }
}

resource "azurerm_api_management_api" "api" {
  name                  = var.name
  resource_group_name   = azurerm_resource_group.this["gateway"].name
  api_management_name   = azurerm_api_management.this.name
  revision              = "1"
  display_name          = var.name
  path                  = var.gateway.path
  protocols             = ["https"]
  service_url           = local.backend_url
  subscription_required = true

  import {
    content_format = "openapi+json"
    content_value = jsonencode(merge(local.apim_spec, {
      info  = { title = var.name, version = local.contract.info.version }
      paths = local.protected_paths
    }))
  }

  subscription_key_parameter_names {
    header = "x-api-key"
    query  = "api-key"
  }

  lifecycle {
    precondition {
      condition     = local.contract_valid
      error_message = "Only the OpenAPI document and optional health GET may be public. Protect all resource routes with x-api-key."
    }
  }
}

# Import now manages operations. Deleting the old Terraform resources could delete newly imported operations.
removed {
  from = azurerm_api_management_api_operation.api
  lifecycle {
    destroy = false
  }
}

removed {
  from = azurerm_api_management_api_operation.public
  lifecycle {
    destroy = false
  }
}

removed {
  from = azurerm_api_management_api_operation.health
  lifecycle {
    destroy = false
  }
}

resource "azurerm_api_management_api_policy" "api" {
  api_name            = azurerm_api_management_api.api.name
  api_management_name = azurerm_api_management.this.name
  resource_group_name = azurerm_resource_group.this["gateway"].name
  xml_content         = format(local.backend_policy, "")
}

resource "azurerm_api_management_api_diagnostic" "api" {
  identifier               = "applicationinsights"
  api_name                 = azurerm_api_management_api.api.name
  api_management_name      = azurerm_api_management.this.name
  resource_group_name      = azurerm_resource_group.this["gateway"].name
  api_management_logger_id = azurerm_api_management_logger.this.id
  sampling_percentage      = 100
  always_log_errors        = true
  verbosity                = "information"
}

moved {
  from = azurerm_api_management_api.health[0]
  to   = azurerm_api_management_api.public["health"]
}

resource "azurerm_api_management_api" "public" {
  for_each = local.public_paths

  name                  = "${var.name}-${each.key}"
  resource_group_name   = azurerm_resource_group.this["gateway"].name
  api_management_name   = azurerm_api_management.this.name
  revision              = "1"
  display_name          = "${var.name} ${each.key}"
  path                  = "${var.gateway.path}${each.value}"
  protocols             = ["https"]
  service_url           = local.backend_url
  subscription_required = false

  import {
    content_format = "openapi+json"
    content_value = jsonencode(merge(local.apim_spec, {
      info  = { title = "${var.name} ${each.key}", version = local.contract.info.version }
      paths = { "/" = { get = local.import_paths[each.value].get } }
    }))
  }
}

moved {
  from = azurerm_api_management_api_policy.health[0]
  to   = azurerm_api_management_api_policy.public["health"]
}

resource "azurerm_api_management_api_policy" "public" {
  for_each = local.public_paths

  api_name            = azurerm_api_management_api.public[each.key].name
  api_management_name = azurerm_api_management.this.name
  resource_group_name = azurerm_resource_group.this["gateway"].name
  xml_content         = format(local.backend_policy, "\n    <rewrite-uri template=\"${each.value}\" />")
}

resource "azurerm_api_management_product" "api" {
  product_id            = var.name
  resource_group_name   = azurerm_resource_group.this["gateway"].name
  api_management_name   = azurerm_api_management.this.name
  display_name          = var.name
  subscription_required = true
  approval_required     = false
  published             = true
}

resource "azurerm_api_management_product_api" "api" {
  product_id          = azurerm_api_management_product.api.product_id
  api_name            = azurerm_api_management_api.api.name
  api_management_name = azurerm_api_management.this.name
  resource_group_name = azurerm_resource_group.this["gateway"].name
}

resource "azurerm_api_management_subscription" "api" {
  display_name        = "${local.prefix} default"
  api_management_name = azurerm_api_management.this.name
  resource_group_name = azurerm_resource_group.this["gateway"].name
  product_id          = azurerm_api_management_product.api.id
  state               = "active"
  allow_tracing       = false
}
