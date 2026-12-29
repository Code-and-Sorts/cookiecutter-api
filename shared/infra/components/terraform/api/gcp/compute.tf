resource "google_service_account" "api" {
  for_each = toset(["app", "gw", "ci"])

  account_id = "${local.prefix}-${each.key}"

  depends_on = [google_project_service.api]
}

resource "google_project_iam_member" "build" {
  for_each = toset(["roles/logging.logWriter", "roles/artifactregistry.writer"])

  project = local.project_id
  role    = each.key
  member  = google_service_account.api["ci"].member
}

resource "google_project_iam_member" "source" {
  project = local.project_id
  role    = "roles/storage.objectViewer"
  member  = google_service_account.api["ci"].member

  condition {
    title = "${local.prefix}-sources"
    expression = join(" || ", [
      for bucket in ["${google_storage_bucket.source.name}/", "gcf-v2-sources-", "gcf-v2-uploads-", "run-sources-"] :
      "resource.name.startsWith('projects/_/buckets/${bucket}')"
    ])
  }
}

data "archive_file" "function" {
  type             = "zip"
  source_dir       = "${path.module}/../../../.function"
  output_path      = "${path.module}/function.zip"
  output_file_mode = "0644"
}

resource "google_storage_bucket" "source" {
  name                        = "${local.project_id}-${local.prefix}-src"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  labels                      = local.labels

  versioning {
    enabled = true
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.api]
}

resource "google_storage_bucket_object" "function" {
  bucket = google_storage_bucket.source.name
  name   = "function-${data.archive_file.function.output_sha256}.zip"
  source = data.archive_file.function.output_path

  lifecycle {
    create_before_destroy = true
  }
}

resource "google_cloudfunctions2_function" "api" {
  name     = local.prefix
  location = var.region
  labels   = local.labels

  build_config {
    runtime         = "${var.compute.runtime.name}${var.compute.runtime.version}"
    entry_point     = var.compute.runtime.entry_point
    service_account = google_service_account.api["ci"].name

    source {
      storage_source {
        bucket = google_storage_bucket.source.name
        object = google_storage_bucket_object.function.name
      }
    }
  }

  service_config {
    service_account_email = google_service_account.api["app"].email
    available_memory      = var.compute.sku
    min_instance_count    = var.compute.min_instances
    max_instance_count    = var.compute.max_instances
    # API Gateway uses the authenticated run.app URL.
    ingress_settings  = "ALLOW_ALL"
    direct_vpc_egress = "VPC_EGRESS_ALL_TRAFFIC"

    direct_vpc_network_interface {
      network    = google_compute_network.api.name
      subnetwork = google_compute_subnetwork.api.name
    }

    environment_variables = merge({
      for key, value in var.compute.app_settings : key => templatestring(value, {
        project_id    = local.project_id
        database_name = google_firestore_database.this[var.name].name
      })
      }, {
      OTEL_SERVICE_NAME = var.name
      OTEL_RESOURCE_ATTRIBUTES = join(",", [
        "deployment.environment.name=${var.stage}",
        "cloud.region=${var.region}",
        "cloud.platform=gcp_cloud_functions",
      ])
    })
  }

  depends_on = [google_project_iam_member.build, google_project_iam_member.source, google_project_iam_member.database]
}
