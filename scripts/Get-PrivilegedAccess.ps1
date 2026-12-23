[CmdletBinding()]
param(
    [string]$ResourceGroup = 'p24-rg-westus3',
    [string]$OutputPath
)

$ErrorActionPreference = 'Stop'

function Invoke-AzureRead {
    param([string[]]$Arguments)
    $result = & az @Arguments --only-show-errors --output json
    if ($LASTEXITCODE -ne 0) { throw "Azure CLI read failed: $($Arguments -join ' ')" }
    ($result -join "`n") | ConvertFrom-Json
}

$account = Invoke-AzureRead -Arguments @('account', 'show', '--query', '{id:id}')
if (-not $account.id) { throw 'No active Azure subscription.' }
$subscription = "/subscriptions/$($account.id)"
$hasGroup = Invoke-AzureRead -Arguments @('group', 'exists', '--name', $ResourceGroup)
$scopes = [ordered]@{ subscription = $subscription }
if ($hasGroup) {
    $scopes['resourceGroup'] = "$subscription/resourceGroups/$ResourceGroup"
    $vms = @(Invoke-AzureRead -Arguments @('vm', 'list', '--resource-group', $ResourceGroup, '--query', '[].{name:name,id:id}'))
    foreach ($vm in $vms) {
        if ($vm.name -in @('p24-vm-onprem-app', 'p24-vm-onprem-sql', 'p24-vm-onprem-vpn', 'p24-vm-azure-app')) {
            $scopes[$vm.name] = $vm.id
        }
    }
}

$operations = [ordered]@{
    ExtensionWrite = 'Microsoft.Compute/virtualMachines/extensions/write'
    ExtensionDelete = 'Microsoft.Compute/virtualMachines/extensions/delete'
    ActionRunCommand = 'Microsoft.Compute/virtualMachines/runCommand/action'
    ManagedRunCommandWrite = 'Microsoft.Compute/virtualMachines/runCommands/write'
    ManagedRunCommandDelete = 'Microsoft.Compute/virtualMachines/runCommands/delete'
    VmWrite = 'Microsoft.Compute/virtualMachines/write'
    SerialConsole = 'Microsoft.SerialConsole/serialPorts/connect/action'
    GrantAccess = 'Microsoft.Authorization/roleAssignments/write'
}

$survey = foreach ($target in $scopes.GetEnumerator()) {
    $definitions = @{}
    foreach ($role in @(Invoke-AzureRead -Arguments @('role', 'definition', 'list', '--scope', $target.Value))) {
        $definitions[$role.name] = $role
    }
    $assignments = @(Invoke-AzureRead -Arguments @('role', 'assignment', 'list', '--scope', $target.Value, '--include-inherited'))
    $privileged = foreach ($assignment in $assignments) {
        $key = ($assignment.roleDefinitionId -split '/')[-1]
        $role = $definitions[$key]
        $allowed = foreach ($entry in $operations.GetEnumerator()) {
            foreach ($permission in $role.permissions) {
                $allowedPatterns = @($permission.actions | Where-Object { $entry.Value -like $_ })
                $excludedPatterns = @($permission.notActions | Where-Object { $entry.Value -like $_ })
                if ($allowedPatterns.Count -gt 0 -and $excludedPatterns.Count -eq 0) {
                    $entry.Key
                    break
                }
            }
        }
        if ($allowed -or -not $role) {
            $level = switch -Regex ($assignment.scope) {
                '/providers/Microsoft.Compute/virtualMachines/' { 'VM'; break }
                '/resourceGroups/' { 'Resource group'; break }
                '/managementGroups/' { 'Management group'; break }
                '^/$' { 'Tenant root'; break }
                default { 'Subscription' }
            }
            [pscustomobject]@{
                Role = $assignment.roleDefinitionName
                PrincipalType = $assignment.principalType
                ScopeLevel = $level
                Inherited = $assignment.scope -ne $target.Value
                Conditional = [bool]$assignment.condition
                Capabilities = if ($role) { $allowed -join ', ' } else { 'Role definition unavailable' }
            }
        }
    }
    $summary = @($privileged | Group-Object Role, PrincipalType, ScopeLevel, Inherited, Conditional, Capabilities | ForEach-Object {
        $row = $_.Group[0]
        $row | Add-Member -NotePropertyName AssignmentCount -NotePropertyValue $_.Count -PassThru
    })
    [pscustomobject]@{
        Target = $target.Key
        VisibleAssignments = $assignments.Count
        PrivilegedAssignments = $summary
    }
}

$report = [ordered]@{
    AsOfUtc = [DateTime]::UtcNow.ToString('o')
    LabResourceGroupExists = $hasGroup
    Scopes = @($survey)
    Limits = 'Visible Azure RBAC assignments, including inherited assignments. Review group membership, PIM eligibility, conditions and deny assignments separately.'
}
if ($OutputPath) { $report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $OutputPath -Encoding utf8 }
$report | ConvertTo-Json -Depth 8
