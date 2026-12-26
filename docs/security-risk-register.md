# Project 24 security risk register

## Post-deployment disposition

The S2S tunnel established with bidirectional counters, and private Key Vault HTTPS reachability was observed. These are partial connectivity results, not proof of all compensating controls. Firewall Premium/IDPS Deny and customer-managed encryption were part of the approved configuration; complete runtime control testing and explicit risk acceptance are not established. The five findings below retain PENDING acceptance. No paid Defender plans were returned after teardown. The final staged Git scan found zero leaks; screenshots were not covered by that scan.


### Firewall policy and disk encryption

The deployed Premium policy reported **IDPS Deny** and a successful provisioning state. Confirming enforcement would require a matching traffic event and a deny log.

![Premium firewall policy shows IDPS in Deny mode](screenshots/firewall-idps-deny.png)

The disk inventory distinguishes the SQL data and log disks from the four OS disks. Only the two SQL workload disks reported customer-managed keys. The OS disks reported platform-managed keys. This inventory does not establish key rotation or recovery behavior.

![SQL data and log disks use customer-managed keys and OS disks use platform-managed keys](screenshots/disk-encryption.png)

### Checkov findings

Scope covers five Checkov findings. Controls are implemented as local Terraform and guest configuration. Runtime verification and acceptance remain pending.

| Checkov rule | Affected resource | Finding | Business and technical justification | Compensating controls | Residual risk | Verification | Acceptance |
|---|---|---|---|---|---|---|---|
| CKV_AZURE_50 | VM1 source Ubuntu app/dnsmasq | VM extension operations enabled | Keep automatic platform patching and guest setup, DNS configuration and recovery access | Separate extension and Run Command role definitions, approved VM-scoped groups, Activity Log alerts, managed boot diagnostics | A privileged operator or inherited role can execute as root and affect source DNS or workload. | Check effective RBAC and patch mode; review extension and Run Command Activity Log events; exercise approved private recovery. | **PENDING** |
| CKV_AZURE_50 | VM2 Windows SQL Developer | VM extension operations enabled | Keep SQL guest administration and recovery. Windows Update applies OS security updates under `AutomaticByOS`. | Same separate VM-scoped roles and alerts, managed boot diagnostics and documented SAC recovery prerequisites | A privileged operator or inherited role can execute as SYSTEM, affect SQL or alter guest configuration. | Verify Windows Update policy and patch retrieval plus authorized SQL/guest recovery. Confirm an unauthorized principal lacks extension and Run Command rights. | **PENDING** |
| CKV_AZURE_50 | VM3 strongSwan appliance | VM extension operations enabled | Keep platform patching and an authorized guest path for VPN setup, PSK operations and recovery | Separate routine roles; dedicated emergency console role assigned only on the appliance; managed boot diagnostics; operation alerts | An overprivileged principal can execute as root or change tunnel/routing rules. Emergency recovery also needs sensitive VM write permission. | Review effective rights and Activity Log events; rehearse Serial Console recovery with the tunnel unavailable; confirm approved console membership and credential access. | **PENDING** |
| CKV_AZURE_50 | VM4 destination Ubuntu app | VM extension operations enabled | Keep automatic platform patching, guest administration and recovery | Separate VM-scoped roles, Activity Log alerts, managed boot diagnostics, least-privilege VM identity | Root guest execution can read local process data or use the VM's identity within its assigned permissions. | Check role scopes, patch mode, extension and Run Command logs and VM identity permissions. Exercise approved recovery. | **PENDING** |
| CKV_AZURE_119 | VM3 appliance public NIC | Public IPv4 on network interface | Azure S2S requires a reachable peer for this strongSwan topology. Only the appliance terminates public IKE. | Exact gateway IP at NSG and host layers, UDP 500/4500 only, default-drop host input and forwarding, protected PSK, XFRM routes backed by blackholes, gateway and host monitoring, independent Serial Console recovery | An authorized peer can be compromised; packet flooding and appliance software failures remain possible. NSG-dropped packets do not reach the host journal. | Verify NSG and guest rules, zero public admin ports, successful approved IKE, failed off-peer ingress, and no cleartext forwarding after an authorized tunnel loss test. Verify failure records and recover through Serial Console. | **PENDING** |

## Read-only privileged access survey

The active Azure subscription returned two visible assignments on December 21, 2026. The P24 resource group did not exist, so there were no lab VM scopes to inspect. The example tfvars contains a subscription placeholder. Repeat the survey against the intended deployment subscription and the actual VM scopes when they exist. The [inventory script](../scripts/Get-PrivilegedAccess.ps1) produces a redacted report in `validation-output/` when an output path is supplied.

| Visible role | Scope | Effective relevance to future P24 resources |
|---|---|---|
| Owner · one user assignment | Direct at subscription | Inherits down to the resource group and VMs. Allows extension writes/deletes, both Run Command types, VM writes, console and access grants. |
| User Access Administrator · one user assignment | Inherited from tenant root | Can grant roles that confer privileged guest operation rights. The observed role definition did not grant the listed Compute actions directly. |

Custom role assignments are additive. Existing broad grants, group membership, conditional access, role assignment conditions, deny assignments and PIM eligibility require separate effective-access review. Keep broad recovery privileges out of routine operator groups. Inventory and disposition of inherited privileges belongs with the subscription or tenant owner. Neither existing assignment was changed.

## Configuration and verification gates

- Populate `vm_operator_groups` with approved Entra group object IDs per VM and task. The default is empty. Use the extension role for extension lifecycle only and the Run Command role for action and managed execution. Platform patch agents operate under the existing platform configuration. The break-glass group is separate and should use just-in-time membership with auditable activation. The inventory script checks direct and inherited grants for the relevant action names without exporting identities.
- The three Ubuntu VMs use `AutomaticByPlatform`. The Windows SQL VM uses `AutomaticByOS` with Windows Automatic Updates enabled. Review actual patch compliance and update endpoint reachability separately from extension alerts.
- Activity Log alerts record successful extension writes, deletes and Run Command operations. Extension installation and modification share the provider's write operation. Use the underlying Activity Log to inspect caller, target, correlation ID, failures and detailed status. The approved local configuration connects those alerts to the lab email action group. Verify delivery after authorization.
- VPN gateway IKE and tunnel categories are mandatory in the Terraform collection. Host counters and journal entries complement the gateway record. The prepared VPN failure alert defaults off until the private workspace query path and diagnostic data are verified and the alert cost is approved. Review events manually in the meantime. Built-in diagnostics have ingestion costs, and the scheduled alert has evaluation costs when enabled.
- Before any future deployment requiring guest recovery, establish and exercise the [independent recovery procedure](operational-runbook.md#vpn-recovery-independent-of-the-tunnel). Managed boot diagnostics is configured. Guest console credentials, emergency membership, actual Serial Console reachability, and successful recovery are acceptance tests.

## Local verification

The later approved six-remediation change preserves every **PENDING** acceptance above. See [approved remediation results](approved-remediation-results.md) for the current scanner run. The local verification below records the compensating-controls baseline.

Recursive Terraform formatting and formatting check, Terraform validation with AzureRM 4.70.0, Bash syntax and PowerShell parsing passed. Checkov 3.2.495 reported **91 passed, 11 failed and 0 skipped**. The targeted five findings continue to match the retained extension operations and VPN public IP. The bundled Checkov rules ran even though the sandbox blocked retrieval of external guidance links. The local report is in `validation-output/checkov-compensating-controls.txt/results_cli.txt`.
