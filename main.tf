# -----------------------------------------------------------------------------
# 1. MANAGEMENT GROUP (Tenant -> MG)
# -----------------------------------------------------------------------------
resource "azurerm_management_group" "mg" {
  for_each                   = var.management_groups
  name                       = each.key
  display_name               = each.value.display_name
  parent_management_group_id = each.value.parent_management_group_id
}

# -----------------------------------------------------------------------------
# 2. RESOURCE GROUPS (for_each for rg-hub-prod and rg-aks-prod)
# -----------------------------------------------------------------------------
resource "azurerm_resource_group" "rg" {
  for_each = var.resource_groups
  name     = each.value.name
  location = each.value.location
  tags     = each.value.tags
}

# -----------------------------------------------------------------------------
# 3. LOG ANALYTICS WORKSPACE (In rg-hub-prod)
# -----------------------------------------------------------------------------
resource "azurerm_log_analytics_workspace" "law" {
  name                = "law-central-prod"
  location            = azurerm_resource_group.rg["hub"].location
  resource_group_name = azurerm_resource_group.rg["hub"].name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = azurerm_resource_group.rg["hub"].tags
}

# -----------------------------------------------------------------------------
# 4. VIRTUAL NETWORKS (for_each for Hub VNet and Spoke VNet)
# -----------------------------------------------------------------------------
resource "azurerm_virtual_network" "vnet" {
  for_each            = var.vnets
  name                = each.key
  location            = azurerm_resource_group.rg[each.value.rg_key].location
  resource_group_name = azurerm_resource_group.rg[each.value.rg_key].name
  address_space       = each.value.address_space
  tags                = azurerm_resource_group.rg[each.value.rg_key].tags
}

# -----------------------------------------------------------------------------
# 5. SUBNETS (Flattened for_each across all VNets and Subnets)
# -----------------------------------------------------------------------------
locals {
  subnet_flat_list = flatten([
    for vnet_key, vnet_val in var.vnets : [
      for snet_key, snet_val in vnet_val.subnets : {
        composite_key     = "${vnet_key}:${snet_key}"
        vnet_key          = vnet_key
        subnet_name       = snet_key
        address_prefixes  = snet_val.address_prefixes
        service_endpoints = snet_val.service_endpoints
        rg_key            = vnet_val.rg_key
      }
    ]
  ])
  subnets_map = { for item in local.subnet_flat_list : item.composite_key => item }
}

resource "azurerm_subnet" "snet" {
  for_each             = local.subnets_map
  name                 = each.value.subnet_name
  resource_group_name  = azurerm_resource_group.rg[each.value.rg_key].name
  virtual_network_name = azurerm_virtual_network.vnet[each.value.vnet_key].name
  address_prefixes     = each.value.address_prefixes
  service_endpoints    = each.value.service_endpoints
}

# -----------------------------------------------------------------------------
# 6. VNET PEERING (Hub <-> Spoke using for_each)
# -----------------------------------------------------------------------------
locals {
  peerings = {
    "hub-to-spoke" = {
      name                  = "peer-hub-to-spoke-aks"
      source_vnet           = "vnet-hub"
      source_rg             = "hub"
      remote_vnet_id        = azurerm_virtual_network.vnet["vnet-spoke-aks"].id
      allow_gateway_transit = true
      use_remote_gateways   = false
    }
    "spoke-to-hub" = {
      name                  = "peer-spoke-aks-to-hub"
      source_vnet           = "vnet-spoke-aks"
      source_rg             = "aks"
      remote_vnet_id        = azurerm_virtual_network.vnet["vnet-hub"].id
      allow_gateway_transit = false
      use_remote_gateways   = false
    }
  }
}

resource "azurerm_virtual_network_peering" "peering" {
  for_each                     = local.peerings
  name                         = each.value.name
  resource_group_name          = azurerm_resource_group.rg[each.value.source_rg].name
  virtual_network_name         = azurerm_virtual_network.vnet[each.value.source_vnet].name
  remote_virtual_network_id    = each.value.remote_vnet_id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
  allow_gateway_transit        = each.value.allow_gateway_transit
  use_remote_gateways          = each.value.use_remote_gateways
}

# -----------------------------------------------------------------------------
# 7. HUB RESOURCES: PUBLIC IPs, FIREWALL, BASTION, VPN GATEWAY
# -----------------------------------------------------------------------------

