// Azure SQL with public access disabled, reachable only through a private endpoint.
param location string
param name string
param suffix string
param tags object
param sqlSku string
@secure()
param sqlAdminPassword string
param privateEndpointSubnetId string
param sqlPrivateDnsZoneId string
param logAnalyticsWorkspaceId string
param actionGroupId string

var sqlAdminLogin = 'sqladminuser'

resource sqlServer 'Microsoft.Sql/servers@2021-11-01' = {
  name: 'sql-${name}-${suffix}'
  location: location
  tags: tags
  properties: {
    administratorLogin: sqlAdminLogin
    administratorLoginPassword: sqlAdminPassword
    version: '12.0'
    minimalTlsVersion: '1.2'
    publicNetworkAccess: 'Disabled'
  }
}

resource sqlDb 'Microsoft.Sql/servers/databases@2021-11-01' = {
  parent: sqlServer
  name: 'sqldb-${name}'
  location: location
  tags: tags
  sku: {
    name: sqlSku
  }
  properties: {
    maxSizeBytes: 2147483648 // 2 GB
  }
}

resource sqlPe 'Microsoft.Network/privateEndpoints@2023-11-01' = {
  name: 'pe-sql-${name}'
  location: location
  tags: tags
  properties: {
    subnet: { id: privateEndpointSubnetId }
    privateLinkServiceConnections: [
      {
        name: 'psc-sql-${name}'
        properties: {
          privateLinkServiceId: sqlServer.id
          groupIds: ['sqlServer']
        }
      }
    ]
  }
}

resource sqlPeDns 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = {
  parent: sqlPe
  name: 'sql-dns'
  properties: {
    privateDnsZoneConfigs: [
      {
        name: 'sql'
        properties: { privateDnsZoneId: sqlPrivateDnsZoneId }
      }
    ]
  }
}

resource sqlDbDiag 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  scope: sqlDb
  name: 'diag-to-log-analytics'
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    logs: [
      { category: 'Errors', enabled: true }
      { category: 'Timeouts', enabled: true }
    ]
    metrics: [
      { category: 'Basic', enabled: true }
    ]
  }
}

resource sqlDtuAlert 'Microsoft.Insights/metricAlerts@2018-03-01' = {
  name: 'alert-sql-dtu-${name}'
  location: 'global'
  tags: tags
  properties: {
    description: 'Database DTU usage above 80% for 15 minutes.'
    severity: 3
    enabled: true
    scopes: [sqlDb.id]
    evaluationFrequency: 'PT5M'
    windowSize: 'PT15M'
    criteria: {
      'odata.type': 'Microsoft.Azure.Monitor.SingleResourceMultipleMetricCriteria'
      allOf: [
        {
          criterionType: 'StaticThresholdCriterion'
          name: 'HighDTU'
          metricNamespace: 'Microsoft.Sql/servers/databases'
          metricName: 'dtu_consumption_percent'
          operator: 'GreaterThan'
          threshold: 80
          timeAggregation: 'Average'
        }
      ]
    }
    actions: [
      { actionGroupId: actionGroupId }
    ]
  }
}

output sqlServerFqdn string = sqlServer.properties.fullyQualifiedDomainName
output sqlDatabaseName string = sqlDb.name
output sqlAdminLogin string = sqlAdminLogin
