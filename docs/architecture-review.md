# Project 24 architecture review

## Post-deployment architecture outcome

The design below records the intended hub-and-spoke architecture and its evolution. Infrastructure was deployed and later removed. P2S transport to the private Key Vault endpoint worked, and the S2S tunnel established with bidirectional counters. Hybrid DNS did not pass runtime validation: resolver queries timed out despite Connected/Succeeded status and expected routing. The hosts workaround did not repair DNS. End-to-end migration was not verified. See [runtime troubleshooting](troubleshooting-log.md) and [cleanup](cleanup.md).


**Current local security design:** Firewall and policy are Premium with signature IDPS in Deny mode. Zone redundancy is enabled for the existing `BC_Gen5_2`, 2-vCore, 128 GB target. SQL audit uses restricted Blob storage and the existing workspace, and the SQL server permits outbound access to that exact Blob hostname. The audit CMK always uses the existing private Key Vault, which also supplies the separate DES key when the optional SQL disks are enabled. Azure SQL Defender and Express VA are server-scoped ARM resources. Ledger remains disabled pending compatibility evidence. See the [review corrections](final-review-remediation.md) for the scoped egress and private provisioning path.

**Historical planning status:** Proposed for review. The workspace was empty and had no Git metadata. Azure preflight results supplied in the brief are the planning baseline. This review records design checks and future acceptance tests. The Terraform implementation, deployment, migration, and live traffic tests are pending separate authorization.

## 1. Proposed repository structure

```text
Azure-Hybrid-Cloud-Migration/
├── README.md
├── .gitignore
├── docs/
│   ├── architecture-review.md        # This checkpoint
│   ├── architecture.md               # Diagram, addresses, routes and flows
│   ├── bill-of-materials.md
│   ├── finops.md
│   ├── deployment-guide.md
│   ├── migration-plan.md
│   ├── validation-checklist.md
│   ├── troubleshooting-log.md
│   ├── operational-runbook.md
│   ├── rollback.md
│   ├── cleanup.md
│   └── screenshots/
│       └── README.md
├── infra/
│   ├── main.tf                       # West US 3 lab composition
│   ├── providers.tf
│   ├── variables.tf
│   ├── outputs.tf
│   ├── terraform.tfvars.example
│   └── modules/                     # network, vpn, firewall, dns, compute, sql, monitoring
├── cloud-init/                       # Ubuntu bootstrap templates
├── scripts/                          # PowerShell 7 preflight, validation, migration and cleanup
└── workload/                        # App, schema and synthetic seed data
```

Use `p24` in resource names, with a suffix for globally unique names. Tag resources where supported with project, environment, owner, and expiration. Commit the provider lock file and sanitized examples. Keep Terraform state, real variable files, generated keys, BACPACs, and credentials out of Git. Scope access to state because provider inputs and outputs can persist there even when Terraform masks them in console output. Use an existing approved state backend if available, or restricted local state for the lab. Use an SSH public key for Linux and supply the Windows credential and VPN PSK at execution through approved secret handling. Avoid secrets in cloud-init and logs.

## 2. Addressing and service subnets

All VNets are in `westus3`. The four private blocks are disjoint. Check them against any corporate, client VPN, or existing lab ranges before implementation. Unlisted space stays unallocated. Each subnet reserves the first four and final addresses per Azure conventions.

