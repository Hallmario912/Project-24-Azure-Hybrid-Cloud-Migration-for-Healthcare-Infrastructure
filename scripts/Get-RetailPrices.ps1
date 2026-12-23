# Gather public USD consumption candidates. Meter selection is reviewed separately.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputPath)

$ErrorActionPreference = 'Stop'
$region = "armRegionName eq 'westus3'"
$queries = [ordered]@{
    compute = "$region and serviceName eq 'Virtual Machines' and armSkuName eq 'Standard_D2as_v6'"
    disks = "$region and serviceName eq 'Storage' and contains(productName,'Premium SSD Managed Disks')"
    sql = "($region and serviceName eq 'SQL Database' and (contains(productName,'Business Critical') or contains(productName,'PITR'))) or (serviceName eq 'SQL Database' and contains(productName,'SQL License'))"
    firewall = "$region and serviceName eq 'Azure Firewall'"
    vpn = "$region and serviceName eq 'VPN Gateway'"
    network = "($region and (serviceName eq 'Virtual Network' or serviceName eq 'Bandwidth')) or (armRegionName eq 'Global' and (contains(productName,'Private Link') or contains(productName,'Virtual Network Peering')))"
    dns = "serviceName eq 'Azure DNS' or serviceName eq 'Azure DNS Private Resolver'"
    monitor = "$region and (serviceName eq 'Log Analytics' or serviceName eq 'Azure Monitor')"
}

$catalog = [ordered]@{}
foreach ($key in $queries.Keys) {
    $filter = [Uri]::EscapeDataString("priceType eq 'Consumption' and ($($queries[$key]))")
    $uri = 'https://prices.azure.com/api/retail/prices?api-version=2023-01-01-preview&currencyCode=USD&$filter=' + $filter
    $rows = while ($uri) {
        $page = Invoke-RestMethod -Uri $uri -Method Get -TimeoutSec 30
        $page.Items | Select-Object meterId, productName, skuName, armSkuName, meterName, armRegionName, retailPrice, unitOfMeasure, effectiveStartDate, tierMinimumUnits, isPrimaryMeterRegion
        $uri = $page.NextPageLink
    }
    $catalog[$key] = @($rows)
    Write-Host "$key candidate meters: $($catalog[$key].Count)"
}
[ordered]@{ retrievedAtUtc = [DateTime]::UtcNow.ToString('o'); candidates = $catalog } |
    ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $OutputPath -Encoding utf8
