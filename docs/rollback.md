# Infrastructure recovery and reversal

The infrastructure was deployed and subsequently destroyed. Hybrid DNS remained unresolved. The temporary hosts entry provided a workaround, not a DNS repair. See [runtime troubleshooting](troubleshooting-log.md) and [verified infrastructure teardown](cleanup.md).

For an authorized future infrastructure change, record the existing routes, DNS forwarding, firewall and NSG rules, and the planned reversal before applying. Review the Terraform plan and preserve sanitized evidence. If connectivity fails, isolate transport from name resolution, revert only the affected configuration through an approved change and retest. Use the [independent VPN recovery procedure](operational-runbook.md#vpn-recovery-independent-of-the-tunnel) when the tunnel itself is unavailable. Do not describe these recovery instructions as executed tests.