| VNet | Address space | Subnet | CIDR | Service or reserved address |
|---|---|---|---|---|
| `p24-vnet-onprem` | `10.24.0.0/20` | `snet-onprem-app` | `10.24.0.0/24` | VM1 app and dnsmasq `10.24.0.10` |
| `p24-vnet-onprem` | `10.24.0.0/20` | `snet-onprem-sql` | `10.24.1.0/24` | VM2 Windows and SQL Developer `10.24.1.10` |
| `p24-vnet-onprem` | `10.24.0.0/20` | `snet-onprem-vpn` | `10.24.2.0/27` | VM3 strongSwan `10.24.2.10` with a Standard static public IPv4 |
| `p24-vnet-hub` | `10.24.16.0/20` | `GatewaySubnet` | `10.24.16.0/27` | VpnGw1AZ, platform-assigned private IPs and one zone-redundant Standard static public IPv4 |
| `p24-vnet-hub` | `10.24.16.0/20` | `AzureFirewallSubnet` | `10.24.16.64/26` | Azure Firewall Premium, private next hop from its deployed output and one Standard static public IPv4 |
| `p24-vnet-hub` | `10.24.16.0/20` | `snet-dns-in` | `10.24.16.128/28` | Resolver inbound VIP `10.24.16.132`, static, subnet delegated to `Microsoft.Network/dnsResolvers` |
| `p24-vnet-hub` | `10.24.16.0/20` | `snet-dns-out` | `10.24.16.144/28` | Resolver outbound endpoint, use subnet CIDR for source rules, same delegation |
| `p24-vnet-app` | `10.24.32.0/20` | `snet-azure-app` | `10.24.32.0/24` | VM4 destination app `10.24.32.10` |
| `p24-vnet-data` | `10.24.48.0/20` | `snet-sql-pe` | `10.24.48.0/27` | SQL private endpoint `10.24.48.10`, enable private endpoint route and NSG policies |
| `p24-vnet-data` | `10.24.48.0/20` | `snet-security-pe` | `10.24.48.32/27` | Audit Blob and Key Vault private endpoints, security NSG and hub DNS links |

