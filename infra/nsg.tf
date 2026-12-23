locals {
  # Each entry contains direction, protocol, source ranges, destination ranges
  # and destination ports. Stateful replies use the original flow's allow.
  workload_rules = {
    source_app = {
      Inbound = [{ name = "dns-local", protocols = ["Tcp", "Udp"], sources = [local.ips.source_sql, local.subnets.dns_out.cidr], destinations = [local.ips.source_app], ports = ["53"] }]
      Outbound = [
        { name = "sql-source", protocols = ["Tcp"], sources = [local.ips.source_app], destinations = [local.ips.source_sql], ports = ["1433"] },
        { name = "app-hybrid", protocols = ["Tcp"], sources = [local.ips.source_app], destinations = [local.ips.azure_app], ports = ["443"] },
        { name = "dns-hybrid", protocols = ["Tcp", "Udp"], sources = [local.ips.source_app], destinations = [local.ips.dns_in], ports = ["53"] }
      ]
    }
    source_sql = {
      Inbound = [{ name = "sql-source", protocols = ["Tcp"], sources = [local.ips.source_app], destinations = [local.ips.source_sql], ports = ["1433"] }]
      Outbound = concat(
        [{ name = "dns-local", protocols = ["Tcp", "Udp"], sources = [local.ips.source_sql], destinations = [local.ips.source_app], ports = ["53"] }],
        var.enable_source_sql_migration ? [{ name = "sql-migration", protocols = ["Tcp"], sources = [local.ips.source_sql], destinations = [local.ips.sql_endpoint], ports = ["1433"] }] : []
      )
    }
    appliance = {
      Inbound = [
        { name = "ike-peer", protocols = ["Udp"], sources = [azurerm_public_ip.edge["gateway"].ip_address], destinations = [local.ips.appliance], ports = ["500", "4500"] },
        { name = "dns-to-hub", protocols = ["Tcp", "Udp"], sources = [local.ips.source_app], destinations = [local.ips.dns_in], ports = ["53"] },
        { name = "dns-to-site", protocols = ["Tcp", "Udp"], sources = [local.subnets.dns_out.cidr], destinations = [local.ips.source_app], ports = ["53"] },
        { name = "app-hybrid", protocols = ["Tcp"], sources = [local.ips.source_app], destinations = [local.ips.azure_app], ports = ["443"] }
      ]
      Outbound = [
        { name = "ike-peer", protocols = ["Udp"], sources = [local.ips.appliance], destinations = [azurerm_public_ip.edge["gateway"].ip_address], ports = ["500", "4500"] },
        { name = "dns-to-site", protocols = ["Tcp", "Udp"], sources = [local.subnets.dns_out.cidr], destinations = [local.ips.source_app], ports = ["53"] }
      ]
    }
    azure_app = {
      Inbound = [{ name = "app-hybrid", protocols = ["Tcp"], sources = [local.ips.source_app], destinations = [local.ips.azure_app], ports = ["443"] }]
      Outbound = concat(
        [{ name = "private-sql", protocols = ["Tcp"], sources = [local.ips.azure_app], destinations = [local.ips.sql_endpoint], ports = ["1433"] }],
        [{ name = "firewall-https", protocols = ["Tcp"], sources = [local.ips.azure_app], destinations = ["Internet"], ports = ["443"] }]
      )
    }
    sql_endpoint = {
      Inbound  = [{ name = "firewall-sql", protocols = ["Tcp"], sources = [local.subnets.firewall.cidr], destinations = [local.ips.sql_endpoint], ports = ["1433"] }]
      Outbound = []
    }
    dns_in = {
      Inbound = concat([
        { name = "dns-from-site", protocols = ["Tcp", "Udp"], sources = [local.ips.source_app], destinations = [local.ips.dns_in], ports = ["53"] },
        { name = "resolver-health", protocols = ["Tcp"], sources = ["AzureLoadBalancer"], destinations = [local.subnets.dns_in.cidr], ports = ["*"] }
        ], var.point_to_site == null ? [] : [
        { name = "dns-from-laptop-vpn", protocols = ["Tcp", "Udp"], sources = local.point_to_site_cidrs, destinations = [local.ips.dns_in], ports = ["53"] }
      ])
      Outbound = [{ name = "resolver-platform-dns", protocols = ["Tcp", "Udp"], sources = [local.subnets.dns_in.cidr], destinations = ["AzurePlatformDNS"], ports = ["53"] }]
    }
    dns_out = {
      Inbound = [{ name = "resolver-health", protocols = ["Tcp"], sources = ["AzureLoadBalancer"], destinations = [local.subnets.dns_out.cidr], ports = ["*"] }]
      Outbound = [
        { name = "dns-to-site", protocols = ["Tcp", "Udp"], sources = [local.subnets.dns_out.cidr], destinations = [local.ips.source_app], ports = ["53"] },
        { name = "resolver-platform-dns", protocols = ["Tcp", "Udp"], sources = [local.subnets.dns_out.cidr], destinations = ["AzurePlatformDNS"], ports = ["53"] }
      ]
    }
  }
  nsg_subnets = toset(["source_app", "source_sql", "appliance", "azure_app", "sql_endpoint", "dns_in", "dns_out"])
  # Keep these as separate entries so the addresses can depend on Azure public IP allocation
  # while the Terraform rule identities remain known during planning.
  nsg_rules = flatten([
    for subnet in local.nsg_subnets : [
      for direction in ["Inbound", "Outbound"] : [
        for i, rule in concat(
          local.workload_rules[subnet][direction],
          direction == "Outbound" && contains(["source_app", "source_sql", "azure_app", "appliance"], subnet) ? [
            { name = "platform-agent", protocols = ["Tcp"], sources = [local.ips[subnet]], destinations = ["168.63.129.16"], ports = ["80", "32526"] },
            { name = "platform-dns", protocols = ["Tcp", "Udp"], sources = [local.ips[subnet]], destinations = ["AzurePlatformDNS"], ports = ["53"] },
            { name = "platform-imds", protocols = ["Tcp"], sources = [local.ips[subnet]], destinations = ["AzurePlatformIMDS"], ports = ["80"] }
          ] : [],
          subnet == "appliance" && direction == "Inbound" && var.enable_source_sql_migration ? [
            { name = "sql-migration", protocols = ["Tcp"], sources = [local.ips.source_sql], destinations = [local.ips.sql_endpoint], ports = ["1433"] }
          ] : [],
          [
            for flow in local.onprem_guest_egress : {
              name         = "software-${replace(flow.vm, "_", "-")}-${flow.name}"
              protocols    = ["Tcp"]
              sources      = [direction == "Outbound" && subnet == "appliance" ? local.ips.appliance : flow.source]
              destinations = flow.destinations
              ports        = [flow.port]
              } if(
              direction == "Outbound" && (subnet == flow.vm || subnet == "appliance") ||
              direction == "Inbound" && subnet == "appliance" && flow.vm != "appliance"
            )
          ]
          ) : [
          for j, protocol in rule.protocols : {
            subnet   = subnet, direction = direction, name = rule.name, protocol = protocol,
            priority = 100 + i * 10 + j, sources = rule.sources, destinations = rule.destinations, ports = rule.ports
          }
        ]
      ]
    ]
  ])
  nsg_denies = { for entry in setproduct(local.nsg_subnets, ["Inbound", "Outbound"]) : "${entry[0]}-${entry[1]}" => { subnet = entry[0], direction = entry[1] } }
}

