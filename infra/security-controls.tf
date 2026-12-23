variable "vm_operator_groups" {
  description = "Approved Entra group object IDs by VM and operation. Each group receives only the specified VM-level role."
  type = map(object({
    extension_management = optional(set(string), [])
    run_command          = optional(set(string), [])
  }))
  default = {}
  validation {
    condition = alltrue([
      for vm, group in var.vm_operator_groups : contains(["source_app", "source_sql", "appliance", "azure_app"], vm) &&
      alltrue([for id in setunion(group.extension_management, group.run_command) : can(regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$", id))])
    ])
    error_message = "Use known P24 VM keys and approved Entra group UUIDs."
  }
}

variable "vpn_recovery_group_ids" {
  description = "Approved emergency Entra group object IDs for appliance Serial Console recovery. Use just-in-time group membership."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for id in var.vpn_recovery_group_ids : can(regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$", id))])
    error_message = "Use approved Entra group UUIDs."
  }
}

variable "security_action_group_id" {
  description = "Existing approved Action Group for security alert notifications, if supplied."
  type        = string
  default     = null
}

variable "security_alert_email" {
  description = "Approved recipient for the lab security alerts. Null omits the lab action group."
  type        = string
  default     = null
  validation {
    condition     = var.security_alert_email == null ? true : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.security_alert_email))
    error_message = "Provide a valid email address for the lab action group."
  }
}

variable "enable_vpn_failure_alert" {
  description = "Create the VPN log alert after the workspace can query the VPN diagnostics table and monitoring costs are approved."
  type        = bool
  default     = false
}

locals {
  vm_ids = merge(
    { for name, vm in azurerm_linux_virtual_machine.lab : name => vm.id },
    { source_sql = azurerm_windows_virtual_machine.source_sql.id }
  )
  operator_roles = {
    extension_management = {
      name = "P24 VM Extension Operator"
      actions = [
        "Microsoft.Compute/virtualMachines/read",
        "Microsoft.Compute/virtualMachines/instanceView/read",
        "Microsoft.Compute/virtualMachines/extensions/read",
        "Microsoft.Compute/virtualMachines/extensions/write",
        "Microsoft.Compute/virtualMachines/extensions/delete"
      ]
    }
    run_command = {
      name = "P24 VM Run Command Operator"
      actions = [
        "Microsoft.Compute/virtualMachines/read",
        "Microsoft.Compute/virtualMachines/instanceView/read",
        "Microsoft.Compute/virtualMachines/runCommand/action",
        "Microsoft.Compute/virtualMachines/runCommands/read",
        "Microsoft.Compute/virtualMachines/runCommands/write",
        "Microsoft.Compute/virtualMachines/runCommands/delete"
      ]
    }
    serial_recovery = {
      name = "P24 VPN Emergency Console"
      actions = [
        "Microsoft.Compute/virtualMachines/start/action",
        "Microsoft.Compute/virtualMachines/read",
        "Microsoft.Compute/virtualMachines/write",
        "Microsoft.Resources/subscriptions/resourceGroups/read",
        "Microsoft.SerialConsole/serialPorts/connect/action"
      ]
    }
  }
  routine_assignments = flatten([
    for vm, roles in var.vm_operator_groups : [
      for role, groups in roles : [
        for group in groups : { vm = vm, role = role, group = group }
      ]
    ]
  ])
  operator_assignments = concat(local.routine_assignments, [
    for group in var.vpn_recovery_group_ids : { vm = "appliance", role = "serial_recovery", group = group }
  ])
  audited_operations = {
    extension-write    = "Microsoft.Compute/virtualMachines/extensions/write"
    extension-delete   = "Microsoft.Compute/virtualMachines/extensions/delete"
    action-run-command = "Microsoft.Compute/virtualMachines/runCommand/action"
    managed-run-write  = "Microsoft.Compute/virtualMachines/runCommands/write"
    managed-run-delete = "Microsoft.Compute/virtualMachines/runCommands/delete"
  }
  security_actions = merge(
    var.security_action_group_id == null ? {} : { existing = var.security_action_group_id },
    { for group in azurerm_monitor_action_group.security : "lab" => group.id }
  )
}

# Send existing approved alerts to the lab operator without granting resource access.
resource "azurerm_monitor_action_group" "security" {
  count               = var.security_alert_email == null ? 0 : 1
  name                = "${local.prefix}-security-email"
  short_name          = "p24security"
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags

  email_receiver {
    name                    = "lab-owner"
    email_address           = var.security_alert_email
    use_common_alert_schema = true
  }
}

# Separate privileged execution surfaces. The emergency role requires VM write
# for the Azure console and is assigned only on the appliance to an emergency group.
resource "azurerm_role_definition" "vm_operator" {
  for_each          = local.operator_roles
  name              = each.value.name
  scope             = azurerm_resource_group.lab.id
  assignable_scopes = [azurerm_resource_group.lab.id]
  permissions {
    actions = each.value.actions
  }
}

resource "azurerm_role_assignment" "vm_operator" {
  for_each = {
    for binding in local.operator_assignments : "${binding.vm}/${binding.role}/${binding.group}" => binding
  }
  scope              = local.vm_ids[each.value.vm]
  role_definition_id = azurerm_role_definition.vm_operator[each.value.role].role_definition_resource_id
  principal_id       = each.value.group
  principal_type     = "Group"
}

# Observe extension installs and changes (both write events), deletes, and
# guest command use. Scope to the dedicated lab group for child resources.
resource "azurerm_monitor_activity_log_alert" "vm_security" {
  for_each            = local.audited_operations
  name                = "${local.prefix}-${each.key}"
  resource_group_name = azurerm_resource_group.lab.name
  location            = "global"
  scopes              = [azurerm_resource_group.lab.id]
  description         = "Review P24 VM operation and caller in the Azure Activity Log."
  tags                = local.tags
  criteria {
    category       = "Administrative"
    operation_name = each.value
    status         = "Succeeded"
  }
  dynamic "action" {
    for_each = local.security_actions
    content {
      action_group_id = action.value
    }
  }
}

# Keep the workspace private. Activate the scheduled query only when an
# authorized operator can verify the diagnostics schema and monitor access.
resource "azurerm_monitor_scheduled_query_rules_alert_v2" "vpn_failure" {
  count                   = var.enable_vpn_failure_alert ? 1 : 0
  name                    = "${local.prefix}-vpn-tunnel-or-ike-failure"
  resource_group_name     = azurerm_resource_group.lab.name
  location                = local.location
  scopes                  = [azurerm_log_analytics_workspace.lab.id]
  evaluation_frequency    = "PT5M"
  window_duration         = "PT10M"
  severity                = 2
  auto_mitigation_enabled = true
  tags                    = local.tags
  identity {
    type = "SystemAssigned"
  }
  criteria {
    query                   = <<-KQL
      AzureDiagnostics
      | where _ResourceId =~ "${azurerm_virtual_network_gateway.hub.id}"
      | where (Category == "TunnelDiagnosticLog" and OperationName =~ "TunnelDisconnected")
          or (Category == "IKEDiagnosticLog" and Message has_any ("AUTHENTICATION_FAILED", "NO_PROPOSAL_CHOSEN", "TS_UNACCEPTABLE", "timeout"))
    KQL
    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0
    failing_periods {
      minimum_failing_periods_to_trigger_alert = 1
      number_of_evaluation_periods             = 1
    }
  }
  dynamic "action" {
    for_each = length(local.security_actions) == 0 ? [] : [values(local.security_actions)]
    content {
      action_groups = action.value
    }
  }
  depends_on = [azurerm_monitor_diagnostic_setting.lab["vpn"]]
}

# Allow the alert identity to read only the P24 logs it queries.
resource "azurerm_role_assignment" "vpn_alert_reader" {
  count                = var.enable_vpn_failure_alert ? 1 : 0
  scope                = azurerm_log_analytics_workspace.lab.id
  role_definition_name = "Log Analytics Reader"
  principal_id         = azurerm_monitor_scheduled_query_rules_alert_v2.vpn_failure[0].identity[0].principal_id
  principal_type       = "ServicePrincipal"
}
