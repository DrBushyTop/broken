@export()
type modelDeploymentType = {
  name: string
  model: resourceInput<'Microsoft.CognitiveServices/accounts/deployments@2025-10-01-preview'>.properties.model
  sku: {
    @description('SKU name - limited to Standard or DataZoneStandard')
    name: 'Standard' | 'DataZoneStandard'
    @description('Capacity for the deployment')
    capacity: int
  }
}

param foundryName string
param location string
param environment string
param foundryBaseStorageAccountResourceId string
param foundryAudioStorageAccountResourceId string
param foundryCosmosDbAccountResourceId string
param foundryAiSearchResourceId string
param foundryKeyVaultResourceId string
param foundryAppInsightsResourceId string
param foundryCapabilityHostSubnetResourceId string
param foundryIqIdentityPrincipalId string
param tags object = {}

@description('Enable deployment of capability hosts and related resources')
param enableCapabilityHosts bool = true

@description('The resource ID of the subnet for private endpoints')
param privateEndpointSubnetId string = ''

@description('Enable private endpoint for Foundry (Cognitive Services)')
param enableFoundryPrivateEndpoint bool = true

@description('Enable public network access for foundry')
param enablePublicNetworkAccess bool = false

@description('Array of model deployments to create')
param modelDeployments modelDeploymentType[]

@description('Object IDs of groups to be assigned as project owners. Only group object IDs are supported.')
param foundryProjectOwners array = []

@description('Object IDs of groups to be assigned as project users. Only group object IDs are supported.')
param foundryProjectUsers array = []

var projectName = '${foundryName}-proj'

// This is used for both the account and project for now
resource foundryIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2025-01-31-preview' = {
  name: 'id-${foundryName}'
  location: location
}

resource foundry 'Microsoft.CognitiveServices/accounts@2025-10-01-preview' = {
  name: foundryName
  location: location
  tags: union(tags, { 'hidden-title': 'Azure AI Foundry account' })
  sku: {
    name: 'S0'
  }
  kind: 'AIServices'
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${foundryIdentity.id}': {}
    }
  }
  properties: {
    ...(environment == 'dev' ? { customSubDomainName: toLower(foundryName) } : {})
    encryption: {
      keySource: 'Microsoft.CognitiveServices'
    }
    defaultProject: projectName
    publicNetworkAccess: enablePublicNetworkAccess ? 'Enabled' : 'Disabled'
    networkAcls: {
      defaultAction: enablePublicNetworkAccess ? 'Allow' : 'Deny'
    } // TODO: configure once known

    allowProjectManagement: true
    storedCompletionsDisabled: false
    userOwnedStorage: [
      {
        identityClientId: foundryIdentity.properties.clientId
        resourceId: foundryBaseStorageAccountResourceId
      }
    ]

    ...(enableCapabilityHosts
      ? {
          networkInjections: [
            {
              scenario: 'agent'
              subnetArmId: foundryCapabilityHostSubnetResourceId
              useMicrosoftManagedNetwork: false
            }
          ]
        }
      : {})
  }
}

// Private Endpoint for Foundry (Cognitive Services)
module foundryPrivateEndpoint 'private-endpoint.bicep' = if (enableFoundryPrivateEndpoint && !empty(privateEndpointSubnetId)) {
  name: '${foundryName}-pe-deployment'
  params: {
    location: location
    privateEndpointName: 'pe-${foundryName}'
    targetResourceId: foundry.id
    targetResourceType: 'Microsoft.CognitiveServices/accounts'
    // Foundry samples use groupIds: ['account'] for the PE connection, but the DNS zone group must include
    // privatelink.cognitiveservices.azure.com + privatelink.openai.azure.com + privatelink.services.ai.azure.com
    groupIds: ['account']
    subnetId: privateEndpointSubnetId
    tags: tags
    enableDnsIntegration: true
    configureDns: true
  }
}

