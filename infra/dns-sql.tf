# The resolver bridges Azure Private DNS and the simulated site.
resource "azurerm_private_dns_resolver" "hub" {
  name                = "${local.prefix}-dnsr-hub"
  resource_group_name = azurerm_resource_group.lab.name
  location            = local.location
  virtual_network_id  = azurerm_virtual_network.lab["hub"].id
  tags                = local.tags
}

resource "azurerm_private_dns_resolver_inbound_endpoint" "sql" {
  name                    = "hybrid-inbound"
  private_dns_resolver_id = azurerm_private_dns_resolver.hub.id
  location                = local.location
  tags                    = local.tags
  depends_on              = [azurerm_subnet_network_security_group_association.lab["dns_in"]]
  ip_configurations {
    private_ip_allocation_method = "Static"
    private_ip_address           = local.ips.dns_in
    subnet_id                    = azurerm_subnet.lab["dns_in"].id
  }
}

resource "azurerm_private_dns_resolver_outbound_endpoint" "site" {
  name                    = "hybrid-outbound"
  private_dns_resolver_id = azurerm_private_dns_resolver.hub.id
  location                = local.location
  subnet_id               = azurerm_subnet.lab["dns_out"].id
  tags                    = local.tags
  depends_on              = [azurerm_subnet_network_security_group_association.lab["dns_out"]]
}

# Link only the querying app spoke. The site answers the domain locally,
# which keeps the inbound SQL forwarding and outbound site rules acyclic.
resource "azurerm_private_dns_resolver_dns_forwarding_ruleset" "site" {
  name                                       = "${local.prefix}-site-dns"
  resource_group_name                        = azurerm_resource_group.lab.name
  location                                   = local.location
  private_dns_resolver_outbound_endpoint_ids = [azurerm_private_dns_resolver_outbound_endpoint.site.id]
  tags                                       = local.tags
}

resource "azurerm_private_dns_resolver_forwarding_rule" "site" {
  name                      = "p24-site"
  dns_forwarding_ruleset_id = azurerm_private_dns_resolver_dns_forwarding_ruleset.site.id
  domain_name               = "p24.test."
  enabled                   = true
  target_dns_servers {
    ip_address = local.ips.source_app
    port       = 53
  }
}

resource "azurerm_private_dns_resolver_virtual_network_link" "app" {
  name                      = "app-spoke"
  dns_forwarding_ruleset_id = azurerm_private_dns_resolver_dns_forwarding_ruleset.site.id
  virtual_network_id        = azurerm_virtual_network.lab["app"].id
}

# SQL names resolve through the hub (resolver and firewall) and in the app spoke.
resource "azurerm_private_dns_zone" "sql" {
  name                = "privatelink.database.windows.net"
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "sql" {
  for_each              = toset(["hub", "app"])
  name                  = "sql-${each.key}"
  resource_group_name   = azurerm_resource_group.lab.name
  private_dns_zone_name = azurerm_private_dns_zone.sql.name
  virtual_network_id    = azurerm_virtual_network.lab[each.key].id
  registration_enabled  = false
  tags                  = local.tags
}

# Entra-only auth avoids a SQL administrator password. Proxy enables narrowly
# scoped TCP 1433 inspection through the firewall application rule.
resource "azurerm_mssql_server" "target" {
  name                                 = var.sql_server_name
  resource_group_name                  = azurerm_resource_group.lab.name
  location                             = local.location
  version                              = "12.0"
  minimum_tls_version                  = "1.2"
  public_network_access_enabled        = false
  outbound_network_restriction_enabled = true
  connection_policy                    = "Proxy"
  tags                                 = local.tags

  identity {
    type = "SystemAssigned"
  }

  azuread_administrator {
    login_username              = var.sql_entra_admin.login
    object_id                   = var.sql_entra_admin.object_id
    tenant_id                   = var.sql_entra_admin.tenant_id
    azuread_authentication_only = true
  }
}

# Empty target for the offline import. Business Critical supplies built-in HA.
resource "azurerm_mssql_database" "target" {
  name                 = "p24-records"
  server_id            = azurerm_mssql_server.target.id
  sku_name             = "BC_Gen5_2"
  license_type         = "LicenseIncluded"
  max_size_gb          = 128
  zone_redundant       = false
  ledger_enabled       = false # Enable only after the migration compatibility gate.
  storage_account_type = "Local"
  read_scale           = false
  tags                 = local.tags

  short_term_retention_policy {
    retention_days = 7
  }
}

# The zone group owns the SQL DNS record and tracks endpoint replacement.
resource "azurerm_private_endpoint" "sql" {
  name                = "${local.prefix}-pep-sql"
  location            = local.location
  resource_group_name = azurerm_resource_group.lab.name
  subnet_id           = azurerm_subnet.lab["sql_endpoint"].id
  tags                = local.tags

  private_service_connection {
    name                           = "sql"
    private_connection_resource_id = azurerm_mssql_server.target.id
    is_manual_connection           = false
    subresource_names              = ["sqlServer"]
  }
  ip_configuration {
    name               = "sql"
    private_ip_address = local.ips.sql_endpoint
    subresource_name   = "sqlServer"
    member_name        = "sqlServer"
  }
  private_dns_zone_group {
    name                 = "sql"
    private_dns_zone_ids = [azurerm_private_dns_zone.sql.id]
  }

  depends_on = [azurerm_subnet_network_security_group_association.lab]
}
