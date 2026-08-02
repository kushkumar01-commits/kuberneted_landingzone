output "management_group_ids" {
  description = "IDs of the management groups created via for_each"
  value       = { for k, v in azurerm_management_group.mg : k => v.id }
}

output "resource_group_ids" {
  description = "IDs of the resource groups created via for_each"
  value       = { for k, v in azurerm_resource_group.rg : k => v.id }
}

output "virtual_network_ids" {
  description = "IDs of the Virtual Networks created via for_each"
  value       = { for k, v in azurerm_virtual_network.vnet : k => v.id }
}

output "subnet_ids" {
  description = "IDs of the Subnets created via for_each"
  value       = { for k, v in azurerm_subnet.snet : k => v.id }
}

output "log_analytics_workspace_id" {
  description = "Log Analytics Workspace ID"
  value       = azurerm_log_analytics_workspace.law.id
}

output "azure_firewall_private_ip" {
  description = "Private IP of Azure Firewall"
  value       = azurerm_firewall.fw.ip_configuration[0].private_ip_address
}

output "bastion_public_ip" {
  description = "Public IP of Azure Bastion"
  value       = azurerm_public_ip.hub_pip["bastion-pip"].ip_address
}

output "vpn_gateway_id" {
  description = "ID of VPN Gateway"
  value       = try(azurerm_virtual_network_gateway.vpngw[0].id, null)
}

output "aks_cluster_name" {
  description = "AKS Cluster Name"
  value       = azurerm_kubernetes_cluster.aks.name
}

output "aks_cluster_oidc_issuer_url" {
  description = "AKS Cluster OIDC Issuer URL"
  value       = azurerm_kubernetes_cluster.aks.oidc_issuer_url
}

output "container_registry_login_server" {
  description = "Azure Container Registry Login Server URL"
  value       = azurerm_container_registry.acr.login_server
}

output "key_vault_uri" {
  description = "Key Vault URI"
  value       = azurerm_key_vault.kv.vault_uri
}

output "application_gateway_public_ip" {
  description = "Public IP of Application Gateway"
  value       = azurerm_public_ip.appgw_pip.ip_address
}

output "private_endpoints" {
  description = "Private Endpoints created via for_each"
  value       = { for k, v in azurerm_private_endpoint.pe : k => v.id }
}
