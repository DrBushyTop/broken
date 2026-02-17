// Private Endpoint Helper Module
// Intelligently maps resource types to the correct private link service IDs and DNS zones

@description('The location for the private endpoint')
param location string = resourceGroup().location

@description('The name of the private endpoint')
param privateEndpointName string

@description('The resource ID of the target resource (Storage Account, Key Vault, CosmosDB, etc.)')
param targetResourceId string

@description('The type of the target resource')
@allowed([
  'Microsoft.Storage/storageAccounts'
  'Microsoft.KeyVault/vaults'
  'Microsoft.DocumentDB/databaseAccounts'
  'Microsoft.CognitiveServices/accounts'
  'Microsoft.MachineLearningServices/workspaces'
  'Microsoft.MachineLearningServices/registries'
  'Microsoft.Search/searchServices'
  'Microsoft.ContainerRegistry/registries'
  'Microsoft.Sql/servers'
  'Microsoft.DBforPostgreSQL/servers'
  'Microsoft.Web/sites'
  'Microsoft.EventHub/namespaces'
  'Microsoft.ServiceBus/namespaces'
])
param targetResourceType string

@description('The subresources (group IDs) for the private endpoints. Leave empty to use only the default for the resource type. For multiple endpoints, provide an array like [\'blob\', \'file\', \'queue\']')
param groupIds array = []

@description('The resource ID of the subnet where the private endpoint will be created')
param subnetId string

@description('Tags to apply to the private endpoint')
param tags object = {}

@description('Enable private DNS zone integration')
param enableDnsIntegration bool = true

@description('Configure DNS zones for private endpoints')
param configureDns bool = true

@description('The resource group name where the private DNS zones are located. Leave empty to use the same resource group.')
param dnsZoneResourceGroupName string = resourceGroup().name

@description('The subscription ID where the private DNS zones are located. Leave empty to use the same subscription.')
param dnsZoneSubscriptionId string = subscription().subscriptionId

// Mapping of resource types to their group IDs and DNS zone names
var resourceTypeMapping = {
  'Microsoft.Storage/storageAccounts': {
    defaultGroupId: 'blob'
    groupIds: {
      blob: 'privatelink.blob.${environment().suffixes.storage}'
      file: 'privatelink.file.${environment().suffixes.storage}'
      queue: 'privatelink.queue.${environment().suffixes.storage}'
      table: 'privatelink.table.${environment().suffixes.storage}'
      dfs: 'privatelink.dfs.${environment().suffixes.storage}'
      web: 'privatelink.web.${environment().suffixes.storage}'
    }
  }
  'Microsoft.KeyVault/vaults': {
    defaultGroupId: 'vault'
    groupIds: {
      vault: 'privatelink.vaultcore.azure.net'
    }
  }
  'Microsoft.DocumentDB/databaseAccounts': {
    defaultGroupId: 'Sql'
    groupIds: {
      Sql: 'privatelink.documents.azure.com'
      MongoDB: 'privatelink.mongo.cosmos.azure.com'
      Cassandra: 'privatelink.cassandra.cosmos.azure.com'
      Gremlin: 'privatelink.gremlin.cosmos.azure.com'
      Table: 'privatelink.table.cosmos.azure.com'
    }
  }
  'Microsoft.CognitiveServices/accounts': {
    defaultGroupId: 'account'
    groupIds: {
      account: 'privatelink.cognitiveservices.azure.com'
      openai: 'privatelink.openai.azure.com'
      aiservices: 'privatelink.services.ai.azure.com'
    }
  }
  'Microsoft.MachineLearningServices/workspaces': {
    defaultGroupId: 'amlworkspace'
    groupIds: {
      amlworkspace: 'privatelink.api.azureml.ms'
    }
  }
  'Microsoft.MachineLearningServices/registries': {
    defaultGroupId: 'amlregistry'
    groupIds: {
      amlregistry: 'privatelink.api.azureml.ms'
    }
  }
  'Microsoft.Search/searchServices': {
    defaultGroupId: 'searchService'
    groupIds: {
      searchService: 'privatelink.search.windows.net'
    }
  }
  'Microsoft.ContainerRegistry/registries': {
    defaultGroupId: 'registry'
    groupIds: {
      registry: 'privatelink.azurecr.io'
    }
  }
  'Microsoft.Sql/servers': {
    defaultGroupId: 'sqlServer'
    groupIds: {
      sqlServer: 'privatelink${environment().suffixes.sqlServerHostname}'
    }
  }
  'Microsoft.DBforPostgreSQL/servers': {
    defaultGroupId: 'postgresqlServer'
    groupIds: {
      postgresqlServer: 'privatelink.postgres.database.azure.com'
    }
  }
  'Microsoft.Web/sites': {
    defaultGroupId: 'sites'
    groupIds: {
      sites: 'privatelink.azurewebsites.net'
    }
  }
  'Microsoft.EventHub/namespaces': {
    defaultGroupId: 'namespace'
    groupIds: {
      namespace: 'privatelink.servicebus.windows.net'
    }
  }
  'Microsoft.ServiceBus/namespaces': {
    defaultGroupId: 'namespace'
    groupIds: {
      namespace: 'privatelink.servicebus.windows.net'
    }
  }
}

