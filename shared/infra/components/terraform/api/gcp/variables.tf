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
  description = "Google Cloud region shared by API Gateway, Cloud Run functions and Firestore."
}

variable "tags" {
  type        = map(string)
  default     = {}
  description = "Labels for resources that support them."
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
  description = "IPv4 subnet for Direct VPC egress."

  validation {
    condition     = can(cidrnetmask(var.network.address_space)) && try(tonumber(split("/", var.network.address_space)[1]) <= 26, false)
    error_message = "network.address_space must be an IPv4 CIDR block of /26 or larger."
  }
}

variable "compute" {
  type = object({
    hosting       = string
    sku           = string
    runtime       = object({ name = string, version = string, entry_point = optional(string, "api") })
    min_instances = optional(number, 0)
    max_instances = optional(number, 100)
    app_settings  = optional(map(string), {})
  })
  description = "Cloud Run function memory, runtime, scaling and environment variables."

  validation {
    condition     = var.compute.hosting == "cloud_run_function" && contains(["256Mi", "512Mi", "1Gi", "2Gi", "4Gi", "8Gi"], var.compute.sku)
    error_message = "Use cloud_run_function with 256Mi, 512Mi, 1Gi, 2Gi, 4Gi or 8Gi of memory."
  }

  validation {
    condition = (
      var.compute.min_instances >= 0 &&
      var.compute.max_instances >= max(1, var.compute.min_instances) &&
      alltrue([for n in [var.compute.min_instances, var.compute.max_instances] : n == floor(n)])
    )
    error_message = "Instance counts must be whole numbers, with 0 <= min_instances <= max_instances and max_instances >= 1."
  }
}

variable "database" {
  type = object({
    capacity    = string
    containers  = list(object({ name = string }))
    delete_lock = optional(bool, false)
    databases = optional(map(object({
      containers = optional(list(object({ name = string })), [])
    })), {})
  })
  description = "Serverless Firestore databases. Collections are created on first write."

  validation {
    condition     = var.database.capacity == "serverless"
    error_message = "Firestore capacity must be serverless."
  }

  validation {
    condition = alltrue([
      for name in keys(var.database.databases) : name != var.name && can(regex("^[a-z][a-z0-9-]*[a-z0-9]$", name))
    ])
    error_message = "Extra database names must be lowercase kebab-case and differ from the API database."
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
    condition     = var.gateway.sku == "standard" && var.gateway.capacity == 1
    error_message = "API Gateway scales automatically. Use standard with capacity 1."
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
