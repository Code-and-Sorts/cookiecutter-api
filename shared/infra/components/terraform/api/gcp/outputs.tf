output "api_url" {
  description = "Public API Gateway URL."
  value       = "https://${google_api_gateway_gateway.api.default_hostname}"
}

output "api_key" {
  description = "Send this key in the x-api-key header."
  value       = google_apikeys_key.api.key_string
  sensitive   = true
}

output "app_name" {
  description = "Cloud Run function name."
  value       = google_cloudfunctions2_function.api.name
}

output "app_hosting" {
  description = "Hosting for the API."
  value       = var.compute.hosting
}
