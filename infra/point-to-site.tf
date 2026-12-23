variable "point_to_site" {
  description = "Approved private IPv4 pool and restricted custom Entra application client ID. Null leaves P2S unconfigured."
  type = object({
    client_cidr = string
    audience_id = string
  })
  default = null

  validation {
    condition = var.point_to_site == null ? true : try(
      cidrnetmask(var.point_to_site.client_cidr) != "" &&
      split("/", var.point_to_site.client_cidr)[0] == cidrhost(var.point_to_site.client_cidr, 0) &&
      tonumber(split("/", var.point_to_site.client_cidr)[1]) <= 29 &&
      (
        startswith(var.point_to_site.client_cidr, "10.") && tonumber(split("/", var.point_to_site.client_cidr)[1]) >= 8 ||
        can(regex("^172\\.(1[6-9]|2[0-9]|3[01])\\.", var.point_to_site.client_cidr)) && tonumber(split("/", var.point_to_site.client_cidr)[1]) >= 12 ||
        startswith(var.point_to_site.client_cidr, "192.168.") && tonumber(split("/", var.point_to_site.client_cidr)[1]) >= 16
      ), false
    )
    error_message = "Provide a canonical private IPv4 network of /29 or larger wholly within an RFC1918 range."
  }

  validation {
    condition = var.point_to_site == null ? true : (
      can(regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$", var.point_to_site.audience_id)) &&
      !contains([
        "00000000-0000-0000-0000-000000000000",
        "c632b3df-fb67-4d84-bdcf-b95ad541b5c8",
        "41b23e61-6c1e-4545-b367-cd054e0ed4b4"
      ], lower(var.point_to_site.audience_id))
    )
    error_message = "Provide the restricted custom Entra application client ID, rather than a shared Azure VPN Client ID."
  }
}

locals {
  point_to_site_cidrs = var.point_to_site == null ? [] : [var.point_to_site.client_cidr]
  network_bounds = {
    for cidr in toset(concat(values(local.vnets), local.point_to_site_cidrs)) : cidr => {
      for bound, host in { first = 0, last = -1 } : bound =>
      sum([for index, octet in split(".", cidrhost(cidr, host)) : tonumber(octet) * pow(256, 3 - index)])
    }
  }
  point_to_site_overlaps = var.point_to_site == null ? false : anytrue([
    for vnet in values(local.vnets) :
    local.network_bounds[var.point_to_site.client_cidr].first <= local.network_bounds[vnet].last &&
    local.network_bounds[var.point_to_site.client_cidr].last >= local.network_bounds[vnet].first
  ])
  security_endpoint_cidr = "10.24.48.32/27"
  vault_private_ip       = cidrhost(local.security_endpoint_cidr, 10)
}

output "laptop_vpn" {
  description = "Azure VPN Client DNS and Key Vault settings when P2S is configured."
  value = var.point_to_site == null ? null : {
    client_cidr      = var.point_to_site.client_cidr
    dns_server       = local.ips.dns_in
    vault_hostname   = trimsuffix(trimprefix(azurerm_key_vault.disk.vault_uri, "https://"), "/")
    vault_private_ip = local.vault_private_ip
  }
}