// Determine the effective group IDs (use provided or default)
var effectiveGroupIds = !empty(groupIds) ? groupIds : [resourceTypeMapping[targetResourceType].defaultGroupId]

// Private Endpoint Resources (one for each group ID)
resource privateEndpoints 'Microsoft.Network/privateEndpoints@2023-11-01' = [
  for (groupId, i) in effectiveGroupIds: {
    name: length(effectiveGroupIds) == 1 ? privateEndpointName : '${privateEndpointName}-${groupId}'
    location: location
    tags: union(tags, { 'hidden-title': 'private endpoint' })
    properties: {
      subnet: {
        id: subnetId
      }
      privateLinkServiceConnections: [
        {
          name: length(effectiveGroupIds) == 1 ? privateEndpointName : '${privateEndpointName}-${groupId}'
          properties: {
            privateLinkServiceId: targetResourceId
            groupIds: [
              groupId
            ]
          }
        }
      ]
    }
  }
]

// Private DNS Zone Groups (for automatic DNS registration)
// For CognitiveServices, we attach all 3 DNS zones to the same PE
// For other resource types, we attach just one DNS zone per PE
resource privateDnsZoneGroups 'Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2023-11-01' = [
  for (groupId, i) in effectiveGroupIds: if (enableDnsIntegration && configureDns) {
    name: 'default'
    parent: privateEndpoints[i]
    properties: {
      privateDnsZoneConfigs: targetResourceType == 'Microsoft.CognitiveServices/accounts'
        ? [
            {
              name: replace('privatelink.cognitiveservices.azure.com', '.', '-')
              properties: {
                privateDnsZoneId: resourceId(
                  dnsZoneSubscriptionId,
                  dnsZoneResourceGroupName,
                  'Microsoft.Network/privateDnsZones',
                  'privatelink.cognitiveservices.azure.com'
                )
              }
            }
            {
              name: replace('privatelink.openai.azure.com', '.', '-')
              properties: {
                privateDnsZoneId: resourceId(
                  dnsZoneSubscriptionId,
                  dnsZoneResourceGroupName,
                  'Microsoft.Network/privateDnsZones',
                  'privatelink.openai.azure.com'
                )
              }
            }
            {
              name: replace('privatelink.services.ai.azure.com', '.', '-')
              properties: {
                privateDnsZoneId: resourceId(
                  dnsZoneSubscriptionId,
                  dnsZoneResourceGroupName,
                  'Microsoft.Network/privateDnsZones',
                  'privatelink.services.ai.azure.com'
                )
              }
            }
          ]
        : [
            {
              name: replace(resourceTypeMapping[targetResourceType].groupIds[groupId], '.', '-')
              properties: {
                privateDnsZoneId: resourceId(
                  dnsZoneSubscriptionId,
                  dnsZoneResourceGroupName,
                  'Microsoft.Network/privateDnsZones',
                  resourceTypeMapping[targetResourceType].groupIds[groupId]
                )
              }
            }
          ]
    }
  }
]

// Outputs
output privateEndpointIds array = [for (groupId, i) in effectiveGroupIds: privateEndpoints[i].id]
output privateEndpointNames array = [for (groupId, i) in effectiveGroupIds: privateEndpoints[i].name]
output privateEndpointDetails array = [
  for (groupId, i) in effectiveGroupIds: {
    groupId: groupId
    name: privateEndpoints[i].name
    id: privateEndpoints[i].id
    ipAddress: !empty(privateEndpoints[i].properties.customDnsConfigs)
      ? privateEndpoints[i].properties.customDnsConfigs[0].ipAddresses[0]
      : ''
    dnsZoneName: resourceTypeMapping[targetResourceType].groupIds[groupId]
  }
]
output effectiveGroupIds array = effectiveGroupIds
