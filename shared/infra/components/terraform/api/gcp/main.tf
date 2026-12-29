data "google_project" "current" {}

locals {
  project_id = trimprefix(data.google_project.current.id, "projects/")
  # Keep stage and a stable suffix even on the shortest resource IDs (service accounts).
  prefix = "${trim(substr(replace(var.name, "/-+/", "-"), 0, 10), "-")}-${var.stage}-${substr(sha256(var.name), 0, 6)}"
  labels = merge(var.tags, { stage = var.stage })
}

resource "google_project_service" "api" {
  for_each = toset([
    "apigateway.googleapis.com",
    "apikeys.googleapis.com",
    "artifactregistry.googleapis.com",
    "cloudbuild.googleapis.com",
    "cloudfunctions.googleapis.com",
    "compute.googleapis.com",
    "firestore.googleapis.com",
    "iam.googleapis.com",
    "run.googleapis.com",
    "servicecontrol.googleapis.com",
    "servicemanagement.googleapis.com",
    "storage.googleapis.com",
  ])

  project            = local.project_id
  service            = each.key
  disable_on_destroy = false
}
