terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
  }

  backend "azurerm" {
    resource_group_name  = "rg-tfstate-pipeline"
    storage_account_name = "sttfpipeline482131"
    container_name       = "tfstate-pipeline"
    key                  = "pipeline-demo.tfstate"
    use_azuread_auth     = true
  }
}

provider "azurerm" {
  features {}
}