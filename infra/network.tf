locals {
  vnets = {
    onprem = "10.24.0.0/20"
    hub    = "10.24.16.0/20"
    app    = "10.24.32.0/20"
    data   = "10.24.48.0/20"
  }
  subnets = {
    source_app   = { vnet = "onprem", name = "snet-onprem-app", cidr = "10.24.0.0/24", delegated = false }
    source_sql   = { vnet = "onprem", name = "snet-onprem-sql", cidr = "10.24.1.0/24", delegated = false }
    appliance    = { vnet = "onprem", name = "snet-onprem-vpn", cidr = "10.24.2.0/27", delegated = false }
    gateway      = { vnet = "hub", name = "GatewaySubnet", cidr = "10.24.16.0/27", delegated = false }
    firewall     = { vnet = "hub", name = "AzureFirewallSubnet", cidr = "10.24.16.64/26", delegated = false }
    dns_in       = { vnet = "hub", name = "snet-dns-in", cidr = "10.24.16.128/28", delegated = true }
    dns_out      = { vnet = "hub", name = "snet-dns-out", cidr = "10.24.16.144/28", delegated = true }
    azure_app    = { vnet = "app", name = "snet-azure-app", cidr = "10.24.32.0/24", delegated = false }
    sql_endpoint = { vnet = "data", name = "snet-sql-pe", cidr = "10.24.48.0/27", delegated = false }
  }
  ips = {
    source_app   = cidrhost(local.subnets.source_app.cidr, 10)
    source_sql   = cidrhost(local.subnets.source_sql.cidr, 10)
    appliance    = cidrhost(local.subnets.appliance.cidr, 10)
    azure_app    = cidrhost(local.subnets.azure_app.cidr, 10)
    dns_in       = cidrhost(local.subnets.dns_in.cidr, 4)
    sql_endpoint = cidrhost(local.subnets.sql_endpoint.cidr, 10)
  }
  onprem_workloads = [local.subnets.source_app.cidr, local.subnets.source_sql.cidr]
  azure_prefixes   = [local.vnets.hub, local.vnets.app, local.vnets.data]
}

# Independent address spaces provide routing and administrative boundaries.
resource "azurerm_virtual_network" "lab" {
  for_each            = local.vnets
  name                = "${local.prefix}-vnet-${each.key}"
  location            = local.location
  resource_group_name = azurerm_resource_group.lab.name
  address_space       = [each.value]
  tags                = local.tags
}

# Dedicated service subnets allow explicit routing and endpoint policies.
resource "azurerm_subnet" "lab" {
  for_each                          = local.subnets
  name                              = each.value.name
  resource_group_name               = azurerm_resource_group.lab.name
  virtual_network_name              = azurerm_virtual_network.lab[each.value.vnet].name
  address_prefixes                  = [each.value.cidr]
  default_outbound_access_enabled   = false
  private_endpoint_network_policies = each.key == "sql_endpoint" ? "Enabled" : "Disabled"

  dynamic "delegation" {
    for_each = each.value.delegated ? [true] : []
    content {
      name = "dns-resolver"
      service_delegation {
        name    = "Microsoft.Network/dnsResolvers"
        actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
      }
    }
  }
}

# Each direction is necessary for transit and forwarding through the hub.
resource "azurerm_virtual_network_peering" "hub_to_spoke" {
  for_each                     = toset(["app", "data"])
  name                         = "hub-to-${each.key}"
  resource_group_name          = azurerm_resource_group.lab.name
  virtual_network_name         = azurerm_virtual_network.lab["hub"].name
  remote_virtual_network_id    = azurerm_virtual_network.lab[each.key].id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
  allow_gateway_transit        = true
  depends_on                   = [azurerm_virtual_network_gateway.hub]
}

resource "azurerm_virtual_network_peering" "spoke_to_hub" {
  for_each                     = toset(["app", "data"])
  name                         = "${each.key}-to-hub"
  resource_group_name          = azurerm_resource_group.lab.name
  virtual_network_name         = azurerm_virtual_network.lab[each.key].name
  remote_virtual_network_id    = azurerm_virtual_network.lab["hub"].id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
  use_remote_gateways          = true
  depends_on                   = [azurerm_virtual_network_peering.hub_to_spoke]
}

locals {
  routed_subnets = {
    source_app = "onprem"
    source_sql = "onprem"
    azure_app  = "app"
    gateway    = "gateway"
  }
  route_prefixes = {
    onprem  = merge({ bootstrap = "0.0.0.0/0" }, { for i, cidr in local.azure_prefixes : "azure-${i}" => cidr })
    app     = { egress = "0.0.0.0/0", source-app = local.subnets.source_app.cidr, source-sql = local.subnets.source_sql.cidr, sql = "${local.ips.sql_endpoint}/32" }
    gateway = { app = local.subnets.azure_app.cidr, sql = "${local.ips.sql_endpoint}/32" }
  }
  routes = merge([
    for table, routes in local.route_prefixes : {
      for name, destination in routes : "${table}-${name}" => { table = table, destination = destination }
    }
  ]...)
}

# Precise gateway routes leave platform routes and direct hybrid DNS intact.
resource "azurerm_route_table" "lab" {
  for_each                      = local.route_prefixes
  name                          = "${local.prefix}-rt-${each.key}"
  location                      = local.location
  resource_group_name           = azurerm_resource_group.lab.name
  bgp_route_propagation_enabled = each.key == "gateway"
  tags                          = local.tags
}

# /32 SQL routes override the platform endpoint path and force inspection.
resource "azurerm_route" "lab" {
  for_each               = local.routes
  name                   = each.key
  resource_group_name    = azurerm_resource_group.lab.name
  route_table_name       = azurerm_route_table.lab[each.value.table].name
  address_prefix         = each.value.destination
  next_hop_type          = "VirtualAppliance"
  next_hop_in_ip_address = each.value.table == "onprem" ? local.ips.appliance : azurerm_firewall.hub.ip_configuration[0].private_ip_address
}

# Apply route policy only to the subnets that originate or receive these flows.
resource "azurerm_subnet_route_table_association" "lab" {
  for_each       = local.routed_subnets
  subnet_id      = azurerm_subnet.lab[each.key].id
  route_table_id = azurerm_route_table.lab[each.value].id
  depends_on     = [azurerm_route.lab]
}
