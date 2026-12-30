locals {
  # APIM and REST API imports need inline response descriptions. The runtime validates the 3.1 models.
  import_paths = {
    for path, item in local.contract.paths : path => {
      for method, operation in item : method => {
        operationId = operation.operationId
        summary     = operation.summary
        tags        = operation.tags
        parameters = [
          for parameter in concat(try(item.parameters, []), try(operation.parameters, [])) :
          merge(parameter, { schema = { for k, v in parameter.schema : k => v if k != "default" } })
        ]
        responses = {
          for code, response in operation.responses : code => {
            description = try(response.description, local.contract.components.responses[trimprefix(response["$ref"], "#/components/responses/")].description)
          }
        }
      } if contains(local.http_methods, method)
    }
  }
}
