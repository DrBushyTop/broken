@description('Name of the Foundry account')
param accountName string

@description('Name of the project')
param projectName string

@description('Name of the base storage connection')
param baseStorageConnectionName string

@description('Name of the AI Search connection')
param aiSearchConnectionName string

@description('Name of the Cosmos DB connection')
param cosmosDbConnectionName string

@description('Name of the capability host')
param capabilityHostName string = 'project-capability-host'

resource account 'Microsoft.CognitiveServices/accounts@2025-10-01-preview' existing = {
  name: accountName
}

resource project 'Microsoft.CognitiveServices/accounts/projects@2025-10-01-preview' existing = {
  name: projectName
  parent: account
}

@onlyIfNotExists()
resource projectCapabilityHost 'Microsoft.CognitiveServices/accounts/projects/capabilityHosts@2025-10-01-preview' = {
  name: capabilityHostName
  parent: project
  properties: {
    capabilityHostKind: 'Agents'
    storageConnections: [
      baseStorageConnectionName
    ]
    vectorStoreConnections: [
      aiSearchConnectionName
    ]
    threadStorageConnections: [
      cosmosDbConnectionName
    ]
  }
}

output capabilityHostName string = projectCapabilityHost.name
output capabilityHostResourceId string = projectCapabilityHost.id
