variable "disk_key_operator_object_id" {
  description = "Approved Entra object ID for the Terraform identity managing the keys in the existing vault."
  type        = string
  default     = null
}

variable "disk_key_initial_expiry_utc" {
  description = "Approved initial expiry in RFC3339 format for the audit key and optional disk key."
  type        = string
  default     = null
}

locals {
  secure_storage_suffix = substr(sha256("${var.subscription_id}/${var.sql_server_name}"), 0, 14)
  encryption_enabled    = var.sql_vm_disk_sizes != null
  security_endpoints    = toset(["audit", "keys"])
}

# Azure SQL is the sole audit writer. The service uses the trusted-service
# firewall exception; readers use the Blob private endpoint and Entra RBAC.
resource "azurerm_storage_account" "audit" {
  name                            = "p24audit${local.secure_storage_suffix}"
  resource_group_name             = azurerm_resource_group.lab.name
  location                        = local.location
  account_tier                    = "Standard"
  account_replication_type        = "ZRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = false
  public_network_access_enabled   = false
  tags                            = local.tags
  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.audit_encryption.id]
  }
  customer_managed_key {
    key_vault_key_id          = azurerm_key_vault_key.audit.versionless_id
    user_assigned_identity_id = azurerm_user_assigned_identity.audit_encryption.id
  }
  depends_on = [azurerm_role_assignment.audit_key]
  network_rules {
    default_action = "Deny"
    bypass         = ["AzureServices"]
  }
  blob_properties {
    delete_retention_policy {
      days = 7
    }
    container_delete_retention_policy {
      days = 7
    }
  }
}

resource "azurerm_role_assignment" "audit_writer" {
  scope                = azurerm_storage_account.audit.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_mssql_server.target.identity[0].principal_id
  principal_type       = "ServicePrincipal"
}

# Expire archived audit blobs independently of the SQL logical server.
resource "azurerm_storage_management_policy" "audit" {
  storage_account_id = azurerm_storage_account.audit.id
  rule {
    name    = "expire-sql-audit"
    enabled = true
    filters {
      prefix_match = ["sqldbauditlogs/"]
      blob_types   = ["appendBlob"]
    }
    actions {
      base_blob {
        delete_after_days_since_modification_greater_than = 365
      }
    }
  }
}

# Reuse the dedicated vault for audit storage and the optional SQL disks.
resource "azurerm_key_vault" "disk" {
  name                          = "p24keys-${local.secure_storage_suffix}"
  location                      = local.location
  resource_group_name           = azurerm_resource_group.lab.name
  tenant_id                     = var.sql_entra_admin.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true
  soft_delete_retention_days    = 90
  purge_protection_enabled      = true
  public_network_access_enabled = false
  tags                          = local.tags
  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
  }
  lifecycle {
    precondition {
      condition     = can(regex("^[0-9a-fA-F-]{36}$", var.disk_key_operator_object_id)) && can(formatdate("YYYY", var.disk_key_initial_expiry_utc))
      error_message = "The audit CMK requires a Key Vault key operator object ID, an initial expiry and private vault access."
    }
  }
}

resource "azurerm_role_assignment" "key_operator" {
  scope                = azurerm_key_vault.disk.id
  role_definition_name = "Key Vault Crypto Officer"
  principal_id         = var.disk_key_operator_object_id
}

resource "azurerm_key_vault_key" "disk" {
  count           = local.encryption_enabled ? 1 : 0
  name            = "p24-sql-disk"
  key_vault_id    = azurerm_key_vault.disk.id
  key_type        = "RSA"
  key_size        = 2048
  key_opts        = ["wrapKey", "unwrapKey"]
  expiration_date = var.disk_key_initial_expiry_utc
  rotation_policy {
    automatic {
      time_after_creation = "P90D"
    }
    expire_after         = "P1Y"
    notify_before_expiry = "P30D"
  }
  depends_on = [azurerm_role_assignment.key_operator, azurerm_private_endpoint.key_vault, azurerm_private_dns_zone_virtual_network_link.security]
}

