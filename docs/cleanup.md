# Cleanup procedure

With separate cleanup authorization, verify the subscription, lab resource group and Terraform state scope. Preserve approved synthetic recovery artifacts and evidence in restricted storage.

Obtain a disposition for the SQL audit archive first. Deleting its lab storage account ends access to the active archive even if the object retention setting is 365 days. Preserve required records through an approved retained destination before cleanup. Retire encrypted disks and snapshots before the disk encryption set, key and vault. Key Vault soft-delete and purge protection retain recovery objects after active resources have been removed.

1. Stop lab traffic and end temporary migration access. Review the intended removals and external dependencies against the resource inventory.
2. Perform approved Terraform cleanup and allow for dependency deletion time. Keep the state backend reachable through final verification.
3. Verify absence or approved retention of SQL, VPN, firewall, resolver endpoints, public IPs, disks, private endpoints and diagnostics. Check for resources left outside the group by earlier work and for retained backups or state versions.
4. Capture deletion timestamps and reconcile posted charges. Remove temporary credentials through the approved process and retain only the authorized evidence and state history.
