locals {
  backend_uri = google_cloudfunctions2_function.api.service_config[0].uri

  # API Gateway supplies its own hostname. The consumer spec uses a relative server URL.
  openapi = merge(
    { for key, value in local.contract : key => value if key != "servers" },
    {
      info = merge(local.contract.info, { contact = var.owner })
      "x-google-api-management" = {
        backends = {
          api = {
            address         = local.backend_uri
            jwtAudience     = local.backend_uri
            pathTranslation = "APPEND_PATH_TO_ADDRESS"
          }
        }
      }
      "x-google-backend" = "api"
    },
  )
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

    precondition {
      condition     = local.contract_valid
      error_message = "The OpenAPI contract must require x-api-key on all operations except OpenAPI and optional health."
    }

    precondition {
      condition     = alltrue([for op in local.operations : !contains(keys(op.operation), "x-google-backend")])
      error_message = "Operations must inherit the gateway's IAM-protected Cloud Run backend."
    }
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
