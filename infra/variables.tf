variable "subscription_id" {
  description = "Target subscription UUID."
  type        = string
}

variable "owner" {
  description = "Lab owner tag."
  type        = string
}

variable "expires_on" {
  description = "Lab expiry date (yyyy-mm-dd) used for ownership and cleanup."
  type        = string
}

variable "sql_server_name" {
  description = "Globally unique Azure SQL server DNS label."
  type        = string
  validation {
    condition     = can(regex("^[a-z0-9]([a-z0-9-]{1,61}[a-z0-9])?$", var.sql_server_name))
    error_message = "Use a lowercase Azure SQL server label, without a suffix."
  }
}

variable "sql_entra_admin" {
  description = "Azure SQL Entra administrator identity."
  type = object({
    login     = string
    object_id = string
    tenant_id = string
  })
}

variable "ubuntu_image_version" {
  description = "Exact approved Ubuntu Marketplace image version."
  type        = string
  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+$", var.ubuntu_image_version))
    error_message = "Pin an exact Marketplace image version."
  }
}

variable "windows_image_version" {
  description = "Exact approved SQL Server Developer Marketplace image version."
  type        = string
  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+$", var.windows_image_version))
    error_message = "Pin an exact Marketplace image version."
  }
}

variable "windows_image_plan" {
  description = "Marketplace plan fields from the exact Windows image, or null if none."
  type = object({
    publisher = string
    product   = string
    name      = string
  })
  default = null
}

variable "admin_ssh_public_key" {
  description = "SSH public key for the Linux administrator."
  type        = string
}

variable "windows_admin_password" {
  description = "Windows administrator password from the local execution environment."
  type        = string
  sensitive   = true
}

variable "vpn_shared_key" {
  description = "High-entropy site-to-site VPN PSK supplied at execution."
  type        = string
  sensitive   = true
  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{32,128}$", var.vpn_shared_key))
    error_message = "Use 32 to 128 characters from the base64url alphabet."
  }
}

variable "sql_vm_disk_sizes" {
  description = "Approved persistent source data and log disk sizes in GiB, or null to defer extra disks."
  type        = object({ data = number, log = number })
  default     = null
  validation {
    condition     = var.sql_vm_disk_sizes == null ? true : alltrue([for size in values(var.sql_vm_disk_sizes) : size >= 4 && size <= 32767 && floor(size) == size])
    error_message = "Specify integer disk sizes from 4 to 32767 GiB."
  }
}

variable "sql_vm_disk_luns" {
  description = "Unused LUNs verified against the exact SQL Marketplace image."
  type        = object({ data = number, log = number })
  default     = { data = 0, log = 1 }
  validation {
    condition     = var.sql_vm_disk_luns.data != var.sql_vm_disk_luns.log && alltrue([for lun in values(var.sql_vm_disk_luns) : lun >= 0 && lun <= 3 && floor(lun) == lun])
    error_message = "Use two distinct LUNs between 0 and 3."
  }
}

variable "enable_source_sql_migration" {
  description = "Enable the temporary VM2-to-Azure SQL import path only during migration."
  type        = bool
  default     = false
}

variable "onprem_https_egress_prefixes" {
  description = "Approved IPv4 CIDRs for on-premises HTTPS dependencies. Empty denies forwarded public HTTPS."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for prefix in var.onprem_https_egress_prefixes : can(cidrnetmask(prefix)) && try(tonumber(split("/", prefix)[1]) >= 8, false)])
    error_message = "Supply scoped IPv4 CIDRs with prefix lengths of at least /8."
  }
}

variable "azure_app_https_fqdns" {
  description = "Approved HTTPS hostnames for the destination VM's package, identity and agent traffic."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for fqdn in var.azure_app_https_fqdns : can(regex("^[a-zA-Z0-9][a-zA-Z0-9.-]*\\.[a-zA-Z]{2,}$", fqdn))])
    error_message = "Supply explicit fully qualified DNS hostnames."
  }
}

variable "diagnostic_logs" {
  description = "Explicit diagnostic category names to verify before the first plan."
  type        = object({ firewall = set(string), vpn = set(string), database = set(string) })
  default = {
    firewall = ["AZFWApplicationRule", "AZFWNetworkRule"]
    vpn      = ["GatewayDiagnosticLog", "TunnelDiagnosticLog", "IKEDiagnosticLog"]
    database = ["Errors", "Timeouts", "Deadlocks"]
  }
}