# Public IPs Map for Hub Services (Max 3 Public IPs for subscription regional quota)
locals {
  hub_pips = merge(
    {
      "fw-pip"      = "pip-fw-hub-prod"
      "bastion-pip" = "pip-bastion-hub-prod"
    },
    var.enable_vpn_gateway ? { "vpngw-pip" = "pip-vpngw-hub-prod" } : {}
  )
}

resource "azurerm_public_ip" "hub_pip" {
  for_each            = local.hub_pips
  name                = each.value
  location            = azurerm_resource_group.rg["hub"].location
  resource_group_name = azurerm_resource_group.rg["hub"].name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = azurerm_resource_group.rg["hub"].tags
}

# Azure Firewall
resource "azurerm_firewall" "fw" {
  name                = "afw-hub-prod"
  location            = azurerm_resource_group.rg["hub"].location
  resource_group_name = azurerm_resource_group.rg["hub"].name
  sku_name            = "AZFW_VNet"
  sku_tier            = "Standard"

  ip_configuration {
    name                 = "fw-ipconfig"
    subnet_id            = azurerm_subnet.snet["vnet-hub:AzureFirewallSubnet"].id
    public_ip_address_id = azurerm_public_ip.hub_pip["fw-pip"].id
  }

  tags = azurerm_resource_group.rg["hub"].tags
}

# Azure Bastion Host
resource "azurerm_bastion_host" "bastion" {
  name                = "bas-hub-prod"
  location            = azurerm_resource_group.rg["hub"].location
  resource_group_name = azurerm_resource_group.rg["hub"].name

  ip_configuration {
    name                 = "bastion-ipconfig"
    subnet_id            = azurerm_subnet.snet["vnet-hub:AzureBastionSubnet"].id
    public_ip_address_id = azurerm_public_ip.hub_pip["bastion-pip"].id
  }

  tags = azurerm_resource_group.rg["hub"].tags
}

# Azure VPN Gateway (Created when var.enable_vpn_gateway = true)
resource "azurerm_virtual_network_gateway" "vpngw" {
  count               = var.enable_vpn_gateway ? 1 : 0
  name                = "vpngw-hub-prod"
  location            = azurerm_resource_group.rg["hub"].location
  resource_group_name = azurerm_resource_group.rg["hub"].name

  type     = "Vpn"
  vpn_type = "RouteBased"

  active_active = false
  bgp_enabled   = false
  sku           = "VpnGw1"

  ip_configuration {
    name                          = "vpngw-ipconfig"
    public_ip_address_id          = azurerm_public_ip.hub_pip["vpngw-pip"].id
    private_ip_address_allocation = "Dynamic"
    subnet_id                     = azurerm_subnet.snet["vnet-hub:GatewaySubnet"].id
  }

  tags = azurerm_resource_group.rg["hub"].tags
}

# -----------------------------------------------------------------------------
# 8. SPOKE RESOURCES: MANAGED IDENTITIES (for_each)
# -----------------------------------------------------------------------------
resource "azurerm_user_assigned_identity" "identity" {
  for_each            = var.managed_identities
  name                = each.value.name
  location            = azurerm_resource_group.rg[each.value.rg_key].location
  resource_group_name = azurerm_resource_group.rg[each.value.rg_key].name
  tags                = azurerm_resource_group.rg[each.value.rg_key].tags
}

# -----------------------------------------------------------------------------
# 9. SPOKE RESOURCES: CONTAINER REGISTRY (ACR)
# -----------------------------------------------------------------------------
resource "azurerm_container_registry" "acr" {
  name                = "acraksspokeprod001"
  resource_group_name = azurerm_resource_group.rg["aks"].name
  location            = azurerm_resource_group.rg["aks"].location
  sku                 = var.acr_sku
  admin_enabled       = false

  tags = azurerm_resource_group.rg["aks"].tags
}

# -----------------------------------------------------------------------------
# 10. SPOKE RESOURCES: KEY VAULT
# -----------------------------------------------------------------------------
data "azurerm_client_config" "current" {}

