# Centralize service diagnostics with workspace RBAC and bounded ingestion.
resource "azurerm_log_analytics_workspace" "lab" {
  name                            = "${local.prefix}-law-${substr(var.sql_server_name, 0, 46)}-${substr(sha256(var.sql_server_name), 0, 8)}"
  location                        = local.location
  resource_group_name             = azurerm_resource_group.lab.name
  sku                             = "PerGB2018"
  retention_in_days               = 30
  daily_quota_gb                  = 0.1
  local_authentication_enabled    = false
  internet_ingestion_enabled      = false
  internet_query_enabled          = false
  allow_resource_only_permissions = false
  tags                            = local.tags
}

locals {
  diagnostic_targets = {
    firewall = { id = azurerm_firewall.hub.id, destination = "Dedicated" }
    vpn      = { id = azurerm_virtual_network_gateway.hub.id, destination = null }
    database = { id = azurerm_mssql_database.target.id, destination = null }
  }
}

# Select individual service categories to limit volume and verify coverage.
resource "azurerm_monitor_diagnostic_setting" "lab" {
  for_each                       = local.diagnostic_targets
  name                           = "${local.prefix}-diag-${each.key}"
  target_resource_id             = each.value.id
  log_analytics_workspace_id     = azurerm_log_analytics_workspace.lab.id
  log_analytics_destination_type = each.value.destination
  dynamic "enabled_log" {
    for_each = each.key == "vpn" ? setunion(var.diagnostic_logs.vpn, ["TunnelDiagnosticLog", "IKEDiagnosticLog"]) : each.key == "firewall" ? setunion(var.diagnostic_logs.firewall, ["AZFWIdpsSignature"]) : var.diagnostic_logs[each.key]
    content {
      category = enabled_log.value
    }
  }
}

# SQL outbound filtering allows only the configured audit account's Blob hostname.
resource "azurerm_mssql_outbound_firewall_rule" "audit" {
  name      = azurerm_storage_account.audit.primary_blob_host
  server_id = azurerm_mssql_server.target.id
}

# Server audit events go to Blob and through master to the existing workspace.
resource "azurerm_mssql_server_extended_auditing_policy" "target" {
  server_id              = azurerm_mssql_server.target.id
  log_monitoring_enabled = true
  storage_endpoint       = azurerm_storage_account.audit.primary_blob_endpoint
  retention_in_days      = 365
  depends_on             = [azurerm_role_assignment.audit_writer, azurerm_mssql_outbound_firewall_rule.audit]
}

resource "azurerm_monitor_diagnostic_setting" "sql_audit" {
  name                       = "${local.prefix}-diag-sql-audit"
  target_resource_id         = "${azurerm_mssql_server.target.id}/databases/master"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.lab.id
  enabled_log {
    category = "SQLSecurityAuditEvents"
  }
  depends_on = [azurerm_mssql_server_extended_auditing_policy.target]
}
