data "azurerm_resource_group" "demo" {
  name = "rg-pipeline-demo"
}

resource "azurerm_virtual_network" "demo" {
  name                = "vnet-pipeline-demo"
  address_space       = ["10.10.0.0/16"]
  location            = data.azurerm_resource_group.demo.location
  resource_group_name = data.azurerm_resource_group.demo.name

  tags = {
    project    = "pipeline"
    ephemeral  = "true"
    expiry     = "2026-12-29"
    managed_by = "terraform"
  }
}