resource "azurerm_key_vault" "kv" {
  name                        = "kv-aks-spoke-prod-001"
  location                    = azurerm_resource_group.rg["aks"].location
  resource_group_name         = azurerm_resource_group.rg["aks"].name
  enabled_for_disk_encryption = true
  tenant_id                   = data.azurerm_client_config.current.tenant_id
  soft_delete_retention_days  = 7
  purge_protection_enabled    = true
  sku_name                    = var.key_vault_sku
  rbac_authorization_enabled  = true

  tags = azurerm_resource_group.rg["aks"].tags
}

# -----------------------------------------------------------------------------
# 11. SPOKE RESOURCES: APPLICATION GATEWAY
# -----------------------------------------------------------------------------
resource "azurerm_public_ip" "appgw_pip" {
  name                = "pip-appgw-spoke-prod"
  location            = azurerm_resource_group.rg["aks"].location
  resource_group_name = azurerm_resource_group.rg["aks"].name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = azurerm_resource_group.rg["aks"].tags
}

resource "azurerm_application_gateway" "appgw" {
  name                = "appgw-aks-prod"
  resource_group_name = azurerm_resource_group.rg["aks"].name
  location            = azurerm_resource_group.rg["aks"].location

  sku {
    name     = "Standard_v2"
    tier     = "Standard_v2"
    capacity = 2
  }

  ssl_policy {
    policy_type = "Predefined"
    policy_name = "AppGwSslPolicy20220101"
  }

  gateway_ip_configuration {
    name      = "appgw-ip-config"
    subnet_id = azurerm_subnet.snet["vnet-spoke-aks:snet-aks-appgw"].id
  }

  frontend_port {
    name = "http-port"
    port = 80
  }

  frontend_ip_configuration {
    name                 = "frontend-ip"
    public_ip_address_id = azurerm_public_ip.appgw_pip.id
  }

  backend_address_pool {
    name = "default-backend-pool"
  }

  backend_http_settings {
    name                  = "http-settings"
    cookie_based_affinity = "Disabled"
    path                  = "/"
    port                  = 80
    protocol              = "Http"
    request_timeout       = 60
  }

  http_listener {
    name                           = "http-listener"
    frontend_ip_configuration_name = "frontend-ip"
    frontend_port_name             = "http-port"
    protocol                       = "Http"
  }

  request_routing_rule {
    name                       = "rule-1"
    rule_type                  = "Basic"
    http_listener_name         = "http-listener"
    backend_address_pool_name  = "default-backend-pool"
    backend_http_settings_name = "http-settings"
    priority                   = 100
  }

  tags = azurerm_resource_group.rg["aks"].tags
}

# Route Table for AKS Subnet (Egress via Azure Firewall)
resource "azurerm_route_table" "aks_rt" {
  name                = "rt-aks-spoke-prod"
  location            = azurerm_resource_group.rg["aks"].location
  resource_group_name = azurerm_resource_group.rg["aks"].name

  route {
    name                   = "dg-to-firewall"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = azurerm_firewall.fw.ip_configuration[0].private_ip_address
  }

  tags = azurerm_resource_group.rg["aks"].tags
}

resource "azurerm_subnet_route_table_association" "aks_rt_assoc" {
  subnet_id      = azurerm_subnet.snet["vnet-spoke-aks:snet-aks-nodes"].id
  route_table_id = azurerm_route_table.aks_rt.id
}

# -----------------------------------------------------------------------------
# 12. SPOKE RESOURCES: AKS CLUSTER (with System Nodepool + Dynamic Nodepools)
# -----------------------------------------------------------------------------
resource "azurerm_kubernetes_cluster" "aks" {
  name                = "aks-cluster-prod"
  location            = azurerm_resource_group.rg["aks"].location
  resource_group_name = azurerm_resource_group.rg["aks"].name
  dns_prefix          = "aks-prod-dns"
  kubernetes_version  = "1.34"

  default_node_pool {
    name                 = "systempool"
    node_count           = 2
    vm_size              = "Standard_D2s_v7"
    vnet_subnet_id       = azurerm_subnet.snet["vnet-spoke-aks:snet-aks-nodes"].id
    type                 = "VirtualMachineScaleSets"
    auto_scaling_enabled = true
    min_count            = 2
    max_count            = 4
    os_disk_size_gb      = 128
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.identity["aks-identity"].id]
  }

  network_profile {
    network_plugin = "azure"
    network_policy = "azure"
    service_cidr   = "172.16.0.0/16"
    dns_service_ip = "172.16.0.10"
    outbound_type  = "userDefinedRouting"
  }

  oms_agent {
    log_analytics_workspace_id = azurerm_log_analytics_workspace.law.id
  }

  ingress_application_gateway {
    gateway_id = azurerm_application_gateway.appgw.id
  }

  tags = azurerm_resource_group.rg["aks"].tags
}

