# Public addresses terminate the hybrid tunnel or provide controlled egress.
resource "azurerm_public_ip" "edge" {
  for_each            = toset(["gateway", "firewall", "appliance"])
  name                = "${local.prefix}-pip-${each.key}"
  location            = local.location
  resource_group_name = azurerm_resource_group.lab.name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = each.key == "appliance" ? null : ["1", "2", "3"]
  tags                = local.tags
}

# Active-standby allows the approved gateway to use one public IPv4.
resource "azurerm_virtual_network_gateway" "hub" {
  name                = "${local.prefix}-vpng-hub"
  location            = local.location
  resource_group_name = azurerm_resource_group.lab.name
  type                = "Vpn"
  vpn_type            = "RouteBased"
  sku                 = "VpnGw1AZ"
  generation          = "Generation1"
  active_active       = false
  bgp_enabled         = false
  tags                = local.tags

  ip_configuration {
    name                          = "hub"
    public_ip_address_id          = azurerm_public_ip.edge["gateway"].id
    private_ip_address_allocation = "Dynamic"
    subnet_id                     = azurerm_subnet.lab["gateway"].id
  }

  # Reuse the route-based gateway and keep the site-to-site connection separate.
  dynamic "vpn_client_configuration" {
    for_each = var.point_to_site == null ? [] : [var.point_to_site]
    content {
      address_space        = [vpn_client_configuration.value.client_cidr]
      vpn_client_protocols = ["OpenVPN"]
      vpn_auth_types       = ["AAD"]
      aad_tenant           = "https://login.microsoftonline.com/${var.sql_entra_admin.tenant_id}"
      aad_audience         = vpn_client_configuration.value.audience_id
      aad_issuer           = "https://sts.windows.net/${var.sql_entra_admin.tenant_id}/"
    }
  }

  lifecycle {
    precondition {
      condition     = !local.point_to_site_overlaps
      error_message = "The P2S client pool overlaps a Project 24 VNet."
    }
  }
}

# Azure learns only the two simulated corporate workload prefixes.
resource "azurerm_local_network_gateway" "onprem" {
  name                = "${local.prefix}-lng-onprem"
  location            = local.location
  resource_group_name = azurerm_resource_group.lab.name
  gateway_address     = azurerm_public_ip.edge["appliance"].ip_address
  address_space       = local.onprem_workloads
  tags                = local.tags
}

# Keep the IKE/IPsec policy in step with the strongSwan configuration.
resource "azurerm_virtual_network_gateway_connection" "onprem" {
  name                               = "${local.prefix}-s2s-onprem"
  location                           = local.location
  resource_group_name                = azurerm_resource_group.lab.name
  type                               = "IPsec"
  connection_protocol                = "IKEv2"
  virtual_network_gateway_id         = azurerm_virtual_network_gateway.hub.id
  local_network_gateway_id           = azurerm_local_network_gateway.onprem.id
  shared_key                         = var.vpn_shared_key
  use_policy_based_traffic_selectors = false
  dpd_timeout_seconds                = 45
  tags                               = local.tags

  ipsec_policy {
    dh_group         = "DHGroup14"
    ike_encryption   = "AES256"
    ike_integrity    = "SHA256"
    ipsec_encryption = "AES256"
    ipsec_integrity  = "SHA256"
    pfs_group        = "PFS2048"
    sa_lifetime      = 3600
    sa_datasize      = 102400000
  }
}

# Premium policy centralizes the minimum inspected application paths.
resource "azurerm_firewall_policy" "hub" {
  name                     = "${local.prefix}-fwpol-hub"
  location                 = local.location
  resource_group_name      = azurerm_resource_group.lab.name
  sku                      = "Premium"
  threat_intelligence_mode = "Deny"
  tags                     = local.tags

  intrusion_detection {
    mode = "Deny"
  }
}

# Its private IP is the UDR next hop; its public IP supports controlled egress.
resource "azurerm_firewall" "hub" {
  name                = "${local.prefix}-afw-hub"
  location            = local.location
  resource_group_name = azurerm_resource_group.lab.name
  sku_name            = "AZFW_VNet"
  sku_tier            = "Premium"
  threat_intel_mode   = "Deny"
  zones               = ["1", "2", "3"]
  firewall_policy_id  = azurerm_firewall_policy.hub.id
  tags                = local.tags

  ip_configuration {
    name                 = "hub"
    subnet_id            = azurerm_subnet.lab["firewall"].id
    public_ip_address_id = azurerm_public_ip.edge["firewall"].id
  }
}

# A network rule preserves the HTTPS client IP; MSSQL application SNAT makes
# the private endpoint reply through the firewall instead of bypassing it.
resource "azurerm_firewall_policy_rule_collection_group" "lab" {
  name               = "p24-inspection"
  firewall_policy_id = azurerm_firewall_policy.hub.id
  priority           = 200

  network_rule_collection {
    name     = "private-app"
    priority = 200
    action   = "Allow"
    rule {
      name                  = "source-to-destination-app"
      protocols             = ["TCP"]
      source_addresses      = [local.ips.source_app]
      destination_addresses = [local.ips.azure_app]
      destination_ports     = ["443"]
    }
    rule {
      name                  = "destination-app-guest-agent-storage"
      protocols             = ["TCP"]
      source_addresses      = [local.ips.azure_app]
      destination_addresses = data.azurerm_network_service_tags.guest_agent_storage.ipv4_cidrs
      destination_ports     = ["443"]
    }
    dynamic "rule" {
      for_each = length(local.azure_app_software_https_cidrs) > 0 ? [true] : []
      content {
        name                  = "destination-app-approved-https-cidrs"
        protocols             = ["TCP"]
        source_addresses      = [local.ips.azure_app]
        destination_addresses = local.azure_app_software_https_cidrs
        destination_ports     = ["443"]
      }
    }
  }

  application_rule_collection {
    name     = "private-sql"
    priority = 300
    action   = "Allow"
    rule {
      name              = "private-sql-proxy"
      source_addresses  = concat([local.ips.azure_app], var.enable_source_sql_migration ? [local.ips.source_sql] : [])
      destination_fqdns = ["${var.sql_server_name}.database.windows.net"]
      protocols {
        type = "Mssql"
        port = 1433
      }
    }
  }

  application_rule_collection {
    name     = "destination-app-https"
    priority = 310
    action   = "Allow"
    rule {
      name              = "approved-https"
      source_addresses  = [local.ips.azure_app]
      destination_fqdns = local.azure_app_software_fqdns
      protocols {
        type = "Https"
        port = 443
      }
    }
  }
}
