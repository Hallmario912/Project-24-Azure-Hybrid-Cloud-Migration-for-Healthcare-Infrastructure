# Migration and rollback

## Actual migration disposition

The infrastructure was deployed and subsequently destroyed. Hybrid DNS remained unresolved, so end-to-end migration acceptance, application cutover, data integrity comparison and migration rollback are not verified. The procedure below is the planned rehearsal, not an executed result. SQL network reachability alone is not evidence of a successful import. Infrastructure teardown is separately documented in [cleanup](cleanup.md).


Use a synthetic database and the approved app build. Assess Azure SQL compatibility, especially SQL Agent, Windows logins, cross-database queries, linked servers, CLR, FILESTREAM, transactions and collation.

1. Keep the source authoritative. Record the original DNS target and TTL, app version, counts and retrieval results. Take and verify a native source backup. Keep backups and exports in restricted local storage.
2. Stage VM4 read-only. Enable the temporary VM2 import path in the authorized infrastructure change and on the appliance. Freeze source writes or use a transactionally consistent copy. Use SqlPackage to export a local BACPAC and import it to the empty target using the private SQL hostname and a temporary Entra migration principal.
3. Compare schema, constraints, per-table counts, deterministic hashes and representative retrieval queries. Verify TLS and read-only access. Switch `records.p24.test` to VM4 only after the checks pass.
4. To roll back, restore the original DNS record and app path, allow the DNS TTL to expire and rerun source smoke tests. Reconcile any target-only writes before reverting if writes were separately enabled.
5. Close the temporary import path on the appliance and in Terraform, revoke migration privileges, and handle the native backup and export under the lab retention decision.
