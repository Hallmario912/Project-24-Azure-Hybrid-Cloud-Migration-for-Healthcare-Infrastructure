# Cleanup procedure

## Executed teardown — December 22, 2026

| Stage | Direct destructions |
|---|---:|
| Encryption and audit dependencies | 16 |
| Key Vault | 3 |
| Compute and SQL database | 8 |
| Network services | 32 |
| Remaining infrastructure, initial attempt | 122 |
| Recovery plan | 2 |
| Total | 183 |

The remaining tracked SQL Defender advanced threat protection child returned HTTP 405 on DELETE. After the failed operation, `terraform state rm "azapi_resource.sql_defender"` removed the unsupported child from state; a fresh destroy plan removed its parent SQL logical server and the resource group. One state removal plus 183 direct destructions accounted for 184 tracked instances. State removal alone is not proof of Azure deletion.

Final checks: Terraform state empty; `az group exists --name p24-rg-westus3` returned false; portal confirmed group absence; subscription inventory contained only the two default Network Watchers; no Standard-tier Defender pricing entries returned. Final posted billing, soft-deleted objects and manually created Entra application cleanup remain unverified.


With separate cleanup authorization, verify the subscription, lab resource group and Terraform state scope. Preserve approved infrastructure recovery artifacts and evidence in restricted storage.

Obtain a disposition for the SQL audit archive first. Deleting its lab storage account ends access to the active archive even if the object retention setting is 365 days. Preserve required records through an approved retained destination before cleanup. Retire encrypted disks and snapshots before the disk encryption set, key and vault. Key Vault soft-delete and purge protection retain recovery objects after active resources have been removed.

1. Stop lab traffic and close any temporary test access. Review the intended removals and external dependencies against the resource inventory.
2. Perform approved Terraform cleanup and allow for dependency deletion time. Keep the state backend reachable through final verification.
3. Verify absence or approved retention of SQL, VPN, firewall, resolver endpoints, public IPs, disks, private endpoints and diagnostics. Check for resources left outside the group by earlier work and for retained backups or state versions.
4. Capture deletion timestamps and reconcile posted charges. Remove temporary credentials through the approved process and retain only the authorized evidence and state history.
