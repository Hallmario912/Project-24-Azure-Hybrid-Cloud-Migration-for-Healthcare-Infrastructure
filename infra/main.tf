locals {
  # Pin the approved region, SKUs and topology. Environment identifiers live in tfvars.
  location = "westus3"
  prefix   = "p24"
  vm_size  = "Standard_D2as_v6"
  tags     = { project = "P24", environment = "lab", owner = var.owner, expires_on = var.expires_on }
}

# Group lab resources for scoped permissions, inventory and teardown.
resource "azurerm_resource_group" "lab" {
  name     = "${local.prefix}-rg-westus3"
  location = local.location
  tags     = local.tags
}
