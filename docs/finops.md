# FinOps | West US 3

## Post-deployment reconciliation — December 23, 2026

Source: Azure Cost Management export supplied December 23, 2026, filtered to the Project 24 resource group. All supplied USD cost rows are included, including zero-cost meters. This is posted usage to date, not a final invoice.

| Reconciliation item | Result |
|---|---|
| Reported actual cost | **$11.54** |
| Approved lab budget | $20.00 |
| Budget variance (actual minus budget) | **−$8.46 (−42.30%)** |
| Final approved 3-hour forecast | $16.24 |
| Forecast variance (actual minus forecast) | −$4.70 (−28.94%) |
| Active lab infrastructure after teardown | None identified; Terraform state empty and lab resource group absent |
| Paid Defender plans after teardown | None returned by subscription pricing check |
| Expected ongoing active lab infrastructure cost | $0.00/hour based on observed inventory; not a billing guarantee |

### Reported cost by service

| Service | USD |
|---|---:|
| Azure Firewall Premium | 5.612347107 |
| Azure SQL Database Business Critical | 2.829567957 |
| Azure DNS (resolver, ruleset and private zones) | 1.467834236 |
| Virtual Machines (four) | 0.825803164 |
| VPN Gateway (VpnGw1AZ) | 0.593191667 |
| Virtual Network (Private Link, public IPs and peering) | 0.123547302 |
| Storage (managed disks and audit storage) | 0.087352492 |
| Key Vault | 0.000267000 |
| Bandwidth | 0.000000018 |
| **Total (rounded to cents)** | **11.54** |

Firewall deployment and processing were the largest cost drivers. SQL licensing, compute and storage totaled $2.83. The two DNS resolver endpoints and forwarding ruleset totaled $1.46 before private DNS zone charges. SQL Developer licensing, Defender for SQL trial, Premium IDPS deployment meter and Log Analytics ingestion showed zero charges in this export.

The reported total is below the budget and the final approved 3-hour forecast, but actual usable time and individual resource lifetimes are not established by this export. The earlier $16.26 / $25.21 / $38.65 forecasts and $3,269.10/month scenario are retained below as historical estimates, not additive charges. The final approved E4 configuration supersedes those forecasts ($16.24 / $25.18 / $38.61 and $3,265.76/month).

Final invoice reconciliation remains pending: delayed charges, retained recovery objects, unrelated subscription commitments, usage quantities and resource start/stop timestamps are not verified. Do not equate usable lab time with billable lifetime or infer variance causes without supporting evidence. See [cleanup](cleanup.md).

## Final approved configuration

