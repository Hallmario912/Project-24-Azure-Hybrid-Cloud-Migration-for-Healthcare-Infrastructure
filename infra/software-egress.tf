variable "software_https_cidrs" {
  description = "Operator-verified, destination-specific public HTTPS CIDRs by VM, for Ubuntu archives, Windows updates, guest agents or approved dependencies."
  type        = map(set(string))
  default     = {}

  validation {
    condition = alltrue(flatten([
      for vm, prefixes in var.software_https_cidrs : concat(
        [contains(["source_app", "source_sql", "appliance", "azure_app"], vm)],
        [for prefix in prefixes : try(cidrnetmask(prefix) != "" && tonumber(split("/", prefix)[1]) >= 24, false)]
      )
    ]))
    error_message = "Use known VM keys and destination IPv4 CIDRs of /24 or narrower."
  }
}

variable "windows_update_http_cidrs" {
  description = "Operator-verified public destination CIDRs for required Windows Update HTTP endpoints, if used."
  type        = set(string)
  default     = []

  validation {
    condition     = alltrue([for prefix in var.windows_update_http_cidrs : try(cidrnetmask(prefix) != "" && tonumber(split("/", prefix)[1]) >= 24, false)])
    error_message = "Use destination IPv4 CIDRs of /24 or narrower."
  }
}

# The same regional Azure Storage IPv4 ranges must reach the NSGs and nftables.
# This lookup refreshes with Terraform reads and creates no Azure resource.
data "azurerm_network_service_tags" "guest_agent_storage" {
  location        = local.location
  service         = "Storage"
  location_filter = local.location
}

locals {
  # Microsoft-documented Azure Global Windows activation peers.
  windows_kms_cidrs = ["20.118.99.224/32", "40.83.235.53/32"]

  onprem_guest_egress = flatten([
    for vm in ["source_app", "source_sql", "appliance"] : [
      for service, flow in {
        agent-https = {
          port         = "443"
          destinations = sort(data.azurerm_network_service_tags.guest_agent_storage.ipv4_cidrs)
        }
        https = {
          port         = "443"
          destinations = sort(tolist(setunion(var.onprem_https_egress_prefixes, lookup(var.software_https_cidrs, vm, toset([])))))
        }
        windows-update = {
          port         = "80"
          destinations = vm == "source_sql" ? sort(tolist(var.windows_update_http_cidrs)) : []
        }
        windows-kms = {
          port         = "1688"
          destinations = vm == "source_sql" ? local.windows_kms_cidrs : []
        }
        } : {
        vm           = vm
        name         = service
        source       = local.ips[vm]
        port         = flow.port
        destinations = flow.destinations
      } if length(flow.destinations) > 0
    ]
  ])

  # The Azure app can use exact hostnames because its egress crosses Azure Firewall.
  azure_app_software_fqdns = setunion(var.azure_app_https_fqdns, [
    "azure.archive.ubuntu.com",
    # Official signed Ubuntu 24.04 repository for Microsoft ODBC Driver 18.
    "packages.microsoft.com",
    "security.ubuntu.com"
  ])
  azure_app_software_https_cidrs = lookup(var.software_https_cidrs, "azure_app", toset([]))
}

output "vpn_guest_egress" {
  description = "Reviewed TCP destination manifest for configure-vpn.sh; excludes appliance-local traffic, which its subnet NSG filters."
  value       = [for rule in local.onprem_guest_egress : rule if rule.vm != "appliance"]
}
