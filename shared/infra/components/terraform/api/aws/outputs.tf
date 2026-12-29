output "api_url" {
  description = "API Gateway URL including the stage."
  value       = aws_api_gateway_stage.api.invoke_url
}

output "api_key" {
  description = "Send this key in the x-api-key header."
  value       = aws_api_gateway_api_key.api.value
  sensitive   = true
}

output "app_hosting" {
  description = "Hosting for the API."
  value       = var.compute.hosting
}

output "function_names" {
  description = "Lambda function names by handler."
  value       = { for key, fn in aws_lambda_function.api : key => fn.function_name }
}
