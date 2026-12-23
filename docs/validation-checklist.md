# Validation checklist

## Actual runtime and publication gates

| Gate | Observed result |
|---|---|
| Terraform validation | Passed |
| P2S private Key Vault TCP 443 | Passed transport check; HTTP 401 observed |
| Hybrid DNS | Failed; resolver timeout and 0 QPS, root cause unresolved |
| S2S VPN | Established; bidirectional counters observed |
| End-to-end migration/cutover/rollback | Not verified |
| Complete security control acceptance | Not verified |
| Staged Gitleaks scan | Passed, zero findings |
| GitHub publication | Initial commit df961bf pushed to main |
| Teardown | Verified empty Terraform state and absent resource group |
| Final billing | Pending reconciliation |

### SQL private endpoint

From the Azure app VM, the TCP probe targeted `10.24.48.10:1433`. The capture ends at stdout before either CONNECTED or FAILED appears. **TCP connectivity remains unverified.**

![App VM started a TCP 1433 probe with no visible verdict](screenshots/sql-1433-probe.png)

The subsequent `getent hosts` check returned the SQL Private Link name and the expected address, `10.24.48.10`. **Name resolution passed on this VM.** The [laptop resolver check](troubleshooting-log.md#why-vault-access-worked-while-dns-failed) followed a separate path. SQL login and record retrieval still require their own tests.

![Azure app VM resolved the SQL hostname to 10.24.48.10](screenshots/sql-private-resolution.png)

## Predeployment checks

The predeployment table below is historical; scanner counts refer to the recorded checkpoint, not a new final scan.


| Predeployment gate | Result |
|---|---|
| `terraform fmt -recursive` and `terraform fmt -check -recursive -diff` | Passed |
| `terraform init -backend=false` | Passed with signed AzureRM 4.70.0 and generated provider lock file |
| `terraform validate` | Passed using the installed provider schema |
| Bash and PowerShell script syntax | Passed using Bash parser and PowerShell AST parser |
| Checkov 3.2.495, Terraform framework | After approved remediation, 117 passed, 13 failed, 0 skipped. Release gate remains open. See [current findings](approved-remediation-results.md). |
| Gitleaks 8.24.3 filesystem | Passed, no leaks reported |
| Gitleaks Git history | Blocked by absent Git metadata and history |
| Infracost breakdown | Blocked by unavailable CLI and pricing credential. The workflow has a manual estimate job. |
| Azure retail reconciliation | Public catalog retrieved. [FinOps](finops.md) records reconciled rates, usage assumptions and open meter questions. |
| Terraform plan and change review | Pending explicit authorization, correct inputs and Azure access |
| GitHub Actions execution | Workflow prepared locally, execution pending repository availability |

## Checkov findings requiring disposition

All results remain enforced. Counts refer to instances of each failed check. The four extension findings and one appliance public-IP finding have local compensating controls in the [security risk register](security-risk-register.md). Acceptance and runtime verification remain pending.

| Check / affected count | Why it failed and security impact | Recommended remediation and compensating controls |
|---|---|---|
| **CKV_AZURE_50 ×4**, Linux source, Linux destination, VPN appliance and Windows SQL VM | Extension operations remain available for the authorized guest setup path. A principal with extension or Run Command permissions can execute privileged guest code. | Use a verified private administration alternative if extensions are to be disabled. Until then, restrict privileged command/extension actions to designated operators, audit their use and limit agent egress. Disabling extensions before access is proven can prevent bootstrap or recovery. |
| **CKV_AZURE_93 ×1**, conditional source SQL data/log disk block | The proposed disks rely on platform-managed encryption and omit a disk encryption set with a customer-managed key. This limits independent key custody, revocation and rotation. | Use an approved existing West US 3 disk encryption set with the required permissions if available. Otherwise review scope and cost for a new set and key. Managed disks deny export/network access and the VM uses encryption at host. The disks remain optional until approved. |
| **CKV_AZURE_224 ×1**, Azure SQL target ledger | The target uses a normal Azure SQL database. The application lacks ledger-backed tamper evidence. | Assess workload and BACPAC compatibility, digest retention and requirement fit before choosing a ledger-enabled target. Narrow Entra grants, SQL audit events and validated source backups/data checks support accountability and recovery. |
| **CKV_AZURE_229 ×1**, Azure SQL zone redundancy | The approved lab baseline uses local compute redundancy. A zone failure can interrupt application/database access. | Verify West US 3 SKU support and meter impact, then authorize zone redundancy if required. Business Critical local HA, PITR and the retained source provide recovery options with different recovery characteristics. |
| **CKV_AZURE_220 ×1**, firewall IDPS in deny mode | Azure Firewall Standard excludes signature-based IDPS. Signature matches are therefore unavailable as a blocking control. | Approve a Premium redesign and price review if IDPS is required. Standard threat-intelligence deny, targeted firewall rules, NSGs and network/audit evidence reduce exposure within the approved scope. |
| **CKV_AZURE_119 ×1**, VPN appliance NIC | The site-to-site peer requires a public address. A public IP increases the exposure of that infrastructure NIC. | A separately approved external peer or equivalent architecture would remove the VM public IP. The current peer restricts inbound IKE to the gateway IP on UDP 500 and 4500 with NSG and guest rules. Application and SQL NICs are private. |
| **CKV2_AZURE_2 ×1**, SQL vulnerability assessment | The baseline omits the storage-backed VA configuration expected by this rule. Known database misconfigurations may go undetected. | Review an approved Defender for SQL VA configuration, any storage dependency, meter costs, and whether the express deployment satisfies policy. Apply controlled SQL patching, narrow permissions and audit review in the lab. |
| **CKV_AZURE_24 ×1**, 90-day SQL audit retention | Server auditing sends events to the approved 30-day Log Analytics workspace. The storage-policy retention this rule tests is absent. Investigations beyond 30 days may lack evidence. | Review an approved 90-day or longer retention destination and associated cost, then verify both retention and scanner evidence. Preserve any required sanitized test evidence using an approved retention process. |

## Later acceptance checks

- Obtain the preflight script and raw output or repeat the missing subscription-specific checks with authorized read-only access. Confirm the images, subnet/routing policy, SKU capabilities, public IP quotas and external dependency allowlists.
- Review the plan for resource count, exact SKUs, routes, private access, defaults, optional source disks and residual security findings. Verify the diagnostic categories and private query path.
- After authorized deployment, test VPN negotiation/rekey and fail-closed behavior, route precedence and source IP symmetry, SQL and HTTPS firewall logs, UDP/TCP DNS in both directions, and denial of public SQL and SSH/RDP.
- Rehearse import, record timing, compare schema and synthetic data integrity, validate least-privilege identities and test rollback. Use actual test evidence only.
