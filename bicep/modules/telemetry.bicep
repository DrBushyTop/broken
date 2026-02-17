@description('Location for all resources')
param location string = resourceGroup().location

@description('Name of the Log Analytics workspace')
param logAnalyticsName string

@description('Name of the Application Insights instance')
param appInsightsName string

@description('SKU for Log Analytics workspace')
param logAnalyticsSku resourceInput<'Microsoft.OperationalInsights/workspaces@2023-09-01'>.properties.sku.name

@description('Retention in days for Log Analytics')
param retentionInDays int = 30

@description('Secret name to use when storing the Application Insights connection string in Key Vault.')
param appInsightsConnectionStringSecretName string = 'appinsights-connection-string'

// Log Analytics Workspace
resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: logAnalyticsName
  location: location
  properties: {
    sku: {
      name: logAnalyticsSku
    }
    retentionInDays: retentionInDays
    features: {
      enableLogAccessUsingOnlyResourcePermissions: true
    }
  }
}

// Application Insights
resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: appInsightsName
  location: location
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: logAnalytics.id
    RetentionInDays: retentionInDays
  }
}

// Outputs
output logAnalyticsName string = logAnalytics.name
output logAnalyticsId string = logAnalytics.id
output appInsightsName string = appInsights.name
output appInsightsId string = appInsights.id
output appInsightsInstrumentationKey string = appInsights.properties.InstrumentationKey
output appInsightsConnectionString string = appInsights.properties.ConnectionString
output appInsightsConnectionStringSecretName string = appInsightsConnectionStringSecretName