resource defaultProject 'Microsoft.CognitiveServices/accounts/projects@2025-10-01-preview' = {
  parent: foundry
  name: projectName
  location: location
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${foundryIdentity.id}': {}
    }
  }
  properties: {
    displayName: projectName
    description: 'Default project created with the resource'
  }

  // Account level stuff, shared by the projects
  resource connection_foundryBaseStorage 'connections@2025-10-01-preview' = {
    name: '${projectName}-userowned-existing'
    properties: {
      category: 'AzureStorageAccount'
      target: foundryBaseStorage.properties.primaryEndpoints.blob
      authType: 'AAD'
      isSharedToAll: true
      metadata: {
        ApiType: 'Azure'
        ResourceId: foundryBaseStorageAccountResourceId
      }
    }
  }

  resource connection_foundryAudioStorage 'connections@2025-10-01-preview' = {
    name: '${projectName}-audio-storage'
    properties: {
      category: 'AzureStorageAccount'
      target: foundryAudioStorage.properties.primaryEndpoints.blob
      authType: 'AAD'
      isSharedToAll: true
      metadata: {
        ApiType: 'Azure'
        ResourceId: foundryAudioStorageAccountResourceId
      }
    }
  }

  resource connection_foundryAppInsights 'connections@2025-10-01-preview' = {
    name: '${projectName}-appinsights'
    properties: {
      category: 'AppInsights'
      target: foundryAppInsights.id
      authType: 'ApiKey'
      isSharedToAll: true
      credentials: {
        key: foundryAppInsights.properties.InstrumentationKey
      }
      metadata: {
        ApiType: 'Azure'
        ResourceId: foundryAppInsightsResourceId
      }
    }
  }

  resource connection_foundryAiSearch 'connections@2025-10-01-preview' = {
    name: '${projectName}-aisearch'
    properties: {
      category: 'CognitiveSearch'
      target: 'https://${foundryAiSearch.name}.search.windows.net'
      authType: 'AAD'
      isSharedToAll: true
      metadata: {
        ApiType: 'Azure'
        ResourceId: foundryAiSearchResourceId
      }
    }
  }

  resource connection_foundryCosmosDb 'connections@2025-10-01-preview' = {
    name: '${projectName}-cosmosdb'
    properties: {
      category: 'CosmosDB'
      target: foundryCosmosDb.properties.documentEndpoint
      authType: 'AAD'
      isSharedToAll: true
      metadata: {
        ApiType: 'Azure'
        ResourceId: foundryCosmosDbAccountResourceId
      }
    }
  }
}

// Reference to existing storage accounts for connections
var foundryBaseStorageAccountName = last(split(foundryBaseStorageAccountResourceId, '/'))
resource foundryBaseStorage 'Microsoft.Storage/storageAccounts@2025-06-01' existing = {
  name: foundryBaseStorageAccountName
}

var foundryAudioStorageAccountName = last(split(foundryAudioStorageAccountResourceId, '/'))
resource foundryAudioStorage 'Microsoft.Storage/storageAccounts@2025-06-01' existing = {
  name: foundryAudioStorageAccountName
}

// Reference to existing resources for connections
var foundryKeyVaultName = last(split(foundryKeyVaultResourceId, '/'))
resource foundryKeyVault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: foundryKeyVaultName
}

var foundryAppInsightsName = last(split(foundryAppInsightsResourceId, '/'))
resource foundryAppInsights 'Microsoft.Insights/components@2020-02-02' existing = {
  name: foundryAppInsightsName
}

var foundryAiSearchName = last(split(foundryAiSearchResourceId, '/'))
resource foundryAiSearch 'Microsoft.Search/searchServices@2025-02-01-preview' existing = {
  name: foundryAiSearchName
}

var foundryCosmosDbAccountName = last(split(foundryCosmosDbAccountResourceId, '/'))
resource foundryCosmosDb 'Microsoft.DocumentDB/databaseAccounts@2024-05-15' existing = {
  name: foundryCosmosDbAccountName
}

// Role assignments for Foundry identity on Key Vault
resource roleAssignment_foundry_keyVault_secretsUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundryKeyVault.id, 'b86a8fe4-44ce-4948-aee5-eccb2c155cd7', foundry.id)
  scope: foundryKeyVault
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      'b86a8fe4-44ce-4948-aee5-eccb2c155cd7'
    ) // Key Vault Crypto Service Encryption User
    principalId: foundryIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

