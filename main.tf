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

resource "azurerm_network_security_group" "demo" {
  name                = "nsg-pipeline-demo"
  location            = data.azurerm_resource_group.demo.location
  resource_group_name = data.azurerm_resource_group.demo.name
}

resource "azurerm_network_security_rule" "ssh" {
  name                        = "allow-ssh"
  priority                    = 100
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = "22"
  source_address_prefix       = "10.10.0.0/16"
  destination_address_prefix  = "*"
  resource_group_name         = data.azurerm_resource_group.demo.name
  network_security_group_name = azurerm_network_security_group.demo.name
}