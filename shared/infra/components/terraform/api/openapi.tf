locals {
  contract     = yamldecode(file("${path.module}/${var.gateway.openapi_file}"))
  http_methods = ["get", "put", "post", "delete", "options", "head", "patch", "trace"]
  operations = flatten([
    for path, item in local.contract.paths : [
      for method, operation in item : {
        path      = path
        method    = method
        operation = operation
      } if contains(local.http_methods, method)
    ]
  ])

  public_paths = {
    for op in local.operations : (op.operation.operationId == "getApiDescription" ? "openapi" : "health") => op.path
    if contains(["getApiDescription", "getApiHealth"], op.operation.operationId)
  }

  # Fail closed if an edit removes the API key or makes a resource anonymous.
  contract_valid = try(
    startswith(local.contract.openapi, "3.1.") &&
    alltrue([for item in local.contract.paths : !contains(keys(item), "$ref")]) &&
    jsonencode(local.contract.components.securitySchemes) == jsonencode({
      Credential = { type = "apiKey", in = "header", name = "x-api-key" }
    }) &&
    jsonencode(local.contract.security) == jsonencode([{ Credential = [] }]) &&
    local.public_paths.openapi == "/openapi.json" &&
    length(distinct([for op in local.operations : op.operation.operationId])) == length(local.operations) &&
    alltrue([
      for op in local.operations :
      contains(values(local.public_paths), op.path) ? (
        op.method == "get" &&
        jsonencode(op.operation.security) == "[]" &&
        contains(op.operation.tags, "_system") &&
        (op.operation.operationId == "getApiDescription" || can(regex("^/[a-z0-9][a-z0-9-]*$", op.path)))
      ) : jsonencode(try(op.operation.security, local.contract.security)) == jsonencode(local.contract.security)
    ]), false
  )
}
