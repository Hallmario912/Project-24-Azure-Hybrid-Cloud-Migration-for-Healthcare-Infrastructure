# Run only against two pre-created, disposable local SQL Server 2022 databases.
[CmdletBinding()]
param(
    [ValidateRange(1,65535)][int]$Port = 1433,
    [string]$RecordsSeedFile,
    [switch]$RegularTarget
)

$ErrorActionPreference = 'Stop'
$server = "tcp:localhost,$Port"
$fixture = Join-Path $PSScriptRoot '../workload/ledger-fixture.sql'
$verify = Join-Path $PSScriptRoot '../workload/ledger-verify.sql'
$source = 'p24_ledger_fixture_source'
$target = 'p24_ledger_fixture_target'
$archive = Join-Path ([IO.Path]::GetTempPath()) ("p24-ledger-{0}.bacpac" -f [Guid]::NewGuid())
$expectedTargetLedger = [int](-not $RegularTarget)
if ($RegularTarget -and -not $RecordsSeedFile) {
    throw 'Use -RecordsSeedFile when rehearsing an import into a regular target.'
}
if ($RecordsSeedFile) {
    $fixture = Join-Path $PSScriptRoot '../workload/records-schema.sql'
    $verify = Join-Path $PSScriptRoot '../workload/records-verify.sql'
    $RecordsSeedFile = (Resolve-Path -LiteralPath $RecordsSeedFile).Path
}

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program exited with code $LASTEXITCODE." }
}

$null = Get-Command sqlcmd, SqlPackage -ErrorAction Stop
foreach ($db in @($source, $target)) {
    $expected = if ($db -eq $target) { $expectedTargetLedger } else { 0 }
    $guard = "IF EXISTS (SELECT 1 FROM sys.tables WHERE is_ms_shipped = 0) OR NOT EXISTS (SELECT 1 FROM sys.databases WHERE database_id = DB_ID() AND is_ledger_on = $expected) THROW 50005, 'Use an empty disposable database with the expected Ledger setting.', 1;"
    Invoke-Checked 'sqlcmd' @('-S', $server, '-E', '-C', '-b', '-d', $db, '-Q', $guard)
}
try {
    Invoke-Checked 'sqlcmd' @('-S', $server, '-E', '-C', '-b', '-d', $source, '-i', $fixture)
    if ($RecordsSeedFile) {
        Invoke-Checked 'sqlcmd' @('-S', $server, '-E', '-C', '-b', '-d', $source, '-i', $RecordsSeedFile)
    }
    Invoke-Checked 'SqlPackage' @('/Action:Export', "/SourceConnectionString:Server=$server;Initial Catalog=$source;Integrated Security=True;Encrypt=True;TrustServerCertificate=True", "/TargetFile:$archive")
    Invoke-Checked 'SqlPackage' @('/Action:Import', "/TargetConnectionString:Server=$server;Initial Catalog=$target;Integrated Security=True;Encrypt=True;TrustServerCertificate=True", "/SourceFile:$archive")
    $verifyArgs = @('-S', $server, '-E', '-C', '-b', '-d', $target, '-i', $verify)
    if ($RecordsSeedFile) { $verifyArgs += @('-v', "ExpectedLedger=$expectedTargetLedger") }
    Invoke-Checked 'sqlcmd' $verifyArgs
}
finally {
    if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive }
}
