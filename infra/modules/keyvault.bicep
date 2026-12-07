// Key Vault (RBAC mode) holding the SQL admin password.
param location string
param project string
param suffix string
param tags object
@secure()
param sqlAdminPassword string
param logAnalyticsWorkspaceId string

resource kv 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: 'kv-${project}-${suffix}'
  location: location
  tags: tags
  properties: {
    tenantId: subscription().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 7
    // Purge protection left off on purpose so you can delete and redeploy while learning.
  }
}

// Written through the Azure control plane, so the deployer needs no data-plane role.
resource sqlPasswordSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: kv
  name: 'sql-admin-password'
  properties: {
    value: sqlAdminPassword
    contentType: 'password'
  }
}

resource kvDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  scope: kv
  name: 'diag-to-log-analytics'
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    logs: [
      { category: 'AuditEvent', enabled: true }
    ]
    metrics: [
      { category: 'AllMetrics', enabled: true }
    ]
  }
}

output keyVaultName string = kv.name
// Versioned URI: a new password on redeploy changes the app setting, so App Service reloads it.
// This is the secret's address, not its value, so the linter warning is a false positive.
#disable-next-line outputs-should-not-contain-secrets
output sqlPasswordSecretUri string = sqlPasswordSecret.properties.secretUriWithVersion
