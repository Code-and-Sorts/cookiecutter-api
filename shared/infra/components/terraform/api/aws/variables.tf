variable "name" {
  type        = string
  description = "Project name in kebab-case."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*$", var.name))
    error_message = "name must be lowercase kebab-case."
  }
}

variable "stage" {
  type        = string
  description = "Environment (stack) name, such as dev or prod."

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{0,7}$", var.stage))
    error_message = "stage must be at most 8 lowercase letters and digits."
  }
}

variable "region" {
  type        = string
  description = "AWS region for the stack."
}

variable "tags" {
  type        = map(string)
  default     = {}
  description = "Tags for resources that support them."
}

variable "owner" {
  type = object({
    name  = string
    email = string
  })
  description = "Contact for the OpenAPI document."
}

variable "network" {
  type = object({
    address_space = optional(string, "10.20.0.0/16")
  })
  default     = {}
  description = "VPC CIDR, split into two private subnets."

  validation {
    condition     = can(cidrnetmask(var.network.address_space)) && try(contains(range(16, 28), tonumber(split("/", var.network.address_space)[1])), false)
    error_message = "network.address_space must be an IPv4 CIDR from /16 to /27."
  }
}

variable "compute" {
  type = object({
    hosting = string
    sku     = string
    runtime = object({
      name     = string
      version  = string
      handlers = map(string)
    })
    max_instances = optional(number, -1)
    app_settings  = optional(map(string), {})
  })
  description = "Lambda memory, runtime, handlers, reserved concurrency (-1 uses the shared pool) and environment."

  validation {
    condition     = var.compute.hosting == "lambda" && can(regex("^(128|256|512|1024|2048|4096|8192|10240)Mi$", var.compute.sku))
    error_message = "Choose lambda and a supported memory SKU, for example 512Mi."
  }

  validation {
    condition     = var.compute.max_instances == -1 || (var.compute.max_instances >= 1 && floor(var.compute.max_instances) == var.compute.max_instances)
    error_message = "compute.max_instances must be -1 or a positive whole number per function."
  }
}

variable "database" {
  type = object({
    capacity   = string
    throughput = optional(number, 5)
    containers = list(object({
      name          = string
      partition_key = optional(list(string), ["/id"])
    }))
    delete_lock = optional(bool, false)
    databases = optional(map(object({
      throughput = optional(number)
      containers = list(object({
        name          = string
        partition_key = optional(list(string), ["/id"])
      }))
    })), {})
  })
  description = "One DynamoDB table per container. Provisioned tables use throughput for both read and write units."

  validation {
    condition = contains(["serverless", "provisioned"], var.database.capacity) && alltrue([
      for n in concat([var.database.throughput], [for db in values(var.database.databases) : coalesce(db.throughput, var.database.throughput)]) :
      n >= 1 && n == floor(n)
    ])
    error_message = "Use serverless or provisioned capacity and a positive integer throughput."
  }

  validation {
    condition = alltrue([
      for container in concat(var.database.containers, flatten([for db in values(var.database.databases) : db.containers])) :
      can(regex("^[A-Za-z0-9_-]+$", container.name)) && container.partition_key == tolist(["/id"])
    ])
    error_message = "Tables use a single /id partition key. Container names must use letters, digits, underscores or hyphens."
  }

  validation {
    condition = alltrue([
      for name in keys(var.database.databases) : can(regex("^[a-z][a-z0-9-]*$", name))
    ])
    error_message = "Extra database names must be lowercase kebab-case."
  }
}

variable "gateway" {
  type = object({
    sku             = string
    capacity        = optional(number, 1)
    health_endpoint = optional(string, "")
    routes = list(object({
      name       = string
      endpoint   = string
      operations = list(string)
    }))
  })
  description = "Gateway tier and routes. OpenAPI and the optional health endpoint are public. Resource routes require an API key."

  validation {
    condition     = var.gateway.sku == "regional" && var.gateway.capacity == 1
    error_message = "API Gateway scales automatically. Use regional with capacity 1."
  }

  validation {
    condition = (
      var.gateway.health_endpoint != "openapi.json" &&
      !contains(var.gateway.routes[*].endpoint, "openapi.json") &&
      !contains(var.gateway.routes[*].endpoint, var.gateway.health_endpoint)
    )
    error_message = "OpenAPI, health and resource routes must have distinct paths."
  }
}
