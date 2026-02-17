// Foundry Supporting Resources Module
// Storage, Key Vault, and CosmosDB

@description('The location for all resources')
param location string = resourceGroup().location

@description('Tags to apply to all resources')
param tags object = {}

@description('Storage Account name')
param storageAccountName string

@description('Storage Account SKU')
param storageAccountSku resourceInput<'Microsoft.Storage/storageAccounts@2023-01-01'>.sku.name

@description('Audio Storage Account name')
param audioStorageAccountName string

@description('Audio Storage Account SKU')
param audioStorageAccountSku resourceInput<'Microsoft.Storage/storageAccounts@2023-01-01'>.sku.name

@description('Key Vault name')
param keyVaultName string

@description('Key Vault SKU')
param keyVaultSku resourceInput<'Microsoft.KeyVault/vaults@2023-07-01'>.properties.sku.name

@description('Array of Object IDs (groups only) to be granted Key Vault Secrets Officer role')
param secretReadersGroups string[] = []

@description('CosmosDB Account name')
param cosmosDbAccountName string

@description('Enable CosmosDB free tier')
param enableCosmosDbFreeTier bool = false

@description('AI Search service name')
param aiSearchName string
@description('Foundry name, used for search service identity that is then used as the identity for Foundry IQ')
param foundryName string
param aiSearchSku resourceInput<'Microsoft.Search/searchServices@2024-06-01-preview'>.sku.name

@description('The resource ID of the subnet for private endpoints')
param privateEndpointSubnetId string

@description('Enable private endpoint for storage account')
param enableStoragePrivateEndpoint bool = true

@description('Enable private endpoint for audio storage account')
param enableAudioStoragePrivateEndpoint bool = true

@description('Enable private endpoint for Key Vault')
param enableKeyVaultPrivateEndpoint bool = true

@description('Enable private endpoint for CosmosDB')
param enableCosmosDbPrivateEndpoint bool = true

@description('Enable private endpoint for AI Search')
param enableAiSearchPrivateEndpoint bool = true

@description('Enable public network access for supporting services (storage, keyvault, cosmosdb, aisearch)')
param enablePublicNetworkAccess bool = false

// Base Storage Account for foundry
resource storageAccount 'Microsoft.Storage/storageAccounts@2023-01-01' = {
  name: storageAccountName
  location: location
  tags: union(tags, { 'hidden-title': 'foundry base storage' })
  sku: {
    name: storageAccountSku
  }
  kind: 'StorageV2'
  properties: {
    accessTier: 'Hot'
    allowBlobPublicAccess: false
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    publicNetworkAccess: enablePublicNetworkAccess ? 'Enabled' : 'Disabled'
    networkAcls: enablePublicNetworkAccess
      ? null
      : {
          defaultAction: 'Deny'
          bypass: 'AzureServices'
        }
    encryption: {
      services: {
        blob: {
          enabled: true
        }
        file: {
          enabled: true
        }
      }
      keySource: 'Microsoft.Storage'
    }
  }
}

// Audio Storage Account
resource audioStorageAccount 'Microsoft.Storage/storageAccounts@2023-01-01' = {
  name: audioStorageAccountName
  location: location
  tags: union(tags, { 'hidden-title': 'audio file storage' })
  sku: {
    name: audioStorageAccountSku
  }
  kind: 'StorageV2'
  properties: {
    accessTier: 'Hot'
    allowBlobPublicAccess: false
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    publicNetworkAccess: enablePublicNetworkAccess ? 'Enabled' : 'Disabled'
    networkAcls: enablePublicNetworkAccess
      ? null
      : {
          defaultAction: 'Deny'
          bypass: 'AzureServices'
        }
    encryption: {
      services: {
        blob: {
          enabled: true
        }
        file: {
          enabled: true
        }
      }
      keySource: 'Microsoft.Storage'
    }
  }
}

