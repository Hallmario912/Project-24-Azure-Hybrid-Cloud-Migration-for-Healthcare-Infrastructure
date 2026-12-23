# Troubleshooting log

## Runtime incidents — December 22, 2026

| Observation | Disposition |
|---|---|
| P2S client could reach private Key Vault TCP 443, but resolver inbound queries timed out | Resolver showed Connected/Succeeded and 0 QPS; temporary hosts mapping enabled vault access. HTTP 401 confirmed HTTP reachability, not authentication. DNS root cause unresolved. |
| S2S tunnel established with bidirectional traffic counters | Tunnel-level success only; DNS test failed and an HTTPS test returned connection refused. End-to-end workload path not established. |
| SQL Defender child DELETE returned HTTP 405 during final destroy | Removed unsupported child from Terraform state, generated fresh destroy plan, deleted parent SQL server and resource group; verified empty state and absent group. |
| Initial full-directory Gitleaks scan reported 355 findings | Scan scope included local files not intended for publication; staged-only scan reported zero findings. Full-directory findings were not individually classified. |

### Why vault access worked while DNS failed

The laptop used the same VPN interface and source address (`172.30.250.2`) for both checks. Connecting directly to the vault IP bypassed name resolution.

![Key Vault TCP 443 succeeded over P2S](screenshots/p2s-vault-443.png)

The next check targeted the resolver at `10.24.16.132`. TCP 53 failed. This probe did not test UDP 53 or send a DNS query. The temporary hosts entry bypassed the failing lookup and left the root cause open.

![Resolver TCP 53 failed over P2S](screenshots/p2s-resolver-53.png)

### What the tunnel counters established

On the simulated site, strongSwan reported an established IKEv2 session and an installed IPsec tunnel. The first sample showed one inbound and seven outbound packets.

![strongSwan established IKEv2 and installed the IPsec tunnel](screenshots/strongswan-ikev2.png)

The next sample showed eight outbound packets and one inbound. Only the outbound count increased between samples. These counters cannot identify which application generated the traffic.

![IPsec counters show one inbound and eight outbound packets](screenshots/strongswan-counters.png)

The [Azure app VM lookup](validation-checklist.md#sql-private-endpoint) succeeded from a different network path. To isolate the remaining failure on a repeat run, query the same hostname from the laptop and the VM, record the resolver each uses, and compare UDP and TCP responses before changing forwarding rules.

## Predeployment troubleshooting

| Observation | Disposition |
|---|---|
| Sandboxed Terraform initialization failed to connect to the provider registry with a socket permissions error. Terraform also reported that it could not read the user CLI configuration directory. | A scoped retry installed signed AzureRM 4.70.0 without initializing a backend. Format and validation succeeded. The sandbox-specific user CLI configuration warning remained. |
| The first Checkov scan reported 77 passed and 17 failed. | Resolver NSGs, explicit firewall threat-intelligence deny, SQL server auditing and separate private workload NICs resolved six findings. The second run reported 88 passed, 11 failed and 0 skipped. The sandbox blocked fetching external policy descriptions, and Checkov still ran its bundled rules. See the [findings](validation-checklist.md#checkov-findings-requiring-disposition). |
| The first Gitleaks download verification failed. | The retry verified the checksum using the official release checksum file saved to disk and completed the filesystem scan. |
| The initial retail query missed global Private Link and intra-region peering meters. | A targeted follow-up query returned the Global meters and the West US 3 SQL PITR LRS meter. The [FinOps report](finops.md) uses the applicable rates. |
| Git reported no repository in the workspace. The preflight script was also absent. | Git-history scanning and direct review of the reported preflight checks require the original repository and script or raw output. |
| Earlier Azure CLI image queries failed at local profile access before calling Azure. | The exact marketplace versions, minimum disks and image plan remain pre-plan inputs. No new authenticated Azure validity claim was made. |