# Workload and endpoint NSGs enforce explicit flows before Azure's defaults.
resource "azurerm_network_security_group" "lab" {
  for_each            = local.nsg_subnets
  name                = "${local.prefix}-nsg-${replace(each.key, "_", "-")}"
  location            = local.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags
}

resource "azurerm_network_security_rule" "allow" {
  for_each                     = { for rule in local.nsg_rules : "${rule.subnet}-${rule.direction}-${rule.name}-${rule.protocol}" => rule if !contains(["platform-dns", "platform-imds", "resolver-platform-dns"], rule.name) }
  name                         = each.key
  resource_group_name          = azurerm_resource_group.lab.name
  network_security_group_name  = azurerm_network_security_group.lab[each.value.subnet].name
  priority                     = each.value.priority
  direction                    = each.value.direction
  access                       = "Allow"
  protocol                     = each.value.protocol
  source_port_range            = "*"
  source_address_prefix        = length(each.value.sources) == 1 ? each.value.sources[0] : null
  source_address_prefixes      = length(each.value.sources) > 1 ? each.value.sources : null
  destination_address_prefix   = length(each.value.destinations) == 1 ? each.value.destinations[0] : null
  destination_address_prefixes = length(each.value.destinations) > 1 ? each.value.destinations : null
  destination_port_range       = length(each.value.ports) == 1 ? each.value.ports[0] : null
  destination_port_ranges      = length(each.value.ports) > 1 ? each.value.ports : null
}

resource "azurerm_network_security_rule" "deny" {
  for_each                    = local.nsg_denies
  name                        = "deny-unlisted-${lower(each.value.direction)}"
  resource_group_name         = azurerm_resource_group.lab.name
  network_security_group_name = azurerm_network_security_group.lab[each.value.subnet].name
  priority                    = 4096
  direction                   = each.value.direction
  access                      = "Deny"
  protocol                    = "*"
  source_port_range           = "*"
  destination_port_range      = "*"
  source_address_prefix       = "*"
  destination_address_prefix  = "*"
}

resource "azurerm_subnet_network_security_group_association" "lab" {
  for_each                  = local.nsg_subnets
  subnet_id                 = azurerm_subnet.lab[each.key].id
  network_security_group_id = azurerm_network_security_group.lab[each.key].id
  depends_on                = [azurerm_network_security_rule.allow, azurerm_network_security_rule.deny]
}

