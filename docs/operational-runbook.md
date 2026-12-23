# Operational runbook

## Runtime lessons from this deployment

A resolver showing Connected/Succeeded and an expected P2S route did not establish working DNS: queries timed out and the resolver metric showed 0 QPS. Test DNS separately from transport. Private Key Vault TCP 443 and HTTP 401 were observed; a temporary hosts entry was a scoped workaround, not a permanent DNS solution. Before another deployment, verify UDP and TCP DNS paths, effective rules, forwarding and query metrics before dependent provisioning. An established S2S tunnel with bidirectional counters does not prove workload connectivity. During teardown, review unsupported ARM child DELETE operations and verify parent deletion before declaring cleanup complete.


## Disk key and audit archive

Before an authorized CMK operation, confirm the runner can reach the vault privately by name, its identity matches the approved key operator, both the new key and planned expiry are valid, and the DES identity has wrap/unwrap on that key. Confirm the Azure Disk Storage trusted-service key path and allow time for propagation. Validate actual disk encryption and a rotation before using this configuration for recovery. Keep old versions enabled until every dependent disk and snapshot shows the new key. On key access failure inspect vault network policy, identity role and key health first. Restore access to the required version or recover the soft-deleted object before changing dependent disks.

Remove disks, attached dependencies and retained snapshots before removing the DES, then the key and vault. Recoverable vault/key tombstones persist for the purge-protection period. Full lab teardown removes active resources and must account for that recovery window. Never purge keys as a disk recovery step.

For audit validation, verify SQL identity writes, approved reader access via the Blob private endpoint, actual audit blob arrival, policy retention and retrieval. The storage service endpoint admits the trusted Azure services exception under a default-deny firewall; access keys and anonymous data access are disabled. Regular workspace queries and archive access require approved private paths. Audit blobs expire under the SQL policy and the append-blob lifecycle rule, with retention measured by the service. The lab archive is deletable during complete teardown, so 365 days of post-teardown evidence requires a separately retained destination or verified export before teardown and continued retention ownership. Seven-day Blob recovery is distinct from the 365-day audit lifetime.

Use after deployment authorization with the lab subscription and resource group confirmed. Work with synthetic records and redact identifiers and secrets from shared evidence.

| Symptom | Check in order |
|---|---|
| VPN disconnected | Compare both public peer addresses and allowed UDP ports, then inspect gateway IKE/tunnel logs and `swanctl --list-sas`. Verify the protected PSK matches without exposing it. Check the appliance route service and guest nftables rules. |
| DNS resolves Azure SQL publicly or not at all | Query the source dnsmasq and hub inbound VIP over UDP and TCP, then verify the SQL zone group and hub/app zone links. From VM4, check the app ruleset and `p24.test.` forwarding independently. |
| SQL or HTTPS connections fail | Check the specific source and destination, effective NSGs, VPN return routes, endpoint /32 UDR, and matching Azure Firewall verdict. For SQL, verify Proxy mode, original server FQDN, private IP and Entra authentication. |
| Bootstrap or Run Command times out | Verify agent readiness, WireServer and exact approved HTTPS egress, and check whether package sources use the approved protocol. Keep egress scoped to the verified dependency. |
| Unexpected spend | Identify resource lifetimes and meter IDs, flag continuous firewall, resolver, VPN and SQL charges, and compare them to the cleanup record. Use the approved cleanup procedure when authorized. |

Before changes, record the planned action, current configuration and reversal. Capture a sanitized outcome after each authorized check. See [infrastructure recovery](rollback.md) and [cleanup](cleanup.md).

## VPN recovery independent of the tunnel

Prepare console access while the appliance is known healthy. Use Azure-managed boot diagnostics and verify that subscription Serial Console is permitted. After authorized guest setup, provision a dedicated password-authenticated local recovery account using the approved protected administration channel. Prevent that account from authenticating over SSH with a guest SSH policy, and verify SSH syntax and effective settings before reloading. Keep the local password in the approved restricted vault or emergency custody process. The host input policy and subnet NSG provide no public administration path.

Assign the approved emergency group at the appliance scope and activate membership just in time. The console procedure needs VM write as well as connect and read/start rights, so isolate this group from routine extension and Run Command operators. If console discovery requires parent metadata, use an existing read-only resource-group grant. Prove console startup and login through the Azure control plane while the VPN is unavailable. Managed Run Command is a secondary channel if the agent and HTTPS return path are healthy. [Azure Serial Console prerequisites](https://learn.microsoft.com/en-us/azure/virtual-machines/linux/serial-console) · [Serial Console minimum Azure RBAC](https://learn.microsoft.com/en-us/troubleshoot/azure/virtual-machines/serial-console-enable-disable)

During a tunnel outage, use Serial Console to inspect the strongSwan journal and Security Associations, the `p24-vpn-routing` unit, XFRM interface and blackhole routes, and nftables counters. Compare the actual peer addresses with the approved gateway and appliance public IPv4s. Load the last known-good guest configuration using the authorized protected path. Keep forwarding off while validating the firewall and routes. Restore forwarding through the managed routing unit and confirm VPN state, hybrid DNS and allowed traffic. Confirm unauthorized administration remains closed, review the Azure Activity Log and rotate the emergency password if used.

## Reviewing VPN security events

Use the gateway resource ID rather than a broad workspace filter. The categories below retain connection negotiation and tunnel state events, including successful attempts and failures.

```kusto
AzureDiagnostics
| where _ResourceId =~ "<P24 VPN gateway resource ID>"
| where Category in ("IKEDiagnosticLog", "TunnelDiagnosticLog")
| project TimeGenerated, Category, OperationName, Message
| order by TimeGenerated desc
```

Review `TunnelDisconnected` against subsequent `TunnelConnected` events to identify failover, rekey, or a persistent outage. Inspect IKE messages for authentication/proposal failures and correlate time and peer with `journalctl -u strongswan`, `journalctl -k --grep=p24-ike`, and `nft list table inet p24_vpn`. Host logs are rate-limited and exclude traffic dropped upstream by the NSG. Validate threshold and message matching with live evidence before relying on the optional scheduled alert. [VPN diagnostic event reference](https://learn.microsoft.com/en-us/azure/vpn-gateway/troubleshoot-vpn-with-azure-diagnostics)
