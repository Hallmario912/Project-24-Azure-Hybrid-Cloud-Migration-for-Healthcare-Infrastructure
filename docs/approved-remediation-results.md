# Approved security remediation results

## Second phase results

**Current:** 121 passed, 11 failed, 0 skipped. The first-phase results below remain the comparison baseline. CKV_AZURE_59 (storage public access), CKV2_AZURE_1 (audit-storage CMK) and CKV2_AZURE_32 (vault private endpoint recognition) cleared. The separate audit key introduced a second instance of CKV_AZURE_112. See [phase two details](security-remediation-phase2.md).

## Checkov comparison

| Run | Passed | Failed | Skipped |
|---|---:|---:|---:|
| Compensating-controls baseline | 91 | 11 | 0 |
| Approved remediation, Checkov 3.2.495 | 117 | 13 | 0 |

**Remediated in Checkov:** CKV_AZURE_93 (source SQL data/log disks reference a DES), CKV_AZURE_229 (zone-redundant SQL), CKV_AZURE_220 (Premium IDPS Deny), and CKV_AZURE_24 (365-day SQL Blob audit policy).

**Existing failures remaining:** CKV_AZURE_50 ×4 and CKV_AZURE_119 ×1 retain their [PENDING compensating controls](security-risk-register.md). CKV_AZURE_224 remains because Ledger compatibility is unverified. CKV2_AZURE_2 remains because the pinned rule matches the legacy alert-policy resource rather than server-scoped Defender plus Express VA. AzAPI 2.8.0 uses the stable ARM children and provider validation passed. Validate subscription support and scan operation after separate authorization. [Express VA ARM reference](https://learn.microsoft.com/en-us/azure/templates/microsoft.sql/2023-08-01/servers/sqlvulnerabilityassessments)

| New failure | What it means and decision |
|---|---|
| CKV_AZURE_59 | Audit storage enables the public service endpoint in selected-network mode with a default-deny firewall and AzureServices bypass for the SQL audit writer. Entra identity, disabled access keys, and a private Blob reader endpoint limit exposure. Verify the service write path and confirm whether this exception is acceptable. |
| CKV_AZURE_33 | Queue service diagnostics are absent. The design uses Blob auditing and no queues. Keep this scanner scope mismatch open. |
| CKV_AZURE_206 | Audit storage is LRS. Zone or geo resilience for archived records would require a separately reviewed replication choice and price. |
| CKV_AZURE_112 | The approved disk CMK is Standard software RSA. HSM-backed custody would change the tier and cost. |
| CKV2_AZURE_32 | Vault public access is disabled and a private endpoint directly references its resource ID. The pinned scan still reports the conditional vault. Verify the actual private connection and DNS when authorized. |
| CKV2_AZURE_1 | The audit archive uses Azure service-managed encryption. The approved CMK scope covers source SQL VM disks; extending CMK to the archive adds custody and teardown dependencies. |

## Ledger compatibility gate

The synthetic [schema](../workload/ledger-fixture.sql) exercises keys, a foreign key, a check constraint and representative visit data. The [test](../scripts/Test-LedgerMigration.ps1) restricts itself to loopback and validates pre-created empty disposable SQL Server 2022 databases. Create `p24_ledger_fixture_source` as a regular database and `p24_ledger_fixture_target` with Ledger at database creation on an authorized local test instance. The script exports/imports with SqlPackage then checks table types, row values and update/delete behavior. A local pass would still require a rehearsal using the actual application schema and Azure SQL engine before enabling database-level Ledger. SqlPackage does not preserve historical Ledger evidence or the source database-level Ledger flag. SQL Server, sqlcmd and SqlPackage were unavailable or unverified here, so there is no execution result or confirmed schema incompatibility.

## Operator inputs and runtime verification

- Optional CMK disks require approved sizes, a key operator object ID, initial expiry and a runner with existing private reachability/DNS to the vault. Verify key service access, initial RBAC propagation, rotation, and recoverability. Vault tombstones survive teardown through the configured soft-delete window.
- Verify Azure SQL audit append-blob ingestion via the trusted-service exception, the Blob private reader path, and the 365-day policies. Archive evidence survives teardown only if storage is explicitly retained or logs are exported to an approved retained destination. The lab account remains deletable.
- Verify Premium IDPS diagnostic events, approved route and rule parity, and the zonal SQL setting with current 128 GB sizing. See the revised [FinOps estimates](finops.md).
- Infracost requires the local CLI and approved pricing credential. Git history scanning requires a Git checkout containing history.