resource roleAssignment_foundry_keyVault_cryptoUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundryKeyVault.id, 'f25e0fa2-a7c8-4377-a976-54943a77a395', foundry.id)
  scope: foundryKeyVault
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      'f25e0fa2-a7c8-4377-a976-54943a77a395'
    ) // Key Vault Reader
    principalId: foundryIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

// Role assignments for Project identity on Storage
resource roleAssignment_project_baseStorage_blobContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundryBaseStorage.id, 'ba92f5b4-2d11-453d-a403-e96b0029c9fe', defaultProject.id)
  scope: foundryBaseStorage
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      'ba92f5b4-2d11-453d-a403-e96b0029c9fe'
    ) // Storage Blob Data Contributor
    principalId: foundryIdentity.properties.principalId // Project identity in this case
    principalType: 'ServicePrincipal'
  }
}

resource roleAssignment_project_baseStorage_queueContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundryBaseStorage.id, '974c5e8b-45b9-4653-ba55-5f855dd0fb88', defaultProject.id)
  scope: foundryBaseStorage
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      '974c5e8b-45b9-4653-ba55-5f855dd0fb88'
    ) // Storage Queue Data Contributor
    principalId: foundryIdentity.properties.principalId // Project identity in this case
    principalType: 'ServicePrincipal'
  }
}

resource roleAssignment_project_baseStorage_tableContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundryBaseStorage.id, 'b7e6dc6d-f1e8-4753-8033-0f276bb0955b', defaultProject.id)
  scope: foundryBaseStorage
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      'b7e6dc6d-f1e8-4753-8033-0f276bb0955b'
    ) // Storage Table Data Contributor
    principalId: foundryIdentity.properties.principalId // Project identity in this case
    principalType: 'ServicePrincipal'
  }
}

// Role assignments for Project identity on AI Search
resource roleAssignment_project_aiSearch_indexContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundryAiSearch.id, '8ebe5a00-799e-43f5-93ac-243d3dce84a7', defaultProject.id)
  scope: foundryAiSearch
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      '8ebe5a00-799e-43f5-93ac-243d3dce84a7'
    ) // Search Index Data Contributor
    principalId: foundryIdentity.properties.principalId // Project identity in this case
    principalType: 'ServicePrincipal'
  }
}

resource roleAssignment_project_aiSearch_serviceContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundryAiSearch.id, '7ca78c08-252a-4471-8644-bb5ff32d4ba0', defaultProject.id)
  scope: foundryAiSearch
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      '7ca78c08-252a-4471-8644-bb5ff32d4ba0'
    ) // Search Service Contributor
    principalId: foundryIdentity.properties.principalId // Project identity in this case
    principalType: 'ServicePrincipal'
  }
}

// Role assignments for Project identity on Cosmos DB
resource roleAssignment_project_cosmosDb_contributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundryCosmosDb.id, '230815da-be43-4aae-9cb4-875f7bd000aa', defaultProject.id)
  scope: foundryCosmosDb
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      '230815da-be43-4aae-9cb4-875f7bd000aa'
    ) // Cosmos DB Account Reader Role
    principalId: foundryIdentity.properties.principalId // Project identity in this case
    principalType: 'ServicePrincipal'
  }
}

resource roleAssignment_project_cosmosDb_dataContributor 'Microsoft.DocumentDB/databaseAccounts/sqlRoleAssignments@2024-05-15' = {
  name: guid(foundryCosmosDb.id, '00000000-0000-0000-0000-000000000002', defaultProject.id)
  parent: foundryCosmosDb
  properties: {
    roleDefinitionId: resourceId(
      'Microsoft.DocumentDB/databaseAccounts/sqlRoleDefinitions',
      foundryCosmosDb.name,
      '00000000-0000-0000-0000-000000000002'
    )
    principalId: foundryIdentity.properties.principalId // Project identity in this case
    scope: foundryCosmosDb.id
  }
}

