locals {
  # Preserve the stage and a unique suffix within Lambda's 64-character name limit.
  prefix = "${substr(var.name, 0, 28)}-${var.stage}-${substr(sha256(var.name), 0, 8)}"
}
