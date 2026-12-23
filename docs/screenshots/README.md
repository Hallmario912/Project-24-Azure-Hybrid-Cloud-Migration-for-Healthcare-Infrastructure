# Infrastructure evidence

[Project overview](../../README.md) · December 22, 2026

Open a capture for the original terminal output or follow its interpretation for the test scope and limitations.

| Local time | Capture | Interpretation |
|---|---|---|
| 17:32:02 | [Key Vault TCP 443 succeeded over P2S](p2s-vault-443.png) | [VPN diagnostics](../troubleshooting-log.md#why-vault-access-worked-while-dns-failed) |
| 17:32:51 | [Resolver TCP 53 failed over P2S](p2s-resolver-53.png) | [VPN diagnostics](../troubleshooting-log.md#why-vault-access-worked-while-dns-failed) |
| 18:43:45 | [strongSwan established IKEv2 and installed the IPsec tunnel](strongswan-ikev2.png) | [VPN diagnostics](../troubleshooting-log.md#what-the-tunnel-counters-established) |
| 18:46:45 | [IPsec counters show one inbound and eight outbound packets](strongswan-counters.png) | [VPN diagnostics](../troubleshooting-log.md#what-the-tunnel-counters-established) |
| 18:48:17 | [App VM started a TCP 1433 probe with no visible verdict](sql-1433-probe.png) | [SQL validation](../validation-checklist.md#sql-private-endpoint) |
| 18:50:42 | [Azure app VM resolved the SQL hostname to 10.24.48.10](sql-private-resolution.png) | [SQL validation](../validation-checklist.md#sql-private-endpoint) |
| 18:51:41 | [Premium firewall provisioned at 10.24.16.68](firewall-premium.png) | [Firewall deployment](../implementation-guide.md#hub-firewall-deployment) |
| 18:52:22 | [Premium firewall policy shows IDPS in Deny mode](firewall-idps-deny.png) | [Security controls](../security-risk-register.md#firewall-policy-and-disk-encryption) |
| 18:53:23 | [SQL data and log disks use customer-managed keys and OS disks use platform-managed keys](disk-encryption.png) | [Security controls](../security-risk-register.md#firewall-policy-and-disk-encryption) |