The two 32 GiB source SQL disks use E4 Standard SSD LRS. West US 3 retail returned **$2.40/disk-month** (meter `1162c2fb-07b6-56a9-a9f1-24adb134085a`) and **$0.002/10,000 billable transactions** (meter `ce957933-8287-4f8b-83ee-53a5cbe056d9`). The **$0.26 E4 additional-mount meter** applies to additional mounts of shared disks. These two disks are each attached to one VM. The estimate models 10,000 total billed transactions per usable hour across both disks, plus the existing 30-minute disk lifetime allowance. The existing Key Vault and DES operations allowance is already included in the comparison forecast. [Azure Retail Prices API](https://learn.microsoft.com/en-us/rest/api/cost-management/retail-prices/azure-retail-prices) · [Managed Disks pricing](https://azure.microsoft.com/en-us/pricing/details/managed-disks/)

The one email action group has no modeled fixed charge. Azure Monitor includes 1,000 email notifications per month and has no Activity Log rule charge. The separate scheduled VPN log alert is still deferred. App preview and self-signed certificates add no Azure fees. Windows OS and SQL Developer licensing assumptions are unchanged. [Azure Monitor pricing](https://azure.microsoft.com/en-us/pricing/details/monitor/)

| Usable time | E4 disks incl. modeled operations | Change vs. previous P4 forecast | Revised lab estimate | Remaining from $20 |
|---:|---:|---:|---:|---:|
| 3 h | $0.03 | −$0.02 | **$16.24** | **$3.76** |
| 5 h | $0.05 | −$0.03 | **$25.18** | −$5.18 |
| 8 h | $0.07 | −$0.04 | **$38.61** | −$18.61 |
| 730 h | $6.26 | −$3.34 | **$3,265.76** | −$3,245.76 |

At the modeled workload the two E4s cost about $0.0086 per billed hour when provisioned and actively processing transactions. Of that, $0.0066/hour is fixed provisioned disk cost. The 3-hour window is the only modeled window within $20. Metering and setup duration can vary, and any retained disks, snapshots or logs can continue billing. The totals do not include additional authentication infrastructure or any new update mirror.

## Second remediation phase increment

West US 3 Hot Blob ZRS retail is **$0.023/GB-month** and **$0.0625/10,000 writes**, compared with **$0.0184/GB-month** and **$0.05/10,000 writes** for LRS. At the prior 12 GB steady-state and 10,000 monthly writes, ZRS adds **$0.0677/month**. Budget another **$0.015/month** for 1,000 incremental advanced Key Vault operations at the previous catalog rate. Combined increment is about **$0.08/month**, bringing the same modeled continuous scenario to **$3,269.10/month**. The existing vault and private endpoint are reused. The prior estimate already included these services. When the optional disks are omitted, baseline the vault and endpoint as audit dependencies instead. [Azure Retail Prices API](https://learn.microsoft.com/en-us/rest/api/cost-management/retail-prices/azure-retail-prices)

Under the prior short-lab assumptions of 100 writes, 100 additional key operations and 0.002 GB stored per usable hour, the increment is under **$0.01** for each of the three scenarios. Updated rounded totals are **$16.26 for 3 hours**, **$25.21 for 5 hours** and **$38.65 for 8 hours**. These estimates exclude subscription-specific discounts, actual key usage and actual retained volume.

## Approved remediation forecast

The tables below this section preserve the previous Standard-firewall baseline. The updated forecast includes the approved optional CMK disks and their associated vault. USD retail assumptions are from the existing catalog reconciliation and [remediation feasibility assessment](checkov-remediation-feasibility.md).

| Incremental component | Rate or assumption | Monthly increase |
|---|---|---:|
| Premium firewall | $1.75/hour vs $1.25; $0.016/GB processing unchanged | $365.00 |
| Premium IDPS diagnostics | Extra 0.002 billable GB per usable hour at $2.30/GB | $3.36 |
| Vault and Blob private endpoints | Two × $0.01/hour; first-tier processing $0.01/GB in each direction, negligible runner traffic assumed | $14.60 |
| Vault and Blob DNS zones | Two × $0.50/month; query usage separately metered | $1.00 |
| Key Vault and DES | No separate DES fee identified; model $0.15/10,000 advanced key operations, 1,000 per month | $0.02 |
| Server-scoped SQL Defender | Approximately $15/month, subject to subscription offer | $15.00 |
| Audit Blob archive | 12 GB steady-state at $0.0184/GB-month, 10,000 writes at $0.05; retrieval, soft-delete overlap and egress vary | $0.27 |
| SQL zone redundancy | Included in Business Critical | $0.00 |

| Usable time | Previous estimate | Increment | Revised estimate |
|---|---:|---:|---:|
| 3 h | $14.22 | $2.04 | **$16.26** |
| 5 h | $22.08 | $3.13 | **$25.21** |
| 8 h | $33.87 | $4.77 | **$38.64** |
| 730 h continuous | $2,869.77 | $399.24 | **$3,269.01** |

Short-window totals keep the prior firewall setup/teardown allowance of 45 minutes and assume 30 minutes of extra lifetime for the other new fixed meters. They add 100 advanced vault operations, 100 audit writes, and 0.002 GB of one-time audit storage per usable hour, estimated for its initial month. A retained archive can continue billing after the lab ends. Existing SQL audit ingestion was already modeled in the baseline. No extra capacity units, optional alerts, hosted runners or archival export are assumed. The Key Vault endpoint and DNS zone are required by audit CMK even if the optional SQL disks are deferred. The DNS estimate includes both resolver endpoints at $180/month each and the forwarding ruleset at $2.50/month ($362.50/month together). These figures are estimates, not billing data.

**Basis:** USD public consumption rates from the Azure Retail Prices API retrieved December 21, 2026. West US 3 meters take precedence, with Global meters for SQL licensing, Azure DNS, intra-region peering and Private Link. A 730-hour month normalizes monthly figures. Actual usage and subscription charges were unavailable at the time of this historical forecast. Keep discounts, taxes and invoice adjustments separate. [Azure Retail Prices API](https://learn.microsoft.com/en-us/rest/api/cost-management/retail-prices/azure-retail-prices)

## Fixed costs

| Meter | Quantity and retail rate | USD/hour | USD/month | Metered lifetime vs. usable window |
|---|---|---:|---:|---:|
| Linux D2as v6 compute | 3 × $0.0908/hour | 0.272400 | 198.8520 | +0.50 h each |
| Windows D2as v6 compute incl. Windows | 1 × $0.183/hour | 0.183000 | 133.5900 | +0.50 h |
| SQL Developer license | 1 × $0 | 0 | 0 | Same as Windows VM |
| Business Critical Gen5 compute | 2-vCore SKU at $0.60887/hour | 0.608870 | 444.4751 | +0.50 h |
| Business Critical license | 2 × $0.375/vCore-hour | 0.750000 | 547.5000 | +0.50 h |
| Firewall Standard deployment | 1 × $1.25/hour | 1.250000 | 912.5000 | +0.75 h |
| VpnGw1AZ | 1 × $0.21/hour | 0.210000 | 153.3000 | +1.25 h |
| DNS Resolver inbound | 1 × $180/month | 0.246575 | 180.0000 | +0.50 h |
| DNS Resolver outbound | 1 × $180/month | 0.246575 | 180.0000 | +0.50 h |
| DNS forwarding ruleset | 1 × $2.50/month | 0.003425 | 2.5000 | +0.50 h |
| Premium SSD P4 OS | 3 × $4.8001/month | 0.019726 | 14.4003 | +0.50 h each |
| Premium SSD P10 OS | 1 × $17.92/month | 0.024548 | 17.9200 | +0.50 h |
| Proposed VM2 P4 data/log disks | 2 × $4.8001/month | 0.013151 | 9.6002 | +0.50 h each |
| SQL provisioned data | 128 GB × $0.25/GB-month | 0.043836 | 32.0000 | +0.50 h |
| VPN, firewall and appliance IPv4 | 3 × $0.005/hour | 0.015000 | 10.9500 | +1.25, +0.75, +0.50 h |
| Standard private endpoint | 1 × $0.01/hour | 0.010000 | 7.3000 | +0.50 h |
| SQL private DNS zone | 1 × $0.50/month | 0.000685 | 0.5000 | +0.50 h |
| Log Analytics PAYG fixed | Workspace plus usage below | 0 | 0 | Workspace lifetime tracked |
| **Fixed subtotal** | Includes two proposed SQL disks | **3.897791** | **2,845.3876** | |

The 2-vCore compute SKU and per-vCore software fee are distinct. The API returned the same compute meter twice, so the estimate uses it once. Compute meter `3e94839b-c98a-5fb8-b3b9-008921c9ffe7`, license meter `e9889554-fb00-4e00-bb08-21788c9d0dc8`, storage meter `dc542354-66ff-521d-9ac2-2c93942a1704`. The default Terraform configuration defers the two extra disks. Removing them from the estimate reduces the full-month total by $9.6002 and the three-hour scenario by about $0.05. The brief's 30% SQL log allowance remains a sensitivity. If separately metered at the data-storage rate it would add $9.60/month. Backup storage uses separate meters. [Azure SQL pricing](https://azure.microsoft.com/en-us/pricing/details/azure-sql-database/single/) · [SQL Developer VM pricing](https://learn.microsoft.com/en-us/azure/azure-sql/virtual-machines/windows/pricing-guidance)

## Consumption and timing

| Meter | Used in sample scenario | Retail pricing basis |
|---|---:|---|
| Firewall Standard data processed | 0.25 GB/usable hour | $0.016/GB |
| Private Link processing | 0.10 total GB/usable hour | $0.01/GB each direction, first tier |
| Local peering | 0.25 GB/usable hour on a chargeable transfer | $0.01/GB at each side; avoid counting the documented dedicated endpoint leg exemption |
| Private DNS queries | 1,000/usable hour | $0.40/million |
| Analytics Logs ingestion | 0.01 billable GB/usable hour | $2.30/GB, without assuming free-tier credit |
| PITR LRS above included quota | 0 GB example | $0.10/GB-month |
| Internet/VPN egress above any tier allowance | 0 GB example | Catalog tiers depend on routing preference and aggregate usage |
| Extended log retention or export | 0 GB example | $0.10/GB-month for Analytics Logs retention, $0.10/GB export if enabled |
| Firewall capacity unit or SQL storage IO line items | No quantities assigned | Catalog also lists $0.07/unit-hour and $0.20/million operations. Confirm meter applicability and usage before billing forecast. |

Illustrative consumption is $0.0334 per usable hour. The scenario bills each asset for its window plus its setup and teardown allowance. The gateway assumption is 45 minutes before use and 30 minutes after use. All allowances are estimates and can be exceeded. [VPN provisioning duration](https://learn.microsoft.com/en-us/azure/vpn-gateway/create-routebased-vpn-gateway-cli) · [Private Link pricing](https://azure.microsoft.com/en-us/pricing/details/private-link/) · [Dedicated endpoint peering exemption](https://learn.microsoft.com/en-us/azure/private-link/inspect-traffic-with-azure-firewall)

| Usable time | Fixed incl. timing | Sample usage | Estimated total | Remaining from $20 |
|---|---:|---:|---:|---:|
| 3 h | $14.12 | $0.10 | **$14.22** | $5.78 |
| 5 h | $21.91 | $0.17 | **$22.08** | −$2.08 |
| 8 h | $33.61 | $0.27 | **$33.87** | −$13.87 |
| 730 h continuously | $2,845.39 | $24.38 | **$2,869.77** | Not applicable |

Totals use unrounded values, so displayed rounded components may differ by one cent. Compared with the rounded-rate construction checkpoint, fixed forecasts changed by approximately −$0.02, −$0.03 and −$0.05 for 3, 5 and 8 hours. Changes confirmed in the retail catalog include Linux $0.0908 vs. $0.09, Windows $0.183 vs. $0.18, SQL compute $0.60887 vs. $0.61, SQL licensing $0.375 vs. $0.38 per vCore, and firewall processing $0.016 vs. $0.02 per GB.

## Infracost and billing reconciliation

The local Infracost CLI and pricing credential were unavailable. CI has an authorized default-branch manual estimation job. Capture its `--show-skipped` results to determine which resources are actually unsupported. The table supplies independent coverage for potential gaps including resolver endpoints and ruleset, Private Link processing, peering, firewall processing, SQL license and backup meters, Log Analytics ingestion, and retention. Apply an independent line only when the eventual report lacks the meter, and avoid counting it twice.

For final invoice reconciliation, capture one row per resource ID and meter ID with owner, provisioned/start/stop timestamps, planned units, actual units, estimate, actual cost, and evidence. Compute dollar variance as actual minus estimate and percentage as variance divided by estimate. Mark percentage unavailable for a zero estimate. Separate confirmed causes backed by an invoice meter or timeline from suspected causes. [Infracost usage and pricing API](https://www.infracost.io/docs/integrations/infracost_api/)
