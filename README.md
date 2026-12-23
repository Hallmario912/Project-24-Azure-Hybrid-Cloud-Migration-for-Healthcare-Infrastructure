# Project 24 | Azure hybrid healthcare lab

![Project 24 diagram showing the simulated on-premises site, Azure hub and spokes, and site-to-site and point-to-site VPNs](docs/architecture-banner.png)

Terraform configuration for a synthetic patient-record retrieval lab in West US 3. The simulated site connects to an Azure hub and two spokes through a site-to-site VPN. Application and SQL traffic use private paths and Azure Firewall inspection.

This is an infrastructure lab project. It contains no real patient data and makes no HIPAA compliance claim. Accepted Checkov findings are documented inline.

**Status:** Infrastructure deployed, partially validated, and fully torn down on December 22, 2026 (local time). Hybrid DNS remained unresolved; end-to-end application migration and cutover are not claimed as successful.

## Deployment journey and actual outcomes

The project began with a regional SKU, quota, marketplace image and cost preflight for West US 3. The design evolved to include Azure Firewall Premium, Azure DNS Private Resolver, private endpoints, customer-managed encryption and an Entra-authenticated point-to-site VPN for operator access. Terraform was deployed in stages rather than treating the entire environment as a single operation.

| Area | Observed outcome |
|---|---|
| Infrastructure recovery | Stage 1 recovery applied 11 additions and 42 changes, with no destructions. |
| Site-to-site VPN | Tunnel established; inbound and outbound traffic counters were observed. This did not establish end-to-end application connectivity. |
| Hybrid DNS | Private Resolver reported Connected, but query throughput was 0.0 QPS and laptop DNS queries timed out despite the expected route. Root cause was not established before teardown. |
| Private Key Vault | HTTPS reached the private endpoint and returned HTTP 401; a temporary local hosts entry enabled access. This was a workaround, not a DNS repair. |
| Azure SQL | Private DNS resolved the SQL endpoint and TCP 1433 connectivity was verified. This is network-layer evidence, not proof of a completed database migration. |
| Security | Firewall Premium with IDPS Deny, customer-managed SQL VM disk encryption, secure audit storage and five alerts were observed. Full runtime verification of all controls was not completed. |
| Migration and rollback | End-to-end data migration, application cutover and rollback rehearsal are not verified by the available runtime evidence. |

### Troubleshooting and lessons learned

The primary unresolved issue was hybrid name resolution. A healthy-looking resolver resource and correct client routing were insufficient to demonstrate working DNS. Testing HTTPS separately from DNS helped isolate the problem and enabled temporary private Key Vault access without opening public access. A future deployment should validate DNS query paths, forwarding configuration and UDP/TCP 53 reachability before dependent workload provisioning or migration acceptance.

### Controlled teardown and publication

Resources were destroyed in dependency-aware stages: encryption and audit dependencies, Key Vault, compute and database, network services, then remaining infrastructure. The final stage encountered HTTP 405 when Terraform attempted to delete the SQL Defender advanced threat protection child setting. After identifying the unsupported DELETE operation, the child was removed from Terraform state and a fresh destroy plan removed the SQL logical server and resource group.

- 183 direct Terraform destructions and one state removal accounted for all 184 tracked resource instances.
- Terraform state was empty; the resource group no longer existed in Azure CLI or the portal.
- Subscription inventory showed only the default Network Watcher resources; no paid Defender plans were enabled at the final check.
- Final billing reconciliation, manually created Entra application cleanup and soft-deleted resource review were not verified.
- Before publication, Terraform plan/state and actual variable files were excluded from Git; Gitleaks reported zero findings in the staged files. Image contents were not covered by that scan.

The supporting documents below retain earlier design and predeployment records; where they describe pending deployment or older configuration choices, this README records the later observed outcome. Cost scenarios in the FinOps document are estimates, not final billed charges.

## Deployment and validation evidence

Nine original lab captures from December 22, 2026, in chronological filename order. Individual screenshot contents and privacy have not been independently verified; the images supplement the written test outcomes rather than certify every acceptance gate.

### Capture 1 — 17:32:02

![Lab evidence capture 1](docs/screenshots/Screenshot%202026-12-22%20173202.png)

### Capture 2 — 17:32:51

![Lab evidence capture 2](docs/screenshots/Screenshot%202026-12-22%20173251.png)

### Capture 3 — 18:43:45

![Lab evidence capture 3](docs/screenshots/Screenshot%202026-12-22%20184345.png)

### Capture 4 — 18:46:45

![Lab evidence capture 4](docs/screenshots/Screenshot%202026-12-22%20184645.png)

### Capture 5 — 18:48:17

![Lab evidence capture 5](docs/screenshots/Screenshot%202026-12-22%20184817.png)

### Capture 6 — 18:50:42

![Lab evidence capture 6](docs/screenshots/Screenshot%202026-12-22%20185042.png)

### Capture 7 — 18:51:41

![Lab evidence capture 7](docs/screenshots/Screenshot%202026-12-22%20185141.png)

### Capture 8 — 18:52:22

![Lab evidence capture 8](docs/screenshots/Screenshot%202026-12-22%20185222.png)

### Capture 9 — 18:53:23

![Lab evidence capture 9](docs/screenshots/Screenshot%202026-12-22%20185323.png)

## Supporting documentation

| Document | Contents |
|---|---|
| [Architecture review](docs/architecture-review.md) | Diagram, addresses, traffic flows and design choices |
| [Final review remediation](docs/final-review-remediation.md) | Private Key Vault access options, audit egress and deployment inputs |
| [Laptop point-to-site VPN](docs/laptop-point-to-site.md) | Approved Terraform option, operator inputs and private vault verification |
| [Resource inventory](docs/resource-inventory.md) | Counts and resource purposes |
| [Implementation guide](docs/implementation-guide.md) | Local validation and authorized future setup |
| [Validation checklist](docs/validation-checklist.md) | Tool results and deployment acceptance gates |
| [Troubleshooting log](docs/troubleshooting-log.md) | Observed issues and dispositions |
| [FinOps](docs/finops.md) | Meter model, usage scenarios and reconciliation |
| [Migration and rollback](docs/rollback.md) | Offline import, validation, cutover and rollback |
| [Operational runbook](docs/operational-runbook.md) | Connectivity, DNS, SQL and cost triage |
| [Security risk register](docs/security-risk-register.md) | VM extension and VPN public-IP findings and compensating controls |
| [Cleanup](docs/cleanup.md) | Authorized cleanup and billing verification |
