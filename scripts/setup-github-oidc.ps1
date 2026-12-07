<#
.SYNOPSIS
  Lets GitHub Actions deploy to the web app without any stored password (OpenID Connect).
  Creates an Entra ID app registration with a federated credential for your repo's main branch,
  and gives it Website Contributor on the web app only (least privilege).
.EXAMPLE
  ./scripts/setup-github-oidc.ps1 -GitHubRepo "your-user/azure-secure-webapp"
#>
param(
    [Parameter(Mandatory)][string]$GitHubRepo,
    [string]$ResourceGroup = 'rg-securewebapp-dev'
)
$ErrorActionPreference = 'Stop'

$webApp = az webapp list --resource-group $ResourceGroup --query '[0].{name:name,id:id}' -o json | ConvertFrom-Json
if (-not $webApp) { throw "No web app found in $ResourceGroup. Run deploy.ps1 first." }

$displayName = 'github-securewebapp-deploy'
$appId = az ad app list --display-name $displayName --query '[0].appId' -o tsv
if (-not $appId) {
    Write-Host "Creating app registration $displayName..." -ForegroundColor Cyan
    $appId = az ad app create --display-name $displayName --query appId -o tsv
}

$spId = az ad sp list --filter "appId eq '$appId'" --query '[0].id' -o tsv
if (-not $spId) {
    $spId = az ad sp create --id $appId --query id -o tsv
}

# GitHub's OIDC token "subject" must match exactly. Newer repos send a subject that includes the
# immutable owner and repo IDs (repo:owner@123/name@456:...), older ones the plain form. Register both.
$subjects = [ordered]@{ 'github-main-branch' = "repo:${GitHubRepo}:ref:refs/heads/main" }
if (Get-Command gh -ErrorAction SilentlyContinue) {
    $repoInfo = gh api "repos/$GitHubRepo" --jq '{owner: .owner.login, ownerId: .owner.id, name: .name, id: .id}' 2>$null | ConvertFrom-Json
    if ($repoInfo) {
        $subjects['github-main-branch-ids'] = "repo:$($repoInfo.owner)@$($repoInfo.ownerId)/$($repoInfo.name)@$($repoInfo.id):ref:refs/heads/main"
    }
}

foreach ($credName in $subjects.Keys) {
    $existing = az ad app federated-credential list --id $appId --query "[?name=='$credName'].name" -o tsv
    if ($existing) { continue }
    Write-Host "Adding federated credential $credName ($($subjects[$credName]))..." -ForegroundColor Cyan
    $cred = @{
        name      = $credName
        issuer    = 'https://token.actions.githubusercontent.com'
        subject   = $subjects[$credName]
        audiences = @('api://AzureADTokenExchange')
    } | ConvertTo-Json
    $tmp = New-TemporaryFile
    Set-Content -Path $tmp -Value $cred -Encoding ascii
    az ad app federated-credential create --id $appId --parameters "@$tmp" | Out-Null
    Remove-Item $tmp
}

Write-Host 'Granting Website Contributor on the web app...' -ForegroundColor Cyan
az role assignment create --assignee-object-id $spId --assignee-principal-type ServicePrincipal `
    --role 'Website Contributor' --scope $webApp.id | Out-Null

$secrets = [ordered]@{
    AZURE_CLIENT_ID       = $appId
    AZURE_TENANT_ID       = az account show --query tenantId -o tsv
    AZURE_SUBSCRIPTION_ID = az account show --query id -o tsv
    AZURE_WEBAPP_NAME     = $webApp.name
}

if (Get-Command gh -ErrorAction SilentlyContinue) {
    gh auth status 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "Saving repository secrets in $GitHubRepo with the GitHub CLI..." -ForegroundColor Cyan
        foreach ($k in $secrets.Keys) { gh secret set $k --repo $GitHubRepo --body $secrets[$k] }
        Write-Host 'Done. Push a change under app/ to trigger a deployment.' -ForegroundColor Green
        exit 0
    }
}

Write-Host "`nAdd these as repository secrets (Settings > Secrets and variables > Actions):" -ForegroundColor Yellow
$secrets.GetEnumerator() | ForEach-Object { "{0} = {1}" -f $_.Key, $_.Value }