resource roleAssignment_project_cosmosDb_monitoring 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundryCosmosDb.id, '5bd9cd88-fe45-4216-938b-f97437e15450', defaultProject.id)
  scope: foundryCosmosDb
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      '5bd9cd88-fe45-4216-938b-f97437e15450'
    ) // Monitoring Reader
    principalId: foundryIdentity.properties.principalId // Project identity in this case
    principalType: 'ServicePrincipal'
  }
}

// Model deployments with batch size 1 to deploy sequentially
// SKU is limited to Standard or DataZoneStandard
@batchSize(1)
resource modelDeployment 'Microsoft.CognitiveServices/accounts/deployments@2025-10-01-preview' = [
  for deployment in modelDeployments: {
    parent: foundry
    name: deployment.name
    sku: deployment.sku
    properties: {
      model: deployment.model
    }
  }
]

module projecCapabilityHost 'project-capability-host.bicep' = if (enableCapabilityHosts) {
  params: {
    accountName: foundry.name
    aiSearchConnectionName: defaultProject::connection_foundryAiSearch.name
    baseStorageConnectionName: defaultProject::connection_foundryBaseStorage.name
    cosmosDbConnectionName: defaultProject::connection_foundryCosmosDb.name
    projectName: defaultProject.name
  }
}

// Format workspace ID to extract GUID
module formatWorkspaceId 'format-workspace-id.bicep' = {
  name: 'format-workspace-id-deployment'
  params: {
    #disable-next-line BCP053
    projectWorkspaceId: defaultProject.properties.internalId
  }
}

// RBAC for auto-created storage containers (post-capability-host) (already set at account level here)
// module storageContainerRbac 'storage-container-rbac.bicep' = {
//   name: 'storage-container-rbac-deployment'
//   params: {
//     workspaceId: formatWorkspaceId.outputs.workspaceIdGuid
//     aiProjectPrincipalId: foundryIdentity.properties.principalId
//     storageName: foundryBaseStorage.name
//   }
//   dependsOn: [
//     projecCapabilityHost
//   ]
// }

// RBAC for auto-created Cosmos DB containers (post-capability-host)
module cosmosContainerRbac 'cosmos-container-rbac.bicep' = if (enableCapabilityHosts) {
  name: 'cosmos-container-rbac-deployment'
  params: {
    cosmosAccountName: foundryCosmosDb.name
    projectWorkspaceId: formatWorkspaceId.outputs.workspaceIdGuid
    projectPrincipalId: foundryIdentity.properties.principalId
  }
}

// Role assignment for Foundry IQ identity to call LLM models
resource roleAssignment_foundryIq_llmcaller 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundry.id, '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd', foundryIqIdentityPrincipalId)
  scope: foundry
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd'
    ) // Cognitive Services OpenAI User
    principalId: foundryIqIdentityPrincipalId
    principalType: 'ServicePrincipal'
  }
}

resource roleAssignment_foundryIq_foundryUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(foundry.id, 'a97b65f3-24c7-4388-baec-2e87135dc908', foundryIqIdentityPrincipalId)
  scope: foundry
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      'a97b65f3-24c7-4388-baec-2e87135dc908'
    ) // Cognitive Services User
    principalId: foundryIqIdentityPrincipalId
    principalType: 'ServicePrincipal'
  }
}

// Role assignments for project owners - Azure AI Account Owner (project scope)
resource roleAssignment_projectOwners_accountOwner 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for owner in foundryProjectOwners: {
    name: guid(defaultProject.id, 'e47c6f54-e4a2-4754-9501-8e0985b135e1', owner)
    scope: defaultProject
    properties: {
      roleDefinitionId: subscriptionResourceId(
        'Microsoft.Authorization/roleDefinitions',
        'e47c6f54-e4a2-4754-9501-8e0985b135e1'
      ) // Azure AI Account Owner
      principalId: owner
      principalType: 'Group'
    }
  }
]