# Additional User Nodepools using for_each
resource "azurerm_kubernetes_cluster_node_pool" "extra_pools" {
  for_each              = var.aks_additional_node_pools
  name                  = each.key
  kubernetes_cluster_id = azurerm_kubernetes_cluster.aks.id
  vm_size               = each.value.vm_size
  node_count            = each.value.node_count
  os_disk_size_gb       = each.value.os_disk_size_gb
  vnet_subnet_id        = azurerm_subnet.snet[each.value.vnet_subnet_key].id
  auto_scaling_enabled  = each.value.auto_scaling_enabled
  min_count             = each.value.min_count
  max_count             = each.value.max_count
  mode                  = each.value.mode
  node_labels           = each.value.node_labels

  tags = azurerm_resource_group.rg["aks"].tags
}

# -----------------------------------------------------------------------------
# 13. ROLE ASSIGNMENTS (for_each for RBAC)
# -----------------------------------------------------------------------------
locals {
  roles = {
    "aks_acr_pull" = {
      principal_id         = azurerm_kubernetes_cluster.aks.kubelet_identity[0].object_id
      role_definition_name = "AcrPull"
      scope                = azurerm_container_registry.acr.id
    }
    "aks_kv_secrets_user" = {
      principal_id         = azurerm_user_assigned_identity.identity["aks-identity"].principal_id
      role_definition_name = "Key Vault Secrets User"
      scope                = azurerm_key_vault.kv.id
    }
  }
}

resource "azurerm_role_assignment" "role" {
  for_each             = local.roles
  scope                = each.value.scope
  role_definition_name = each.value.role_definition_name
  principal_id         = each.value.principal_id
}

# -----------------------------------------------------------------------------
# 14. PRIVATE ENDPOINTS (for_each for Key Vault and ACR in Spoke VNet)
# -----------------------------------------------------------------------------
locals {
  private_endpoints = {
    "pe-keyvault" = {
      name                  = "pe-kv-spoke-prod"
      target_resource_id    = azurerm_key_vault.kv.id
      subresource_name      = "vault"
      private_dns_zone_name = "privatelink.vaultcore.azure.net"
    }
    "pe-acr" = {
      name                  = "pe-acr-spoke-prod"
      target_resource_id    = azurerm_container_registry.acr.id
      subresource_name      = "registry"
      private_dns_zone_name = "privatelink.azurecr.io"
    }
  }
}

# Private DNS Zones using for_each
resource "azurerm_private_dns_zone" "dns_zone" {
  for_each            = local.private_endpoints
  name                = each.value.private_dns_zone_name
  resource_group_name = azurerm_resource_group.rg["aks"].name
  tags                = azurerm_resource_group.rg["aks"].tags
}

# Link Private DNS Zone to Spoke VNet using for_each
resource "azurerm_private_dns_zone_virtual_network_link" "dns_link" {
  for_each              = local.private_endpoints
  name                  = "link-${each.key}"
  resource_group_name   = azurerm_resource_group.rg["aks"].name
  private_dns_zone_name = azurerm_private_dns_zone.dns_zone[each.key].name
  virtual_network_id    = azurerm_virtual_network.vnet["vnet-spoke-aks"].id
}

# Private Endpoints
resource "azurerm_private_endpoint" "pe" {
  for_each            = local.private_endpoints
  name                = each.value.name
  location            = azurerm_resource_group.rg["aks"].location
  resource_group_name = azurerm_resource_group.rg["aks"].name
  subnet_id           = azurerm_subnet.snet["vnet-spoke-aks:snet-aks-pe"].id

  private_service_connection {
    name                           = "${each.value.name}-conn"
    private_connection_resource_id = each.value.target_resource_id
    is_manual_connection           = false
    subresource_names              = [each.value.subresource_name]
  }

  private_dns_zone_group {
    name                 = "dns-group-${each.key}"
    private_dns_zone_ids = [azurerm_private_dns_zone.dns_zone[each.key].id]
  }

  tags = azurerm_resource_group.rg["aks"].tags
}
