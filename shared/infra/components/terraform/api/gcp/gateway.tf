locals {
  operations = {
    list      = { method = "get", item = false }
    get_by_id = { method = "get", item = true }
    create    = { method = "post", item = false }
    update    = { method = "patch", item = true }
    replace   = { method = "put", item = true }
    delete    = { method = "delete", item = true }
  }

  paths = merge([
    for route in var.gateway.routes : {
      for item in [false, true] : "/${route.endpoint}${item ? "/{id}" : ""}" => {
        for op in route.operations : local.operations[op].method => {
          operationId = "${route.name}_${op}"
          parameters  = item ? [{ name = "id", in = "path", type = "string", required = true }] : []
          responses   = { default = { description = "API response" } }
        } if local.operations[op].item == item
      } if anytrue([for op in route.operations : local.operations[op].item == item])
    }
  ]...)

  openapi = {
    swagger = "2.0"
    info    = { title = local.prefix, version = "1.0", contact = var.owner }
    schemes = ["https"]
    "x-google-backend" = {
      address          = google_cloudfunctions2_function.api.service_config[0].uri
      path_translation = "APPEND_PATH_TO_ADDRESS"
    }
    securityDefinitions = {
      api_key = { type = "apiKey", name = "x-api-key", in = "header" }
    }
    security = [{ api_key = [] }]
    paths = merge(
      local.paths,
      {
        "/openapi.json" = {
          get = {
            operationId = "openapi"
            security    = []
            responses   = { "200" = { description = "OpenAPI description" } }
          }
        }
      },
      var.gateway.health_endpoint == "" ? {} : {
        "/${var.gateway.health_endpoint}" = {
          get = {
            operationId = "health"
            security    = []
            responses   = { "200" = { description = "Healthy" } }
          }
        }
      },
    )
  }
}

resource "google_cloud_run_v2_service_iam_member" "gateway" {
  location = var.region
  name     = google_cloudfunctions2_function.api.name
  role     = "roles/run.invoker"
  member   = google_service_account.api["gw"].member
}

resource "google_api_gateway_api" "api" {
  provider = google-beta
  api_id   = local.prefix
  labels   = local.labels

  depends_on = [google_project_service.api]
}

resource "google_api_gateway_api_config" "api" {
  provider             = google-beta
  api                  = google_api_gateway_api.api.api_id
  api_config_id_prefix = "api-"
  labels               = local.labels

  gateway_config {
    backend_config {
      google_service_account = google_service_account.api["gw"].email
    }
  }

  openapi_documents {
    document {
      path     = "openapi.json"
      contents = base64encode(jsonencode(local.openapi))
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_api_gateway_gateway" "api" {
  provider   = google-beta
  gateway_id = local.prefix
  region     = var.region
  api_config = google_api_gateway_api_config.api.name
  labels     = local.labels

  depends_on = [google_cloud_run_v2_service_iam_member.gateway]
}

resource "google_project_service" "gateway" {
  project            = local.project_id
  service            = google_api_gateway_api.api.managed_service
  disable_on_destroy = true

  depends_on = [google_api_gateway_api_config.api]
}

resource "google_apikeys_key" "api" {
  name    = local.prefix
  project = local.project_id

  restrictions {
    api_targets {
      service = google_project_service.gateway.service
    }
  }
}
