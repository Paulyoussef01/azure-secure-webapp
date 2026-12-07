<#
.SYNOPSIS
  Deletes everything this project created so it stops using your Azure credit.
  Also purges the soft-deleted Key Vault so you can redeploy later with the same name.
#>
param(
    [string]$ResourceGroup = 'rg-securewebapp-dev'
)
$ErrorActionPreference = 'Stop'

$exists = az group exists --name $ResourceGroup
if ($exists -ne 'true') {
    Write-Host "Resource group $ResourceGroup does not exist. Nothing to delete."
    exit 0
}

$kvNames = az keyvault list --resource-group $ResourceGroup --query '[].name' -o tsv

Write-Host "This permanently deletes resource group '$ResourceGroup' and everything in it." -ForegroundColor Yellow
$answer = Read-Host 'Type the resource group name to confirm'
if ($answer -ne $ResourceGroup) { Write-Host 'Cancelled.'; exit 1 }

Write-Host 'Deleting resource group (this can take 5-15 minutes)...' -ForegroundColor Cyan
az group delete --name $ResourceGroup --yes
if ($LASTEXITCODE -ne 0) { throw 'Resource group deletion failed.' }

foreach ($kv in $kvNames) {
    Write-Host "Purging soft-deleted Key Vault $kv..." -ForegroundColor Cyan
    az keyvault purge --name $kv
}

Write-Host "Done. Check Cost Management over the next day to confirm charges have stopped." -ForegroundColor Green