# Separate storage key and principal from the disk encryption set and SQL writer.
resource "azurerm_key_vault_key" "audit" {
  name            = "p24-sql-audit-storage"
  key_vault_id    = azurerm_key_vault.disk.id
  key_type        = "RSA"
  key_size        = 2048
  key_opts        = ["wrapKey", "unwrapKey"]
  expiration_date = var.disk_key_initial_expiry_utc
  rotation_policy {
    automatic {
      time_after_creation = "P90D"
    }
    expire_after         = "P1Y"
    notify_before_expiry = "P30D"
  }
  depends_on = [azurerm_role_assignment.key_operator, azurerm_private_endpoint.key_vault, azurerm_private_dns_zone_virtual_network_link.security["keys"]]
}

resource "azurerm_user_assigned_identity" "audit_encryption" {
  name                = "p24-id-audit-cmk"
  location            = local.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags
}

resource "azurerm_role_assignment" "audit_key" {
  scope                = azurerm_key_vault_key.audit.resource_versionless_id
  role_definition_name = "Key Vault Crypto Service Encryption User"
  principal_id         = azurerm_user_assigned_identity.audit_encryption.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_disk_encryption_set" "sql" {
  count                     = local.encryption_enabled ? 1 : 0
  name                      = "p24-des-sql"
  location                  = local.location
  resource_group_name       = azurerm_resource_group.lab.name
  key_vault_key_id          = azurerm_key_vault_key.disk[0].versionless_id
  auto_key_rotation_enabled = true
  tags                      = local.tags
  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_role_assignment" "disk_key" {
  count                = local.encryption_enabled ? 1 : 0
  scope                = azurerm_key_vault_key.disk[0].resource_versionless_id
  role_definition_name = "Key Vault Crypto Service Encryption User"
  principal_id         = azurerm_disk_encryption_set.sql[0].identity[0].principal_id
  principal_type       = "ServicePrincipal"
}

# Isolate private security-service readers from the SQL endpoint's application ACL.
resource "azurerm_subnet" "security_endpoints" {
  name                              = "snet-security-pe"
  resource_group_name               = azurerm_resource_group.lab.name
  virtual_network_name              = azurerm_virtual_network.lab["data"].name
  address_prefixes                  = [local.security_endpoint_cidr]
  default_outbound_access_enabled   = false
  private_endpoint_network_policies = "NetworkSecurityGroupEnabled"
}

