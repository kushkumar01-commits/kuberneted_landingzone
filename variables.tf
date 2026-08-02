variable "location" {
  type        = string
  description = "Azure Region for resources deployment"
  default     = "eastus"
}

variable "prefix" {
  type        = string
  description = "Naming prefix for resources"
  default     = "prod"
}

# Management Groups Map for for_each
variable "management_groups" {
  type = map(object({
    display_name               = string
    parent_management_group_id = string
  }))
  description = "Map of Management Groups to create using for_each"
  default = {
    "mg-landing-zone" = {
      display_name               = "MG-Enterprise-Landing-Zone"
      parent_management_group_id = null
    }
  }
}

# Resource Groups Map for for_each
variable "resource_groups" {
  type = map(object({
    name     = string
    location = string
    tags     = map(string)
  }))
  description = "Map of Resource Groups to create using for_each"
  default = {
    "hub" = {
      name     = "rg-hub-prod"
      location = "eastus"
      tags = {
        Environment = "Production"
        Workload    = "Hub-Network"
      }
    }
    "aks" = {
      name     = "rg-aks-prod"
      location = "eastus"
      tags = {
        Environment = "Production"
        Workload    = "AKS-Spoke"
      }
    }
  }
}

# VNets & Subnets Map for for_each
variable "vnets" {
  type = map(object({
    rg_key        = string
    address_space = list(string)
    subnets = map(object({
      address_prefixes  = list(string)
      service_endpoints = list(string)
    }))
  }))
  description = "Map of VNets and nested subnets created with for_each"
  default = {
    "vnet-hub" = {
      rg_key        = "hub"
      address_space = ["10.0.0.0/16"]
      subnets = {
        "AzureFirewallSubnet" = {
          address_prefixes  = ["10.0.1.0/26"]
          service_endpoints = []
        }
        "AzureBastionSubnet" = {
          address_prefixes  = ["10.0.2.0/26"]
          service_endpoints = []
        }
        "GatewaySubnet" = {
          address_prefixes  = ["10.0.3.0/27"]
          service_endpoints = []
        }
        "snet-hub-mgmt" = {
          address_prefixes  = ["10.0.4.0/24"]
          service_endpoints = []
        }
      }
    }
    "vnet-spoke-aks" = {
      rg_key        = "aks"
      address_space = ["10.1.0.0/16"]
      subnets = {
        "snet-aks-nodes" = {
          address_prefixes  = ["10.1.0.0/20"]
          service_endpoints = ["Microsoft.ContainerRegistry", "Microsoft.KeyVault"]
        }
        "snet-aks-appgw" = {
          address_prefixes  = ["10.1.16.0/24"]
          service_endpoints = []
        }
        "snet-aks-pe" = {
          address_prefixes  = ["10.1.17.0/24"]
          service_endpoints = []
        }
      }
    }
  }
}

# Managed Identities Map for for_each
variable "managed_identities" {
  type = map(object({
    rg_key = string
    name   = string
  }))
  description = "Map of User Assigned Managed Identities to create using for_each"
  default = {
    "aks-identity" = {
      rg_key = "aks"
      name   = "id-aks-controlplane-prod"
    }
    "appgw-identity" = {
      rg_key = "aks"
      name   = "id-appgw-ingress-prod"
    }
  }
}

# Additional AKS Nodepools Map for for_each
variable "aks_additional_node_pools" {
  type = map(object({
    vm_size              = string
    node_count           = number
    os_disk_size_gb      = number
    vnet_subnet_key      = string
    auto_scaling_enabled = bool
    min_count            = number
    max_count            = number
    mode                 = string
    node_labels          = map(string)
  }))
  description = "Map of additional AKS Node Pools to create using for_each"
  default = {
    "userpool1" = {
      vm_size              = "Standard_D4s_v7"
      node_count           = 2
      os_disk_size_gb      = 128
      vnet_subnet_key      = "vnet-spoke-aks:snet-aks-nodes"
      auto_scaling_enabled = true
      min_count            = 2
      max_count            = 5
      mode                 = "User"
      node_labels = {
        workload = "user-apps"
      }
    }
  }
}

# Key Vault SKU
variable "key_vault_sku" {
  type    = string
  default = "standard"
}

# ACR SKU
variable "acr_sku" {
  type    = string
  default = "Premium" # Required for Private Endpoints
}

# Feature flag for VPN Gateway (Requires 4th Public IP; default false to respect subscription quota of 3 Public IPs)
variable "enable_vpn_gateway" {
  type        = bool
  description = "Enable VPN Gateway (Requires additional Public IP quota)"
  default     = false
}

