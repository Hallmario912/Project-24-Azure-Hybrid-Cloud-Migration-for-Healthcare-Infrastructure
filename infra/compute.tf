locals {
  linux_vms = {
    source_app = "onprem-app"
    appliance  = "onprem-vpn"
    azure_app  = "azure-app"
  }
}

# Deterministic NIC addresses are the source boundaries for routes and rules.
# The selected Dasv6 size requires Accelerated Networking on every VM NIC.
resource "azurerm_network_interface" "lab" {
  for_each                       = { for role, name in local.linux_vms : role => name if role != "appliance" }
  name                           = "${local.prefix}-nic-${each.value}"
  location                       = local.location
  resource_group_name            = azurerm_resource_group.lab.name
  accelerated_networking_enabled = true
  tags                           = local.tags

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.lab[each.key].id
    private_ip_address_allocation = "Static"
    private_ip_address            = local.ips[each.key]
  }

  depends_on = [azurerm_subnet_network_security_group_association.lab, azurerm_subnet_route_table_association.lab]
}

# Separate the edge NIC from the workload NICs so the public IP is an explicit exception.
resource "azurerm_network_interface" "appliance" {
  name                           = "${local.prefix}-nic-onprem-vpn"
  location                       = local.location
  resource_group_name            = azurerm_resource_group.lab.name
  accelerated_networking_enabled = true
  ip_forwarding_enabled          = true
  tags                           = local.tags

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.lab["appliance"].id
    private_ip_address_allocation = "Static"
    private_ip_address            = local.ips.appliance
    public_ip_address_id          = azurerm_public_ip.edge["appliance"].id
  }

  depends_on = [azurerm_subnet_network_security_group_association.lab]
}

# The Windows host resolves the target via the on-premises dnsmasq forwarder.
resource "azurerm_network_interface" "source_sql" {
  name                           = "${local.prefix}-nic-onprem-sql"
  location                       = local.location
  resource_group_name            = azurerm_resource_group.lab.name
  accelerated_networking_enabled = true
  dns_servers                    = [local.ips.source_app]
  tags                           = local.tags

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.lab["source_sql"].id
    private_ip_address_allocation = "Static"
    private_ip_address            = local.ips.source_sql
  }

  depends_on = [azurerm_subnet_network_security_group_association.lab, azurerm_subnet_route_table_association.lab]
}

# Linux hosts run the apps, dnsmasq, or the network appliance by role.
resource "azurerm_linux_virtual_machine" "lab" {
  for_each                        = local.linux_vms
  name                            = "${local.prefix}-vm-${each.value}"
  location                        = local.location
  resource_group_name             = azurerm_resource_group.lab.name
  size                            = local.vm_size
  admin_username                  = "p24admin"
  disable_password_authentication = true
  network_interface_ids           = [each.key == "appliance" ? azurerm_network_interface.appliance.id : azurerm_network_interface.lab[each.key].id]
  secure_boot_enabled             = true
  vtpm_enabled                    = true
  encryption_at_host_enabled      = true
  patch_mode                      = "AutomaticByPlatform"
  allow_extension_operations      = true
  custom_data = each.key == "source_app" ? base64encode(templatefile("${path.module}/../cloud-init/source-app.yaml.tftpl", {
    source_app_ip = local.ips.source_app
    dns_in_ip     = local.ips.dns_in
  })) : null
  tags = local.tags

  admin_ssh_key {
    username   = "p24admin"
    public_key = var.admin_ssh_public_key
  }
  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = 32
  }
  # Managed boot diagnostics supports network-independent console recovery.
  boot_diagnostics {}

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = var.ubuntu_image_version
  }
  dynamic "identity" {
    for_each = each.key == "azure_app" ? [true] : []
    content {
      type = "SystemAssigned"
    }
  }
}

# Marketplace SQL Developer is for the simulated on-premises SQL VM.
resource "azurerm_windows_virtual_machine" "source_sql" {
  name                       = "${local.prefix}-vm-onprem-sql"
  computer_name              = "p24-src-sql"
  location                   = local.location
  resource_group_name        = azurerm_resource_group.lab.name
  size                       = local.vm_size
  admin_username             = "p24admin"
  admin_password             = var.windows_admin_password
  network_interface_ids      = [azurerm_network_interface.source_sql.id]
  secure_boot_enabled        = true
  vtpm_enabled               = true
  encryption_at_host_enabled = true
  # Windows Update manages security updates for this SQL Developer image.
  patch_mode                 = "AutomaticByOS"
  automatic_updates_enabled  = true
  allow_extension_operations = true
  tags                       = local.tags

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = 128
  }
  boot_diagnostics {}

  source_image_reference {
    publisher = "MicrosoftSQLServer"
    offer     = "sql2022-ws2022"
    sku       = "sqldev-gen2"
    version   = var.windows_image_version
  }
  dynamic "plan" {
    for_each = var.windows_image_plan == null ? [] : [var.windows_image_plan]
    content {
      publisher = plan.value.publisher
      product   = plan.value.product
      name      = plan.value.name
    }
  }
}

# Allocate supplemental storage only when the image disk inventory and sizes are approved.
resource "azurerm_managed_disk" "source_sql" {
  for_each                      = var.sql_vm_disk_sizes == null ? {} : tomap(var.sql_vm_disk_sizes)
  name                          = "${local.prefix}-disk-sql-${each.key}"
  location                      = local.location
  resource_group_name           = azurerm_resource_group.lab.name
  storage_account_type          = "StandardSSD_LRS"
  create_option                 = "Empty"
  disk_size_gb                  = each.value
  public_network_access_enabled = false
  network_access_policy         = "DenyAll"
  disk_encryption_set_id        = azurerm_disk_encryption_set.sql[0].id
  depends_on                    = [azurerm_role_assignment.disk_key]
  tags                          = local.tags
}

resource "azurerm_virtual_machine_data_disk_attachment" "source_sql" {
  for_each           = azurerm_managed_disk.source_sql
  managed_disk_id    = each.value.id
  virtual_machine_id = azurerm_windows_virtual_machine.source_sql.id
  lun                = var.sql_vm_disk_luns[each.key]
  caching            = each.key == "data" ? "ReadOnly" : "None"
}
