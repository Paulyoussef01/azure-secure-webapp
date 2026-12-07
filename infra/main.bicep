// Entry point. Deploy at subscription scope:
//   az deployment sub create --location westeurope --template-file infra/main.bicep --parameters infra/main.local.bicepparam
targetScope = 'subscription'

@description('Azure region in short form, e.g. westeurope, northeurope, uksouth.')
param location string = 'westeurope'

@description('Short project name used in resource names.')
@minLength(3)
@maxLength(12)
param project string = 'securewebapp'

@description('Environment name.')
@allowed(['dev', 'test', 'prod'])
param environment string = 'dev'

@description('Email address that receives monitoring and budget alerts.')
param alertEmail string

@description('Monthly budget for the resource group in USD.')
param budgetAmount int = 50

@description('Create a Cost Management budget on the resource group.')
param enableBudget bool = true

@description('First day of the current month; used as the budget start date.')
param budgetStartDate string = utcNow('yyyy-MM-01')

@description('App Service plan SKU. B1 is the cheapest tier that supports VNet integration.')
param appServiceSku string = 'B1'

@description('Azure SQL Database SKU.')
param sqlSku string = 'Basic'

@description('SQL admin password. Generated on each deployment and stored only in Key Vault.')
@secure()
param sqlAdminPassword string = 'Aa1-${newGuid()}'

var name = '${project}-${environment}'
var suffix = take(uniqueString(subscription().id, project, environment), 5)
var tags = {
  project: project
  environment: environment
  managed_by: 'bicep'
}

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: 'rg-${name}'
  location: location
  tags: tags
}

module governance 'modules/governance.bicep' = {
  scope: rg
  name: 'governance'
  params: {
    location: location
    name: name
    alertEmail: alertEmail
    budgetAmount: budgetAmount
    enableBudget: enableBudget
    budgetStartDate: budgetStartDate
  }
}

module network 'modules/network.bicep' = {
  scope: rg
  name: 'network'
  params: {
    location: location
    name: name
    tags: tags
  }
}

module monitoring 'modules/monitoring.bicep' = {
  scope: rg
  name: 'monitoring'
  params: {
    location: location
    name: name
    tags: tags
    alertEmail: alertEmail
  }
}

module data 'modules/data.bicep' = {
  scope: rg
  name: 'data'
  params: {
    location: location
    name: name
    suffix: suffix
    tags: tags
    sqlSku: sqlSku
    sqlAdminPassword: sqlAdminPassword
    privateEndpointSubnetId: network.outputs.privateEndpointSubnetId
    sqlPrivateDnsZoneId: network.outputs.sqlPrivateDnsZoneId
    logAnalyticsWorkspaceId: monitoring.outputs.logAnalyticsWorkspaceId
    actionGroupId: monitoring.outputs.actionGroupId
  }
}

module keyVault 'modules/keyvault.bicep' = {
  scope: rg
  name: 'keyvault'
  params: {
    location: location
    project: project
    suffix: suffix
    tags: tags
    sqlAdminPassword: sqlAdminPassword
    logAnalyticsWorkspaceId: monitoring.outputs.logAnalyticsWorkspaceId
  }
}

module app 'modules/app.bicep' = {
  scope: rg
  name: 'app'
  params: {
    location: location
    name: name
    suffix: suffix
    tags: tags
    appServiceSku: appServiceSku
    appSubnetId: network.outputs.appSubnetId
    sqlServerFqdn: data.outputs.sqlServerFqdn
    sqlDatabaseName: data.outputs.sqlDatabaseName
    sqlAdminLogin: data.outputs.sqlAdminLogin
    keyVaultName: keyVault.outputs.keyVaultName
    sqlPasswordSecretUri: keyVault.outputs.sqlPasswordSecretUri
    appInsightsConnectionString: monitoring.outputs.appInsightsConnectionString
    logAnalyticsWorkspaceId: monitoring.outputs.logAnalyticsWorkspaceId
    actionGroupId: monitoring.outputs.actionGroupId
  }
}

output resourceGroupName string = rg.name
output webAppName string = app.outputs.webAppName
output webAppUrl string = app.outputs.webAppUrl
output keyVaultName string = keyVault.outputs.keyVaultName
output sqlServerFqdn string = data.outputs.sqlServerFqdn
