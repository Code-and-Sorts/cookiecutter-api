resource "google_firestore_database" "this" {
  for_each = setunion(toset([var.name]), toset(keys(var.database.databases)))

  name                    = "${substr(each.key, 0, 47)}-${var.stage}-${substr(sha256(each.key), 0, 6)}"
  location_id             = var.region
  type                    = "FIRESTORE_NATIVE"
  delete_protection_state = var.database.delete_lock ? "DELETE_PROTECTION_ENABLED" : "DELETE_PROTECTION_DISABLED"
  deletion_policy         = "DELETE"

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.api]
}

resource "google_project_iam_member" "database" {
  project = local.project_id
  role    = "roles/datastore.user"
  member  = google_service_account.api["app"].member

  condition {
    title      = local.prefix
    expression = "resource.name == \"${google_firestore_database.this[var.name].id}\""
  }
}
