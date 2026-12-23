# Implementation guide

## Actual execution record

Deployment proceeded in stages after regional preflight and local validation. Private Key Vault access over P2S was reachable on TCP 443, but the resolver inbound endpoint timed out. A temporary hosts entry allowed vault hostname access; HTTP 401 demonstrated endpoint reachability, not authorization. The S2S tunnel established with traffic counters, but DNS remained unresolved. End-to-end migration was not verified. The environment was then destroyed in dependency-aware stages. See [troubleshooting](troubleshooting-log.md), [validation](validation-checklist.md) and [cleanup](cleanup.md). The instructions below are a reproducible design/runbook, not evidence that every step completed.


### Hub firewall deployment

Azure CLI reported that `p24-afw-hub` provisioned successfully on the Premium tier. Its private address was `10.24.16.68`. Compare that address with the next hop in effective routes when checking whether traffic crosses the firewall. The [policy check](security-risk-register.md#firewall-policy-and-disk-encryption) records the inspection mode separately.

![Premium firewall provisioned at 10.24.16.68](screenshots/firewall-premium.png)

## Local validation

Use PowerShell 7, Terraform, Checkov, Gitleaks and Git. Infracost needs a pricing API credential. The commands below run without Azure sign-in.

```powershell
terraform fmt -recursive
terraform fmt -check -recursive -diff
terraform -chdir=infra init -backend=false -input=false
terraform -chdir=infra validate -no-color
checkov --directory infra --framework terraform --compact
gitleaks dir --redact .
gitleaks git --redact --log-opts=--all .
infracost breakdown --path infra --terraform-var-file (Resolve-Path infra/terraform.tfvars.example) --show-skipped
```

Use a full Git checkout for history scanning. Remediate findings at the source. The Checkov gate requires zero failures or explicit risk acceptance. Keep reports in restricted local storage. The GitHub Actions workflow uses read-only repository permissions and a manual cost job on the default branch.

## Inputs, state and future plan

Use the example variables as a template for an ignored local file. Verify exact image versions, minimum OS disk sizes, bundled SQL disks, Marketplace eligibility, gateway SKU and generation, quotas, Trusted Launch and encryption at host, SQL redundancy options and diagnostic categories. The user reported preflight totals of BLOCK 0 and REVIEW 0. The script and raw output are absent from this checkout.

Supply the Windows password and VPN PSK through an approved source and process-only Terraform inputs. The provider can include them in state and saved plans. Use restricted encrypted local storage and keep these files out of Git and CI artifacts. For shared state, use a separately approved Azure Blob backend with lease locking, versioning, soft delete, private endpoint access and scoped Entra blob permissions. Keep provider auto-registration disabled. After plan authorization, inspect the protected plan for four VMs, ten subnets, three public IPs, approved disk choices and any unexpected replacements. The audit CMK makes the private Key Vault and its data-plane path mandatory. Follow the [private connectivity sequence and input inventory](final-review-remediation.md) before applying the key resources. [Terraform AzureRM backend](https://developer.hashicorp.com/terraform/language/backend/azurerm)

## Order after separate deployment approval

For laptop-based provisioning, see [point-to-site setup](laptop-point-to-site.md). Establish and verify the VPN, private DNS and vault access before creating the vault keys.
For source storage, app TLS, identity prerequisites and the exact 1,000-patient migration rehearsal, see [the records workload guide](records-workload.md).

1. Establish network boundaries and confirm routes, peer scopes and security rules. Confirm the approved HTTPS APT sources and supply verified per-VM egress destinations for guest agents, Windows Update and app dependencies. VM4 has exact Ubuntu archive rules and VM2 has the two Azure Global KMS peers on TCP 1688. See the [egress matrix](final-review-remediation.md#software-and-agent-egress).
2. Install dnsmasq on VM1 from an approved source. Adopt the cloud-init file at `/etc/p24/dnsmasq.conf` as a dnsmasq drop-in, validate with `dnsmasq --test`, and verify VM1 and VM2 resolve the intended local and Azure names.
3. Install strongSwan with swanctl, nftables, and iproute2 on VM3. Use an approved guest administration channel and transfer the PSK securely to a root-only mode-600 file. Run `scripts/configure-vpn.sh` in the guest with the two public peer addresses, that file path, `migration-off`, and `--egress-json` pointing to the reviewed `vpn_guest_egress` Terraform output. Remove the temporary key file after verifying the protected persistent configuration. Check `swanctl --list-sas`. Managed Run Command protected parameters are an option once its agent HTTPS path and RBAC are verified.
4. On VM2, verify Developer edition and restrict the Windows Firewall SQL listener to VM1. Identify any approved extra disks by their confirmed unused LUNs and initialize only those empty disks. Size data, logs, tempdb and backup/export scratch space against the synthetic workload. On VM4, install the approved application build, trusted lab HTTPS certificate and SQL driver, and grant the VM identity read-only database access.
5. Check firewall, VPN, DNS and database diagnostics. The workspace disables public query and ingestion access. Verify an approved private monitoring path before using workspace queries as acceptance evidence. Use platform metrics and activity logs separately.
