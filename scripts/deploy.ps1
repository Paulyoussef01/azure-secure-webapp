<#
.SYNOPSIS
  Deploys the infrastructure (Bicep) and then the Python app to App Service.
.EXAMPLE
  ./scripts/deploy.ps1
  ./scripts/deploy.ps1 -Location northeurope -WhatIf
#>
param(
    [string]$Location = 'westeurope',
    [string]$ParamFile = "$PSScriptRoot/../infra/main.local.bicepparam",
    [switch]$WhatIf
)
$ErrorActionPreference = 'Stop'
$root = Resolve-Path "$PSScriptRoot/.."

if (-not (Test-Path $ParamFile)) {
    throw "Missing $ParamFile. Copy infra/main.example.bicepparam to infra/main.local.bicepparam and fill it in."
}

$template = Join-Path $root 'infra/main.bicep'
$deploymentName = "securewebapp-$(Get-Date -Format 'yyyyMMdd-HHmmss')"

if ($WhatIf) {
    Write-Host 'Previewing changes (what-if)...' -ForegroundColor Cyan
    az deployment sub what-if --location $Location --template-file $template --parameters $ParamFile
    exit $LASTEXITCODE
}

Write-Host 'Deploying infrastructure (about 5-10 minutes)...' -ForegroundColor Cyan
$outputs = az deployment sub create `
    --name $deploymentName `
    --location $Location `
    --template-file $template `
    --parameters $ParamFile `
    --query properties.outputs -o json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw 'Infrastructure deployment failed.' }

$rg = $outputs.resourceGroupName.value
$app = $outputs.webAppName.value
$url = $outputs.webAppUrl.value

Write-Host "Packaging app..." -ForegroundColor Cyan
$zip = Join-Path $root 'app.zip'
$files = Get-ChildItem (Join-Path $root 'app') -File | Select-Object -ExpandProperty FullName
Compress-Archive -Path $files -DestinationPath $zip -Force

Write-Host "Deploying app to $app (the first build takes a few minutes)..." -ForegroundColor Cyan
# --track-status false: the CLI's startup tracker can report false failures, so we check /health ourselves.
az webapp deploy --resource-group $rg --name $app --src-path $zip --type zip --track-status false
if ($LASTEXITCODE -ne 0) { throw 'App upload failed.' }
Remove-Item $zip

Write-Host 'Waiting for the site to answer on /health (up to 10 minutes)...' -ForegroundColor Cyan
$deadline = (Get-Date).AddMinutes(10)
$healthy = $false
while ((Get-Date) -lt $deadline) {
    try {
        $r = Invoke-WebRequest "$url/health" -UseBasicParsing -TimeoutSec 30
        if ($r.StatusCode -eq 200) { $healthy = $true; break }
    } catch { }
    Start-Sleep -Seconds 15
}
if (-not $healthy) {
    throw "Site did not become healthy. Check: az webapp log startup show -n $app -g $rg"
}

Write-Host "`nDone. Open: $url" -ForegroundColor Green
