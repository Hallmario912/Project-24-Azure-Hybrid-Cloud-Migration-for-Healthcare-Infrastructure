# Resource inventory

## Final inventory reconciliation

The table below is the design bill of materials, not a count of all Terraform instances. At teardown, 184 tracked instances were accounted for (183 direct destructions and one state removal for the SQL Defender child whose parent was subsequently deleted). Terraform state was empty and the lab resource group was absent. Only default Network Watchers remained in the subscription resource inventory. No active lab resources were identified. Recovery objects and separately created identity objects were not independently inventoried.


All regional resources are in the P24 lab resource group in West US 3. Azure Private DNS is global. The [architecture review](architecture-review.md) contains addresses and allowed paths.

| Planned items | Count | Purpose |
|---|---:|---|
| Resource group | 1 | Lab ownership, scoped roles and cleanup |
| VNets / subnets | 4 / 10 | Site, hub, app and data segmentation, including the security endpoint subnet |
| VNet peering objects | 4 | Two hub-spoke relationships configured in both directions |
| Route tables / associations / routes | 3 / 4 / 10 | Fail-closed site routing, inspection and symmetric returns |
| NSGs / associations | 8 / 8 | Workload, appliance, resolver and private endpoint traffic limits |
| Standard static IPv4s | 3 | Gateway, strongSwan peer and firewall egress |
| VPN Gateway / Local Network Gateway / connection | 1 each | Static routes and S2S IPsec with VpnGw1AZ Generation 1 |
| Firewall / policy / rule collection group | 1 each | Azure Firewall Premium inspection and signature IDPS |
| DNS Private Resolver / endpoints / forwarding ruleset | 1 / 2 / 1 | Conditional DNS, with one rule and one app VNet link |
| Private DNS zone / VNet links | 1 / 2 | SQL name resolution in hub and app spoke |
| VM NICs / VMs / OS disks | 4 each | Ubuntu source app, Ubuntu VPN, Windows SQL Developer and Ubuntu destination app |
| Source SQL data and log disks | 2 | Approved 32 GiB Standard SSD LRS disks at LUNs 0 and 1, encrypted with the SQL disk DES |
| SQL server / database / private endpoint | 1 each | Entra-only Business Critical target, 2 vCores, 128 GB, with endpoint DNS zone group |
| System-assigned identity | 1 | VM4 authenticates to SQL using its Entra principal |
| Log Analytics workspace | 1 | Workspace RBAC, firewall, VPN and SQL diagnostics, and SQL audit events |
| Security email action group | 1 | Routes the existing VM Activity Log alerts to the approved recipient |
| SQL Defender / Express VA ARM children | 1 each | Server-scoped threat protection and vulnerability scanning |
| SQL audit storage / lifecycle / Blob private endpoint and DNS zone | 1 each | 365-day archive with Entra writer and restricted reader paths |
| Key Vault / vault endpoint / DNS zone | 1 each | Mandatory private access for the audit CMK even when SQL VM data disks are omitted |
| Audit key / disk key / DES | 1 each | Audit storage and SQL VM disks use distinct rotating keys |
| Added managed identities / scoped roles | SQL server, audit encryption identity and DES | SQL writes audit records. The audit encryption identity and DES each use their own key. |
| SQL outbound audit firewall rule | 1 | Allows only the configured audit account Blob FQDN |

The appliance public IP supports IKE restricted to the Azure VPN peer and approved bootstrap egress. The firewall public IP supports inspected egress. Workload VM NICs and the SQL endpoint use private addresses. All four OS disks use Premium SSD LRS.
