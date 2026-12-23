# Project 24 | Azure hybrid healthcare lab

![Project 24 diagram showing the simulated on-premises site, Azure hub and spokes, and site-to-site and point-to-site VPNs](docs/architecture-banner.png)

Terraform configuration for a synthetic patient-record retrieval lab in West US 3. The simulated site connects to an Azure hub and two spokes through a site-to-site VPN. Application and SQL traffic use private paths and Azure Firewall inspection.

This is an infrastructure lab project. It contains no real patient data and makes no HIPAA compliance claim. Accepted Checkov findings are documented inline.

**Status:** Local construction and validation. The validation checklist identifies completed checks and open gates.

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