// Role assignments for project owners - Azure AI User (project scope)
resource roleAssignment_projectOwners_aiUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for owner in foundryProjectOwners: {
    name: guid(defaultProject.id, '53ca6127-db72-4b80-b1b0-d745d6d5456d', owner)
    scope: defaultProject
    properties: {
      roleDefinitionId: subscriptionResourceId(
        'Microsoft.Authorization/roleDefinitions',
        '53ca6127-db72-4b80-b1b0-d745d6d5456d'
      ) // Azure AI User
      principalId: owner
      principalType: 'Group'
    }
  }
]

// Role assignments for project owners - Azure AI User (account scope)
resource roleAssignment_projectOwners_account_aiUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for owner in foundryProjectOwners: {
    name: guid(foundry.id, '53ca6127-db72-4b80-b1b0-d745d6d5456d', owner)
    scope: foundry
    properties: {
      roleDefinitionId: subscriptionResourceId(
        'Microsoft.Authorization/roleDefinitions',
        '53ca6127-db72-4b80-b1b0-d745d6d5456d'
      ) // Azure AI User
      principalId: owner
      principalType: 'Group'
    }
  }
]

// Role assignments for project owners - Search Index Data Reader (AI Search scope)
resource roleAssignment_projectOwners_aiSearch_dataReader 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for owner in foundryProjectOwners: {
    name: guid(foundryAiSearch.id, '1407120a-92aa-4202-b7e9-c0e197c71c8f', owner)
    scope: foundryAiSearch
    properties: {
      roleDefinitionId: subscriptionResourceId(
        'Microsoft.Authorization/roleDefinitions',
        '1407120a-92aa-4202-b7e9-c0e197c71c8f'
      ) // Search Index Data Reader
      principalId: owner
      principalType: 'Group'
    }
  }
]

// Role assignments for project users - Azure AI User (project scope)
resource roleAssignment_projectUsers_aiUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for user in foundryProjectUsers: {
    name: guid(defaultProject.id, '53ca6127-db72-4b80-b1b0-d745d6d5456d', user)
    scope: defaultProject
    properties: {
      roleDefinitionId: subscriptionResourceId(
        'Microsoft.Authorization/roleDefinitions',
        '53ca6127-db72-4b80-b1b0-d745d6d5456d'
      ) // Azure AI User
      principalId: user
      principalType: 'Group'
    }
  }
]

// Role assignments for project users - Azure AI User (account scope)
resource roleAssignment_projectUsers_account_aiUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = [
  for user in foundryProjectUsers: {
    name: guid(foundry.id, '53ca6127-db72-4b80-b1b0-d745d6d5456d', user)
    scope: foundry
    properties: {
      roleDefinitionId: subscriptionResourceId(
        'Microsoft.Authorization/roleDefinitions',
        '53ca6127-db72-4b80-b1b0-d745d6d5456d'
      ) // Azure AI User
      principalId: user
      principalType: 'Group'
    }
  }
]

output foundryResourceId string = foundry.id
output foundryName string = foundry.name
output projectResourceId string = defaultProject.id
output projectName string = defaultProject.name
output foundryIdentityResourceId string = foundryIdentity.id
output foundryIdentityPrincipalId string = foundryIdentity.properties.principalId
output projectIdentityPrincipalId string = foundryIdentity.properties.principalId // Project identity in this case

#disable-next-line BCP053
output projectWorkspaceId string = defaultProject.properties.internalId

// Output connection names for use in project capability host
output baseStorageConnectionName string = defaultProject::connection_foundryBaseStorage.name
output audioStorageConnectionName string = defaultProject::connection_foundryAudioStorage.name
output aiSearchConnectionName string = defaultProject::connection_foundryAiSearch.name
output cosmosDbConnectionName string = defaultProject::connection_foundryCosmosDb.name
output appInsightsConnectionName string = defaultProject::connection_foundryAppInsights.name
output capabilityHostResourceId string = enableCapabilityHosts
  ? resourceId(
      'Microsoft.CognitiveServices/accounts/projects/capabilityHosts',
      foundry.name,
      projectName,
      'project-capability-host'
    )
  : ''