// Audio Blob Service
resource audioBlobService 'Microsoft.Storage/storageAccounts/blobServices@2023-01-01' = {
  parent: audioStorageAccount
  name: 'default'
  properties: {
    deleteRetentionPolicy: {
      enabled: true
      days: 7
    }
  }
}

// Audio container
resource audioContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-01-01' = {
  parent: audioBlobService
  name: 'audio'
  properties: {
    publicAccess: 'None'
  }
}

// Key Vault
resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  tags: union(tags, { 'hidden-title': 'foundry secrets vault' })
  properties: {
    sku: {
      family: 'A'
      name: keyVaultSku
    }
    tenantId: subscription().tenantId
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 90
    enablePurgeProtection: true
    publicNetworkAccess: enablePublicNetworkAccess ? 'Enabled' : 'Disabled'
    networkAcls: {
      defaultAction: enablePublicNetworkAccess ? 'Allow' : 'Deny'
      bypass: 'AzureServices'
    }
  }
}

resource roleAssignment_foundry_keyVault_cryptoUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for reader in secretReadersGroups: {
    name: guid(keyVault.id, 'b86a8fe4-44ce-4948-aee5-eccb2c155cd7', reader)
    scope: keyVault
    properties: {
      roleDefinitionId: subscriptionResourceId(
        'Microsoft.Authorization/roleDefinitions',
        'b86a8fe4-44ce-4948-aee5-eccb2c155cd7'
      ) // Key Vault Secrets Officer
      principalId: reader
      principalType: 'Group'
    }
  }
]

// CosmosDB Account
resource cosmosDbAccount 'Microsoft.DocumentDB/databaseAccounts@2024-05-15' = {
  name: cosmosDbAccountName
  location: location
  tags: union(tags, { 'hidden-title': 'foundry state database' })
  kind: 'GlobalDocumentDB'
  properties: {
    databaseAccountOfferType: 'Standard'
    enableFreeTier: enableCosmosDbFreeTier
    publicNetworkAccess: enablePublicNetworkAccess ? 'Enabled' : 'Disabled'
    networkAclBypassResourceIds: enablePublicNetworkAccess ? [] : []
    consistencyPolicy: {
      defaultConsistencyLevel: 'Session'
    }
    locations: [
      {
        locationName: location
        failoverPriority: 0
        isZoneRedundant: false
      }
    ]
    capabilities: [
      {
        name: 'EnableServerless'
      }
    ]
    backupPolicy: {
      type: 'Periodic'
      periodicModeProperties: {
        backupIntervalInMinutes: 240
        backupRetentionIntervalInHours: 8
      }
    }
  }
}

// AI Search Service

// This will be used for the search service behind foundry IQ. This connects to the data sources to do the fetching and indexing.
resource foundryIqIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2025-01-31-preview' = {
  name: 'id-${foundryName}-iq'
  location: location
}

resource aiSearch 'Microsoft.Search/searchServices@2024-06-01-preview' = {
  name: aiSearchName
  location: location
  tags: union(tags, { 'hidden-title': 'requirements search index' })
  sku: {
    name: aiSearchSku
  }
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${foundryIqIdentity.id}': {}
    }
  }
  properties: {
    replicaCount: 1
    partitionCount: 1
    hostingMode: 'default'
    publicNetworkAccess: enablePublicNetworkAccess ? 'enabled' : 'disabled'
    authOptions: {
      aadOrApiKey: {
        aadAuthFailureMode: 'http401WithBearerChallenge'
      }
    }
    disableLocalAuth: false
    networkRuleSet: {
      bypass: 'AzureServices'
    }
  }
}

// Private Endpoint for Storage Account (blob, file, queue, table)
module storagePrivateEndpoint 'private-endpoint.bicep' = if (enableStoragePrivateEndpoint) {
  name: '${storageAccountName}-pe-deployment'
  params: {
    location: location
    privateEndpointName: 'pe-${storageAccountName}'
    targetResourceId: storageAccount.id
    targetResourceType: 'Microsoft.Storage/storageAccounts'
    groupIds: ['blob', 'file', 'queue', 'table']
    subnetId: privateEndpointSubnetId
    tags: tags
    enableDnsIntegration: true
    configureDns: true
  }
}

