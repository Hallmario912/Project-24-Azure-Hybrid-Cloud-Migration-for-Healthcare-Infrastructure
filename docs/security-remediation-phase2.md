# Second security remediation phase

## Configuration and verification

| Decision | Local result and open verification |
|---|---|
| Audit network access | Public network access is disabled. The default-deny ACL retains the `AzureServices` trusted-services exception, and the SQL server retains its managed identity with Storage Blob Data Contributor scoped to the audit account. Microsoft documents that trusted-service exceptions can remain effective with public access disabled and that SQL auditing uses this exception. After separate authorization, verify an audit event reaches the private-reader archive from a fresh deployment and verify public client access is denied. [Storage firewall limitations](https://learn.microsoft.com/en-us/azure/storage/common/storage-network-security-limitations) · [SQL audit delivery through a storage firewall](https://learn.microsoft.com/en-us/azure/azure-sql/database/audit-write-storage-account-behind-vnet-firewall) |
| Queue diagnostics | The architecture uses Blob auditing and has no queues. Queue logging remains disabled. |
| Audit replication | Audit storage uses ZRS. The pinned CKV_AZURE_206 rule accepts only GRS, RA-GRS, GZRS or RA-GZRS, so it continues to flag the intentional ZRS configuration. |
| Key type | Both keys use software-backed RSA. An HSM-backed key is a production consideration if key custody requirements change. |
| Vault private endpoint | Verified the `vault` subresource targets the existing vault in the security endpoint subnet and the endpoint zone group references `privatelink.vaultcore.azure.net`, linked to the hub VNet. Verify DNS returns the endpoint's private address and the approved runner can reach it and perform authorized key operations after deployment. |
| Audit CMK | The existing vault now remains in scope independent of the optional disk resources. The audit account uses a distinct rotating key and its own managed identity. The identity has Crypto Service Encryption User on the audit key only. The SQL writer has a separate identity and role. Confirm the private runner path, approved key operator and initial expiry before deployment. Verify the storage encryption key and rotation after deployment. Terraform moved declarations preserve the existing vault, access grant and endpoint addresses. |

## Validation comparison

| Run | Passed | Failed | Skipped |
|---|---:|---:|---:|
| First remediation phase | 117 | 13 | 0 |
| Second remediation phase | 121 | 11 | 0 |

**Cleared:** CKV_AZURE_59, CKV2_AZURE_1, CKV2_AZURE_32. **New instance:** CKV_AZURE_112 on the audit key, in addition to the earlier disk key.

**Remaining:** CKV_AZURE_50 ×4, CKV_AZURE_119 ×1, CKV_AZURE_224 ×1, CKV2_AZURE_2 ×1, CKV_AZURE_33 ×1, CKV_AZURE_206 ×1 and CKV_AZURE_112 ×2. All five entries in the [security risk register](security-risk-register.md) remain **PENDING**.

Terraform formatting and provider validation passed. Checkov ran without suppressions. Gitleaks found no filesystem leaks; the history scan was blocked by missing Git metadata. Infracost could not run because the CLI and pricing credential were unavailable. Public Azure retail rates were used for the incremental estimate. Runtime verification remains pending.