# Limit private service access to approved administrative network ranges.
resource "azurerm_network_security_group" "security_endpoints" {
  name                = "p24-nsg-security-pe"
  location            = local.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags
  dynamic "security_rule" {
    for_each = var.point_to_site == null ? {} : {
      "vpn-vault-https" = { priority = 100, access = "Allow", protocol = "Tcp", port = "443", destination = "${local.vault_private_ip}/32" }
      "vpn-deny-other"  = { priority = 110, access = "Deny", protocol = "*", port = "*", destination = local.security_endpoint_cidr }
    }
    content {
      name                       = security_rule.key
      priority                   = security_rule.value.priority
      direction                  = "Inbound"
      access                     = security_rule.value.access
      protocol                   = security_rule.value.protocol
      source_port_range          = "*"
      destination_port_range     = security_rule.value.port
      source_address_prefix      = var.point_to_site.client_cidr
      destination_address_prefix = security_rule.value.destination
    }
  }
  security_rule {
    name                       = "private-https"
    priority                   = 120
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefixes    = concat([local.vnets.hub], sort(tolist(var.security_endpoint_admin_cidrs)))
    destination_address_prefix = local.security_endpoint_cidr
  }
  security_rule {
    name                       = "deny-unlisted"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

variable "security_endpoint_admin_cidrs" {
  description = "Approved private runner source CIDRs, in addition to the hub range."
  type        = set(string)
  default     = []
  validation {
    condition = alltrue([for cidr in var.security_endpoint_admin_cidrs :
      can(cidrnetmask(cidr)) && try(
        startswith(cidr, "10.") && tonumber(split("/", cidr)[1]) >= 8 ||
        startswith(cidr, "192.168.") && tonumber(split("/", cidr)[1]) >= 16 ||
        can(regex("^172\\.(1[6-9]|2[0-9]|3[01])\\.", cidr)) && tonumber(split("/", cidr)[1]) >= 12,
      false)
    ])
    error_message = "Use scoped RFC1918 IPv4 ranges."
  }
}

resource "azurerm_subnet_network_security_group_association" "security_endpoints" {
  subnet_id                 = azurerm_subnet.security_endpoints.id
  network_security_group_id = azurerm_network_security_group.security_endpoints.id
}

resource "azurerm_private_dns_zone" "security" {
  for_each            = local.security_endpoints
  name                = each.key == "keys" ? "privatelink.vaultcore.azure.net" : "privatelink.blob.core.windows.net"
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "security" {
  for_each              = azurerm_private_dns_zone.security
  name                  = "hub-security"
  resource_group_name   = azurerm_resource_group.lab.name
  private_dns_zone_name = each.value.name
  virtual_network_id    = azurerm_virtual_network.lab["hub"].id
  registration_enabled  = false
  tags                  = local.tags
}

resource "azurerm_private_endpoint" "security" {
  name                = "p24-pe-audit"
  resource_group_name = azurerm_resource_group.lab.name
  location            = local.location
  subnet_id           = azurerm_subnet.security_endpoints.id
  tags                = local.tags
  depends_on          = [azurerm_subnet_network_security_group_association.security_endpoints]
  private_service_connection {
    name                           = "audit"
    private_connection_resource_id = azurerm_storage_account.audit.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }
  private_dns_zone_group {
    name                 = "security"
    private_dns_zone_ids = [azurerm_private_dns_zone.security["audit"].id]
  }
}

resource "azurerm_private_endpoint" "key_vault" {
  name                = "p24-pe-keys"
  resource_group_name = azurerm_resource_group.lab.name
  location            = local.location
  subnet_id           = azurerm_subnet.security_endpoints.id
  tags                = local.tags
  depends_on          = [azurerm_subnet_network_security_group_association.security_endpoints]
  private_service_connection {
    name                           = "keys"
    private_connection_resource_id = azurerm_key_vault.disk.id
    subresource_names              = ["vault"]
    is_manual_connection           = false
  }
  # Give P2S a single HTTPS destination without opening the neighboring audit endpoint.
  dynamic "ip_configuration" {
    for_each = var.point_to_site == null ? [] : [local.vault_private_ip]
    content {
      name               = "vault"
      private_ip_address = ip_configuration.value
      subresource_name   = "vault"
      member_name        = "default"
    }
  }
  private_dns_zone_group {
    name                 = "security"
    private_dns_zone_ids = [azurerm_private_dns_zone.security["keys"].id]
  }
}

moved {
  from = azurerm_key_vault.disk[0]
  to   = azurerm_key_vault.disk
}

moved {
  from = azurerm_role_assignment.key_operator[0]
  to   = azurerm_role_assignment.key_operator
}

moved {
  from = azurerm_private_endpoint.key_vault[0]
  to   = azurerm_private_endpoint.key_vault
}

# Server-scoped Defender and Express VA use ARM children absent from AzureRM.
resource "azapi_resource" "sql_defender" {
  type      = "Microsoft.Sql/servers/advancedThreatProtectionSettings@2023-08-01"
  name      = "Default"
  parent_id = azurerm_mssql_server.target.id
  body      = { properties = { state = "Enabled" } }
}

resource "azapi_resource" "sql_express_va" {
  type       = "Microsoft.Sql/servers/sqlVulnerabilityAssessments@2023-08-01"
  name       = "default"
  parent_id  = azurerm_mssql_server.target.id
  body       = { properties = { state = "Enabled" } }
  depends_on = [azapi_resource.sql_defender]
}