// Private Endpoint for Audio Storage Account (blob)
module audioStoragePrivateEndpoint 'private-endpoint.bicep' = if (enableAudioStoragePrivateEndpoint) {
  name: '${audioStorageAccountName}-pe-deployment'
  params: {
    location: location
    privateEndpointName: 'pe-${audioStorageAccountName}'
    targetResourceId: audioStorageAccount.id
    targetResourceType: 'Microsoft.Storage/storageAccounts'
    groupIds: ['blob']
    subnetId: privateEndpointSubnetId
    tags: tags
    enableDnsIntegration: true
    configureDns: true
  }
}

// Private Endpoint for Key Vault
module keyVaultPrivateEndpoint 'private-endpoint.bicep' = if (enableKeyVaultPrivateEndpoint) {
  name: '${keyVaultName}-pe-deployment'
  params: {
    location: location
    privateEndpointName: 'pe-${keyVaultName}'
    targetResourceId: keyVault.id
    targetResourceType: 'Microsoft.KeyVault/vaults'
    groupIds: ['vault']
    subnetId: privateEndpointSubnetId
    tags: tags
    enableDnsIntegration: true
    configureDns: true
  }
}

// Private Endpoint for CosmosDB
module cosmosDbPrivateEndpoint 'private-endpoint.bicep' = if (enableCosmosDbPrivateEndpoint) {
  name: '${cosmosDbAccountName}-pe-deployment'
  params: {
    location: location
    privateEndpointName: 'pe-${cosmosDbAccountName}'
    targetResourceId: cosmosDbAccount.id
    targetResourceType: 'Microsoft.DocumentDB/databaseAccounts'
    groupIds: ['Sql']
    subnetId: privateEndpointSubnetId
    tags: tags
    enableDnsIntegration: true
    configureDns: true
  }
}

// Private Endpoint for AI Search
module aiSearchPrivateEndpoint 'private-endpoint.bicep' = if (enableAiSearchPrivateEndpoint) {
  name: '${aiSearchName}-pe-deployment'
  params: {
    location: location
    privateEndpointName: 'pe-${aiSearchName}'
    targetResourceId: aiSearch.id
    targetResourceType: 'Microsoft.Search/searchServices'
    groupIds: ['searchService']
    subnetId: privateEndpointSubnetId
    tags: tags
    enableDnsIntegration: true
    configureDns: true
  }
}

// Outputs
output storageAccountName string = storageAccount.name
output storageAccountId string = storageAccount.id
output storageAccountPrimaryEndpoints object = storageAccount.properties.primaryEndpoints

output audioStorageAccountName string = audioStorageAccount.name
output audioStorageAccountId string = audioStorageAccount.id
output audioStorageAccountPrimaryEndpoints object = audioStorageAccount.properties.primaryEndpoints
output audioBlobContainerName string = audioContainer.name

output keyVaultName string = keyVault.name
output keyVaultId string = keyVault.id
output keyVaultUri string = keyVault.properties.vaultUri

output cosmosDbAccountName string = cosmosDbAccount.name
output cosmosDbAccountId string = cosmosDbAccount.id
output cosmosDbEndpoint string = cosmosDbAccount.properties.documentEndpoint

output aiSearchName string = aiSearch.name
output aiSearchId string = aiSearch.id
output aiSearchEndpoint string = 'https://${aiSearch.name}.search.windows.net'
output aiSearchPrincipalId string = foundryIqIdentity.properties.principalId
output foundryIqIdentityPrincipalId string = foundryIqIdentity.properties.principalId
output foundryIqIdentityResourceId string = foundryIqIdentity.id
output foundryIqIdentityClientId string = foundryIqIdentity.properties.clientId