Set each VM's private address in Azure and let the guest obtain it via DHCP. The SQL endpoint targets the logical server's `sqlServer` subresource. Associate a private DNS zone group for `privatelink.database.windows.net`, with zone links to the hub and app spoke and auto-registration disabled. Only the three listed public IPs are planned. App, source SQL, and target SQL have private access paths. [Private endpoint DNS values](https://learn.microsoft.com/en-us/azure/private-link/private-endpoint-dns) · [Resolver endpoints and rulesets](https://learn.microsoft.com/en-us/azure/dns/private-resolver-endpoints-rulesets) · [Azure Firewall subnet sizing](https://learn.microsoft.com/en-us/azure/networking/design-guide/azure-firewall)

## 3. Traffic-flow diagram

```mermaid
flowchart LR
    subgraph O[Simulated on-premises]
        A[Source app and dnsmasq]
        S[SQL Developer and SqlPackage]
        N[strongSwan and limited bootstrap egress]
        A -->|Source SQL TCP 1433| S
        A <--> N
        S <--> N
    end
    subgraph H[Azure hub]
        G[VpnGw1AZ]
        F[Azure Firewall Premium]
        I[DNS inbound]
        D[DNS outbound]
        G <-->|App and SQL migration| F
        G <-->|Conditional DNS over VPN| I
        G <-->|Conditional DNS over VPN| D
    end
    subgraph P[Azure app spoke]
        W[Destination app]
    end
    subgraph T[Azure data spoke]
        E[Private endpoint]
    end
    N <==>|IKEv2 and IPsec| G
    F <-->|Hub-app peering| W
    F <-->|Hub-data peering| E
    E --> B[Azure SQL Business Critical]
    W -.-> Z[Azure-provided DNS]
    Z -.->|p24.test ruleset| D
    I -.-> Q[Azure SQL private DNS zone]
    Z -.-> Q
    W -.->|Approved Internet egress via firewall| F
```

## 4. Routing and gateway transit

Create hub ↔ app and hub ↔ data peerings, each with both directions configured. Enable virtual network access and forwarded traffic. Enable `allow_gateway_transit` on the hub side and `use_remote_gateways` on each spoke side. The on-premises VNet reaches Azure only through the S2S connection. Use route-based IKEv2, one active-standby VpnGw1AZ and static prefixes with BGP off. Microsoft's SKU matrix lists VpnGw1AZ under Generation 1. Confirm the explicit provider/API combination before implementation because Microsoft's public-IP walkthrough shows a different generation. The Local Network Gateway peer is VM3's public IPv4 and its prefixes are `10.24.0.0/24` and `10.24.1.0/24`. Configure strongSwan to route the three Azure `/20` prefixes via XFRM and agree traffic selectors, proposals, DPD, rekey, and NAT-T with the gateway. Leave the peer's public IP reachable through VM3's underlay. [VPN SKU matrix](https://learn.microsoft.com/en-us/azure/vpn-gateway/about-gateway-skus) · [Gateway public IP guidance](https://learn.microsoft.com/en-us/azure/virtual-network/ip-services/configure-public-ip-vpn-gateway) · [Hub-and-spoke gateway transit](https://learn.microsoft.com/en-us/azure/networking/design-guide/hub-spoke)

| Attached to | Destination | Next hop and purpose |
|---|---|---|
| On-prem app and SQL subnets | `10.24.16.0/20`, `10.24.32.0/20`, `10.24.48.0/20` | Virtual appliance `10.24.2.10`. Linux sends Azure prefixes into IPsec with original source addresses. Unreachable tunnel routes must fail closed. |
| On-prem app and SQL subnets | `0.0.0.0/0` | Virtual appliance `10.24.2.10` for explicitly allowed Internet bootstrap. Linux SNATs this traffic to its NIC private IP before Azure maps it to the appliance public IP. Same-VNet app/SQL uses system routes. |
| On-prem VPN appliance | Azure `/20` prefixes | Guest XFRM routes. Azure subnet retains Internet underlay and same-VNet routes. Enable IP forwarding on VM3's NIC and in Linux. |
| `GatewaySubnet` | `10.24.32.0/24`, `10.24.48.10/32` | Azure Firewall private next hop. Keep gateway route propagation enabled. No default UDR or NSG on this subnet. The inbound DNS VIP retains the hub-local system route. |
| `snet-azure-app` | `10.24.0.0/24`, `10.24.1.0/24`, `10.24.48.10/32`, `0.0.0.0/0` | Azure Firewall private next hop. Disable gateway route propagation on this workload route table to prevent a direct return path. Add explicit UDRs as shown because more specific system and gateway routes can beat a default route. |
| `AzureFirewallSubnet` | On-premises workloads, app spoke and SQL endpoint, public Internet | Keep VPN route propagation, VNet peering and system Internet routes. Validate both on-premises prefixes resolve to Virtual Network Gateway with the static Local Network Gateway setup. |
| Resolver inbound and outbound subnets | On-premises app and SQL prefixes | Use hub's propagated VPN routes. These DNS exchanges are restricted at the appliance, resolver subnet where supported, and VM1, and travel directly through the hub gateway. |
| `snet-sql-pe` | Firewall source-NAT address | System peering route back to hub. Scope endpoint TCP 1433 to the firewall subnet to cover the firewall's private SNAT addresses. SQL clients use the logical server FQDN and Proxy mode. |

Private endpoint policy and `/32` UDRs on the app and gateway paths are required for the intended override. The MSSQL application rule applies source NAT to both paths, so the endpoint returns traffic to the firewall. For HTTPS from VM1 to VM4, use a private IP network rule with source preserved and the app subnet's on-premises return routes through the same firewall. [Azure routing and route precedence](https://learn.microsoft.com/en-us/azure/virtual-network/virtual-networks-udr-overview) · [Private endpoint inspection patterns](https://learn.microsoft.com/en-us/azure/private-link/inspect-traffic-with-azure-firewall) · [SQL FQDN filtering](https://learn.microsoft.com/en-us/azure/firewall/sql-fqdn-filtering)

## 5. Firewall, DNS and traffic matrix

Use explicit allow rules, followed by denies where Azure NSG defaults would otherwise allow VNet-wide or Internet traffic. Azure Firewall and NSGs are stateful. Keep host firewalls enabled. The table covers application or migration traffic, DNS, VPN and administration. Private workload subnets use explicit egress and have no default outbound access dependency.

| Source → destination | Protocol | Route and allowed scope |
|---|---|---|
| strongSwan public IPv4 ↔ VPN gateway public IPv4 | UDP 500, 4500 | Restrict the appliance NSG and host firewall to the assigned gateway `/32`. Use NAT-T for this Azure public-IP mapping. Verify negotiation and rekey after provisioning. |
| VM1 → source SQL VM2 | TCP 1433 | Direct within the on-premises VNet. Fixed SQL listener and Windows firewall rule restricted to VM1. |
| VM1 → VM4 private application | TCP 443 | Appliance → VPN → Azure Firewall → app spoke. Firewall network rule and destination NSG/host allow only VM1. Use HTTPS with a trusted lab certificate for the application name. |
| VM2 during import, and VM4 at runtime → Azure SQL | MSSQL/TCP 1433 | VM2 via VPN and VM4 via hub peering, both through Azure Firewall. MSSQL application rule scoped to the approved sources and the unique `<server>.database.windows.net`. Private endpoint NSG allows TCP 1433 from the firewall subnet only. Remove VM2 import access after the migration and rollback window. |
| VM2 → VM1 dnsmasq | UDP/TCP 53 | VM2 uses VM1 as its DNS server by NIC/guest configuration. VM1 uses its local dnsmasq, with Azure-provided DNS as upstream for general queries. |
| VM1 dnsmasq → resolver inbound VIP | UDP/TCP 53 | Conditionally forward `database.windows.net` via strongSwan and VPN Gateway directly to `10.24.16.132`. The linked hub zone provides the private endpoint record. |
| Azure app → Azure-provided DNS | UDP/TCP 53 | The app uses `168.63.129.16`. Its SQL lookup uses the app spoke's linked private zone. A ruleset link to the app spoke sends `p24.test.` lookups via the outbound endpoint. |
| Resolver outbound `10.24.16.144/28` → VM1 dnsmasq | UDP/TCP 53 | Through the hub gateway and VPN. Allow only the outbound subnet in the VM1 NSG and dnsmasq host firewall, in addition to VM2 and localhost. Answer `p24.test.` locally to avoid forwarding loops. |
| VM4 → approved external dependencies | TCP 443 and approved TCP 80 when required | Azure Firewall application allowlist for verified distro repositories, app packages and identity endpoints. Use a separately scoped rule for agent/monitor endpoints where required. Azure Firewall resolves the SQL FQDN in the hub DNS context. |
| On-prem VMs and VPN appliance → approved external dependencies | TCP 443 and explicitly required HTTP or activation ports | Allowlist on VM3 and/or within the guests. Scope agent results, repositories and Windows activation or update traffic after confirming exact requirements. Exempt tunnel traffic from the appliance SNAT rule. |
| VMs → Azure platform | TCP 80 and 32526 for WireServer, DNS or IMDS where used | Preserve platform access to `168.63.129.16` and local IMDS `169.254.169.254` where needed. Use RBAC-scoped Run Command for initial administration and validate its required outbound HTTPS path. Keep public SSH, RDP, app and SQL ingress closed. |

`records.p24.test` is the proposed shared app name. VM1 serves its A record, initially pointing to the source app and then to VM4 for cutover. Provision a trusted certificate or lab CA for that name and use a short TTL before cutover. Azure SQL connections always use the logical server FQDN with certificate validation enabled. Azure SQL public network access stays disabled. [Private Link SQL connection policy](https://learn.microsoft.com/en-us/azure/azure-sql/database/private-endpoint-overview) · [Private endpoint conditional forwarding](https://learn.microsoft.com/en-in/azure/private-link/private-endpoint-dns-integration) · [Azure platform address](https://learn.microsoft.com/en-us/azure/virtual-network/what-is-ip-address-168-63-129-16) · [Run Command prerequisites](https://learn.microsoft.com/en-us/azure/virtual-machines/windows/run-command)

## 6. Outstanding technical dependencies

| Dependency | Decision or evidence needed |
|---|---|
| VM images and disks | Keep `Standard_D2as_v6` for all four VMs and the approved image URNs. Confirm the exact x64 Gen2 version, OS size and Marketplace plan for each in West US 3, and inspect the SQL image's `dataDiskImages` before provisioning. Pin tested versions when implementation begins. The stated 32 GiB P4 and 128 GiB P10 apply if the exact images fit. Check Marketplace eligibility and any required plan terms through read-only checks first. |
| SQL VM data and log | `D2as_v6` has no local temporary disk and supports up to four remote data disks. Propose separate Premium SSD LRS disks for user data and transaction logs, using P4 as the costing placeholder for each. Store `tempdb` on persistent data storage for this small lab with a separate size limit, and reserve disk space for the local backup and BACPAC. Confirm image-provided disks before adding disks, set caching by role, verify filesystem headroom and benchmark import. Added disk count and size require approval. |
| VPN, capacity and policy | Confirm VpnGw1AZ generation, zone-redundant gateway public IP and current West US 3 availability for the exact SKU. Verify quota for three Standard IPv4s and check applicable Azure Policy, provider registration, and operator permissions for Compute, Network, SQL and Azure Monitor. The supplied 8/10 vCPU preflight leaves two vCPUs of headroom. SKU listings and quota leave subscription deployment eligibility unverified. |
| SQL PaaS | Microsoft lists 2 vCores and a 1,024 GB maximum for `BC_Gen5_2`, within which the requested 128 GB cap fits. Propose default local compute redundancy for the lab and evaluate LRS backup storage with a short approved PITR retention window. Confirm West US 3 subscription capability separately for compute zone redundancy and backup redundancy. Retain PAYG license-included, Proxy mode and TLS 1.2 minimum. Extra HA/DR features or backup retention need pricing and approval. |
| Access and monitoring | Choose the Microsoft Entra SQL administrator and migration principal, a managed identity on VM4 with narrowly scoped database access, least-privilege Run Command operators, and an approved synthetic dataset and Linux-compatible application package. Inventory package and activation endpoints before finalizing allowlists. Use one Log Analytics workspace and targeted Firewall, gateway and SQL diagnostic settings. Verify the available categories and data retention. VM guest telemetry would require the appropriate Azure Monitor Agent and data collection configuration if selected. |

The two read-only `az vm image show` checks stopped before contacting Azure because the CLI could not open or save `C:\Users\Hallm\.azure\azureProfile.json` in the sandbox. Image minimums, attached image disks, and Marketplace plan fields remain open. The regional preflight supplied in the brief is unchanged as the design input. [Marketplace image metadata](https://learn.microsoft.com/en-us/azure/virtual-machines/linux/cli-ps-findimage) · [Dasv6 disk limits](https://learn.microsoft.com/en-us/azure/virtual-machines/dasv6-dadsv6-series) · [SQL VM storage guidance](https://learn.microsoft.com/en-us/azure/azure-sql/virtual-machines/windows/performance-guidelines-best-practices-storage) · [SQL vCore limits](https://learn.microsoft.com/en-us/azure/azure-sql/database/resource-limits-vcore-single-databases) · [Local and zone redundancy](https://learn.microsoft.com/en-us/azure/azure-sql/database/high-availability-sla-local-zone-redundancy)

## 7. Migration, validation and rollback

Use an offline `SqlPackage` BACPAC export and import. Run it on VM2 from a secured local directory and import over the VPN and SQL private endpoint into the pre-created empty `BC_Gen5_2` database. This path uses the approved VM and avoids a separate migration or staging service. Use SQL Server Developer solely for this synthetic lab. Keep a native SQL Server backup for source recovery. [Migration methods and feature comparison](https://learn.microsoft.com/en-us/azure/azure-sql/database/features-comparison) · [Export requirements](https://learn.microsoft.com/en-us/azure/azure-sql/database/sql-database-export) · [Import requirements](https://learn.microsoft.com/en-us/sql/tools/sqlpackage/sqlpackage-import)

1. Inventory schema and server dependencies. Assess SQL Agent jobs, Windows/server logins, cross-database queries, linked servers, CLR, FILESTREAM, distributed transactions, collation, database compatibility, and feature-specific limits. Rehearse export so model errors surface early. Verify drivers support Azure SQL, encrypted connections, named database access and token renewal. Re-create required permissions and remap users. Keep the migration identity separate from the application's read-only identity.
2. Deploy the same app build to VM4 in a rehearsal, inject environment-specific settings securely, and keep job and write paths disabled during cutover. Freeze source writes and confirm there are no active writers before the final export, or export from a transactionally consistent copy. Time the export/import and confirm VM2 temporary file space and the target log throughput fit the lab window.
3. Verify per-table row counts, deterministic hashes over primary-key-ordered synthetic records, schema/constraints, key lookup queries and results, and application TLS and read-only permissions. Test VPN status and rekey, effective VM routes and SQL next hops, private DNS from both sides over UDP and TCP, firewall and gateway diagnostics, whether VM4 egress uses the firewall public IP, and whether disallowed public SQL access and unauthorised private clients fail. Collect evidence only after these tests run.
4. Switch `records.p24.test` to VM4 after checks pass. Use timed smoke tests and compare with the source baseline. If route, DNS, TLS, integrity, or application checks fail, restore the source DNS record and application path while the source database remains authoritative. Keep the target read-only during the rollback window. Any target-only writes would require a separate reconciliation before reverting service. Preserve the original backup until rollback and cleanup evidence is captured. [SQL migration assessment rules](https://learn.microsoft.com/en-us/data-migration/sql-server/database/assessment-rules)

## 8. Bill of materials and cost considerations

The planned inventory includes four VMs and OS disks, four NICs, four VNets, ten subnets, two bidirectional peering pairs, workload NSGs and route tables, three static Standard IPv4s, one VPN gateway, one Local Network Gateway and one VPN connection. It also includes Azure Firewall Premium, one DNS Private Resolver with two endpoints and a forwarding ruleset, one SQL logical server and Business Critical database, private endpoints for SQL, Key Vault and audit Blob, and one Log Analytics workspace. See the [resource inventory](resource-inventory.md) and [private access review](final-review-remediation.md) for dependencies and operator inputs.

The projection below uses the rounded rates from the brief. It assumes the quoted SQL compute rate is hardware-only and includes the separately quoted `2 × $0.38` licensing once. If the verified quote is license-included, use that full quote in place of both inputs. The Developer Edition VM has no SQL Server license charge. Price the Windows VM meter, disks, and compute separately. Azure SQL Business Critical charges for provisioned storage. Track the 30% log allowance as a sensitivity until the applicable storage meter is confirmed. Track PITR backup storage separately from database data/log allocation. [Azure SQL single database pricing](https://azure.microsoft.com/en-us/pricing/details/azure-sql-database/single/) · [vCore storage and backup model](https://learn.microsoft.com/en-us/azure/azure-sql/database/service-tiers-sql-database-vcore) · [SQL VM Developer pricing](https://learn.microsoft.com/en-gb/azure/azure-sql/virtual-machines/windows/pricing-guidance)

| Fixed provisioned or allocated meter | Rate from brief | Illustrative lifetime with 3 hours ready for use |
|---|---:|---:|
| Linux VMs × 3 | $0.09 each/hour | 3.50 h each |
| Windows VM × 1 | $0.18/hour | 3.50 h |
| SQL BC compute plus license assumption | $1.37/hour | 3.50 h |
| Firewall | $1.25/hour | 3.75 h |
| VPN gateway | $0.21/hour | 4.25 h |
| Resolver inbound and outbound endpoints | $180 each/month | 3.50 h each |
| DNS forwarding ruleset | $2.50/month | 3.50 h |
| Linux OS disks × 3 | $4.80 each/month | 3.50 h each |
| Windows OS disk | $17.92/month | 3.50 h |
| Proposed SQL data and log disks × 2 | $4.80 each/month | 3.50 h each |
| SQL provisioned storage | 128 × $0.25/month | 3.50 h |
| VPN gateway, firewall and appliance public IPs | $0.005 each/hour | 4.25 h, 3.75 h, 3.50 h respectively |
| Private endpoint | $0.01/hour | 3.50 h |
| Private DNS zone | $0.50/month | 3.50 h |

Using a 730-hour month to normalize monthly rates, the fixed subtotal is **$3.90/hour**, **$11.71 for three concurrent billed hours**, or **$2,849.57 for a continuous month**. The illustrative staggered schedule costs **$14.14 fixed**, leaving **$5.86** of the proposed $20 for consumption and further timing variance. It assumes gateway provisioning starts 45 minutes before the lab and deletion takes another 30 minutes after the lab. Other metered resources have 30–45 minutes combined provisioning and teardown allowances. Actual meter start and stop times and proration can differ. Forty-five minutes is a planning floor for gateway creation, so start slow dependencies first and delete each dependency as soon as its evidence and rollback window allow. The brief's $11.73 and $15.03 are independent preliminary estimates. [VPN gateway provisioning duration](https://learn.microsoft.com/en-us/azure/vpn-gateway/create-routebased-vpn-gateway-cli)

Consumption includes firewall processing, Private Link processed data, chargeable peering ingress and egress per leg, VPN or Internet transfer where billed, private DNS queries, Log Analytics ingestion and extended retention or export if enabled, and PITR storage over the included allowance. Map traffic meters to the actual linked VNets. Microsoft documents a peering exemption for firewall-to-private-endpoint traffic in this dedicated endpoint spoke pattern. Check whether the SQL storage meter requires any log allowance before adding it to cost. At the provisional storage rate, an extra 38.4 GB would be $9.60 per month if metered separately. Unrounded West US 3 prices remain unverified. The direct Retail Prices API request could not reach the server and the browser research tool could not open the filtered endpoint. [Azure Retail Prices API](https://learn.microsoft.com/en-us/rest/api/cost-management/retail-prices/azure-retail-prices) · [Private endpoint inspection and peering charges](https://learn.microsoft.com/en-us/azure/private-link/inspect-traffic-with-azure-firewall) · [Private Link pricing](https://azure.microsoft.com/en-us/pricing/details/private-link/)

For the final FinOps report, capture meter ID, unit, unrounded rate, resource ID, creation and stop/delete timestamps, projected units, and consumption assumptions. Reconcile against posted Azure cost details using `actual − estimate` and `100 × (actual − estimate) / estimate`. Report percentage as unavailable when the estimate is zero. Record confirmed causes backed by meter or timeline evidence separately from suspected causes. Actual cost fields remain pending billing data.

## Review decision

Approve the address plan, the firewall-inspected SQL and HTTPS paths, direct conditional DNS over the VPN, the offline BACPAC approach, and the proposed SQL VM disk layout before Terraform implementation. Deployment requires separate explicit authorization.

## Construction checkpoint

The workspace contains this architecture review. The preflight script and its raw results are absent, so the reported **BLOCK 0 / REVIEW 0** is a supplied summary. The checks behind it, their freshness, and deployment capacity remain unverified. The prior Azure CLI attempt was blocked by local profile permissions. There is no Git metadata for a history scan.

### Baseline for approval

| Segment | Subnets | Resources and purpose |
|---|---:|---|
| Simulated on-premises | 3 | Ubuntu app and dnsmasq, Windows Server 2022 with SQL Server 2022 Developer, and the Ubuntu strongSwan network appliance |
| Hub | 4 | VpnGw1AZ, Azure Firewall Premium, and dedicated inbound and outbound DNS Resolver endpoints |
| App spoke | 1 | Destination Ubuntu application VM |
| Data spoke | 2 | SQL private endpoint and a dedicated security subnet for mandatory audit Blob and Key Vault private endpoints |

The baseline has **four VMs**, three Ubuntu and one Windows, using `Standard_D2as_v6`. Azure SQL is a managed database. Keep the two hub-to-spoke peering pairs, gateway transit, dedicated subnet routes and NSGs, one SQL private DNS zone, one DNS forwarding ruleset and one Log Analytics workspace with targeted Azure Monitor diagnostics. The three public IPv4s serve the Azure VPN gateway, the strongSwan appliance for VPN and controlled bootstrap egress, and Azure Firewall for egress. The workload VMs have private NICs, and Azure SQL uses private access. In addition to the diagram and traffic matrix above, enforce resource-scoped operator access, use VM4's managed identity for database reads, and use a distinct temporary migration principal. [Azure Well-Architected security principles](https://learn.microsoft.com/en-us/azure/well-architected/security/principles)

Resolve image and Marketplace metadata before setting disk sizes or plan blocks. Review the two optional SQL data/log disks and sizing against the image and synthetic workload. Verify the project and connected address ranges, the approved gateway generation, the partner public IP scope, and DNS and routing behavior at runtime. Establish who will administer SQL, supply the certificate and approve the package/agent egress list. Define Log Analytics ingestion and query access before finalizing monitoring. The baseline uses service diagnostic settings. Private guest monitoring would require a separate review if it adds services. The VPN and private endpoint routing tests remain deployment acceptance checks.

### State and validation access

For local construction, use backend-disabled initialization and protect any Terraform state or saved plans with local access controls. Exclude them from the repository and CI artifacts. For a shared backend, evaluate an existing approved Azure Blob container with native lease locking, blob versioning, soft delete and a retention policy. Use Entra authentication, container-scoped `Storage Blob Data Contributor`, and private network access from operators. A future CI plan job would need both workload identity federation and a runner that can reach the backend's private endpoint. Static CI validation can run without Azure access. [Terraform Azure Blob backend](https://developer.hashicorp.com/terraform/language/backend/azurerm) · [Azure Blob versioning and soft delete](https://learn.microsoft.com/en-us/azure/storage/blobs/soft-delete-vs-versioning-options) · [Storage private endpoints](https://learn.microsoft.com/en-us/azure/storage/common/storage-private-endpoints)

Terraform `1.17.3`, Git and Azure CLI were found. Terraform version lookup reported access denied to `C:\Users\Hallm\AppData\Roaming\terraform.d`. The local shell is Windows PowerShell 5.1. PowerShell 7, Checkov, Gitleaks and Infracost were unavailable on PATH. Infracost cost jobs need an authorized pricing/API credential where required. A future Terraform plan needs explicit plan authorization, authenticated Azure access, registered providers, correct inputs and backend reachability if remote state is selected. Disable automatic provider registration in the Terraform configuration so a plan cannot register providers. Run the Git-history scan against a checkout with full history. The reported preflight counts do not attest to any of these gates.

Using the existing rounded rates and the same resource lifetime assumptions, fixed estimates for **3, 5, and 8 hours of usable lab time** are **$14.14**, **$21.94**, and **$33.65**, respectively. The 5- and 8-hour scenarios exceed the original $20 budget before variable usage. Azure retail meter reconciliation, Infracost coverage, and actual costs are pending. Record unsupported resources and meter them separately with a documented source.

### Construction and validation sequence after approval

1. Build the four VNets and ten subnets first, then add peerings, route tables and NSGs so each workload has an explicit network boundary and traffic path.
2. Add the VPN, firewall and DNS resolver to connect both sides and inspect application traffic. Add the four VMs, SQL private endpoint, identities and monitoring once the dependent network and SKU choices are settled.
3. Prepare the operating guides and GitHub Actions workflow. Run recursive formatting checks, backend-disabled initialization and validation, Checkov and Gitleaks filesystem and full-history scans when available. Keep CI focused on validation and cost estimation. Record every Checkov failure with its cause, impact, remediation, and compensating controls and trade-offs. Any accepted risk requires the user's explicit authorization.
4. Reconcile itemized Infracost and Azure retail pricing for 3, 5 and 8 hours. With separate authorization and prerequisites, generate and review a Terraform plan in a protected local location.
