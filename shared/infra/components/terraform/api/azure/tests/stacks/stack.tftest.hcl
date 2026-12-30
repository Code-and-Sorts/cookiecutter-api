mock_provider "azurerm" {
  source          = "./tests/mocks/azurerm"
  override_during = plan
}

mock_provider "azuread" {
  source          = "./tests/mocks/azuread"
  override_during = plan
}

mock_provider "azapi" {
  override_during = plan
}

run "stack_plans" {
  command = plan

  assert {
    condition = (
      azurerm_api_management_api.api.subscription_required &&
      toset(keys(jsondecode(azurerm_api_management_api.api.import[0].content_value).paths)) ==
      setsubtract(toset(keys(local.contract.paths)), toset(values(local.public_paths))) &&
      alltrue([
        for op in local.operations :
        jsondecode(azurerm_api_management_api.api.import[0].content_value).paths[op.path][op.method].operationId == op.operation.operationId
        if !contains(values(local.public_paths), op.path)
      ]) &&
      alltrue([
        for key, path in local.public_paths :
        jsondecode(azurerm_api_management_api.public[key].import[0].content_value).paths["/"].get.operationId == local.contract.paths[path].get.operationId &&
        azurerm_api_management_api.public[key].path == "${var.gateway.path}${path}" &&
        !azurerm_api_management_api.public[key].subscription_required
      ])
    )
    error_message = "Only anonymous GETs belong in public APIM imports. All other contract paths must require a subscription."
  }
}
