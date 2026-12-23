output "resource_group_name" {
  description = "Lab resource group for scoped validation and later operations."
  value       = azurerm_resource_group.lab.name
}

output "vpn_public_ips" {
  description = "Public tunnel endpoints used by the approved peers."
  value       = { for role in ["gateway", "appliance"] : role => azurerm_public_ip.edge[role].ip_address }
}

output "sql_private_connection" {
  description = "SQL hostname, database and expected private endpoint address."
  value = {
    fqdn       = azurerm_mssql_server.target.fully_qualified_domain_name
    database   = azurerm_mssql_database.target.name
    private_ip = local.ips.sql_endpoint
  }
}

output "app_identity_principal_id" {
  description = "Destination VM identity for narrowly scoped SQL grants."
  value       = azurerm_linux_virtual_machine.lab["azure_app"].identity[0].principal_id
}
