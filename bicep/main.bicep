import { subnetType } from 'modules/vnet.bicep'
import { modelDeploymentType } from 'modules/foundry.bicep'

targetScope = 'resourceGroup'

@description('Location for all resources')
param location string = 'swedencentral'

@description('Environment name (e.g., dev, test, prod)')
param environment string = 'dev'

@description('app short name for resource naming')
param appShortName string = 'reqsrch'

@description('VNet address prefixes')
param vnetAddressPrefixes array = ['192.168.0.0/16']

param buildId string = utcNow()

type orderedSubnetType = {
  default: subnetType
  privateEndpoints: subnetType
  capabilityHosts: subnetType
}

@description('Subnet configurations - must contain exactly 3 subnets default, private-endpoints, capability-hosts')
param subnets orderedSubnetType = {
  default: {
    name: 'default'
    addressPrefix: '192.168.0.0/24'
  }
  privateEndpoints: {
    name: 'private-endpoints'
    addressPrefix: '192.168.1.0/24'
    privateEndpointNetworkPolicies: 'Disabled'
  }
  capabilityHosts: {
    name: 'capability-hosts'
    addressPrefix: '192.168.2.0/24'
    privateEndpointNetworkPolicies: 'Disabled'
    delegations: [
      {
        name: 'Microsoft.App.environment'
        properties: { serviceName: 'Microsoft.App/environments' }
      }
    ]
  }
}

@description('Storage Account SKU')
param storageAccountSku resourceInput<'Microsoft.Storage/storageAccounts@2023-01-01'>.sku.name = 'Standard_LRS'

@description('Audio Storage Account SKU')
param audioStorageAccountSku resourceInput<'Microsoft.Storage/storageAccounts@2023-01-01'>.sku.name = 'Standard_LRS'

@description('Key Vault SKU')
param keyVaultSku resourceInput<'Microsoft.KeyVault/vaults@2023-07-01'>.properties.sku.name = 'standard'

@description('AI Search SKU. Should not be basic as we need to support private endpoints.')
param aiSearchSku resourceInput<'Microsoft.Search/searchServices@2024-06-01-preview'>.sku.name = 'standard'

@description('Enable CosmosDB free tier')
param enableCosmosDbFreeTier bool = true

@description('Enable public network access for supporting services (storage, keyvault, cosmosdb, aisearch) - used for troubleshooting in dev')
param enableSupportingServicesPublicNetworkAccess bool = false

@description('Enable public network access for foundry - used for troubleshooting and dev')
param enableFoundryPublicNetworkAccess bool = false

@description('Enable private networking components (private DNS zones and private endpoints)')
param enableNetworking bool = true

@description('Enable deployment of Foundry capability hosts and related resources')
param enableCapabilityHosts bool = true

@description('Array of model deployments to create in foundry - SKU limited to Standard or DataZoneStandard')
param modelDeployments modelDeploymentType[] = []

type blobKnowledgeSourceConfig = {
  @description('Description of the knowledge source')
  description: string?

  @description('Resource ID of the storage account hosting the container')
  storageAccountResourceId: string

  @description('Name of the blob container')
  containerName: string
}

type knowledgeSourcesConfig = {
  @description('Knowledge source configurations for blob containers')
  blobContainers: blobKnowledgeSourceConfig[]
}

@description('Object IDs of groups to be assigned as Foundry project owners. Only group object IDs are supported. Owners will be granted both Azure AI Account Owner and Azure AI User roles at project scope, and Search Index Data Reader role on the Azure AI Search service.')
param foundryProjectOwners array = []

@description('Object IDs of groups to be assigned as Foundry project users. Only group object IDs are supported. Users will be granted Azure AI User role at project scope.')
param foundryProjectUsers array = []

// Dev-only naming for this support environment
var naming = {
  logAnalytics: 'log-${appShortName}-${environment}-${uniqueString(resourceGroup().id)}'
  appInsights: 'appi-${appShortName}-${environment}-${uniqueString(resourceGroup().id)}'
  vnet: 'vnet-${appShortName}-${environment}-${uniqueString(resourceGroup().id)}'
  storageAccount: 'st${appShortName}${environment}${take(uniqueString(resourceGroup().id), 6)}'
  audioStorageAccount: 'staudio${environment}${take(uniqueString(resourceGroup().id), 8)}'
  keyVault: 'kv${appShortName}${environment}${take(uniqueString(resourceGroup().id), 3)}'
  cosmosDb: 'cosmos-${appShortName}-${environment}-${uniqueString(resourceGroup().id)}'
  aiSearch: 'srch-${appShortName}-${environment}-${take(uniqueString(resourceGroup().id), 8)}'
  foundry: 'foundry-${appShortName}-${environment}-${uniqueString(resourceGroup().id)}'
}

module vnet 'modules/vnet.bicep' = {
  name: 'vnet-deployment-${buildId}'
  params: {
    location: location
    vnetName: naming.vnet
    addressPrefixes: vnetAddressPrefixes
    subnets: [
      subnets.default
      subnets.privateEndpoints
      subnets.capabilityHosts
    ]
    tags: {
      'hidden-title': 'virtual network'
      environment: environment
    }
  }
}

module foundrySupportingResources 'modules/foundry-supporting.bicep' = {
  name: 'foundry-supporting-deployment'
  params: {
    location: location
    storageAccountName: naming.storageAccount
    storageAccountSku: storageAccountSku
    audioStorageAccountName: naming.audioStorageAccount
    audioStorageAccountSku: audioStorageAccountSku
    keyVaultName: naming.keyVault
    keyVaultSku: keyVaultSku
    secretReadersGroups: foundryProjectOwners
    cosmosDbAccountName: naming.cosmosDb
    enableCosmosDbFreeTier: enableCosmosDbFreeTier
    aiSearchName: naming.aiSearch
    foundryName: naming.foundry
    aiSearchSku: aiSearchSku
    privateEndpointSubnetId: vnet.outputs.subnetIds[1].id // private-endpoints subnet
    enableStoragePrivateEndpoint: enableNetworking
    enableAudioStoragePrivateEndpoint: enableNetworking
    enableKeyVaultPrivateEndpoint: enableNetworking
    enableCosmosDbPrivateEndpoint: enableNetworking
    enableAiSearchPrivateEndpoint: enableNetworking
    enablePublicNetworkAccess: enableSupportingServicesPublicNetworkAccess
    tags: {
      'hidden-title': 'foundry supporting resources'
      environment: environment
    }
  }
}

module telemetry 'modules/telemetry.bicep' = {
  name: 'telemetry-deployment-${buildId}'
  params: {
    location: location
    logAnalyticsName: naming.logAnalytics
    appInsightsName: naming.appInsights
    logAnalyticsSku: 'PerGB2018'
    retentionInDays: 30
  }
}

module foundry 'modules/foundry.bicep' = {
  name: 'foundry-deployment-${buildId}'
  params: {
    foundryName: naming.foundry
    location: location
    environment: environment
    foundryBaseStorageAccountResourceId: foundrySupportingResources.outputs.storageAccountId
    foundryAudioStorageAccountResourceId: foundrySupportingResources.outputs.audioStorageAccountId
    foundryCosmosDbAccountResourceId: foundrySupportingResources.outputs.cosmosDbAccountId
    foundryAiSearchResourceId: foundrySupportingResources.outputs.aiSearchId
    foundryKeyVaultResourceId: foundrySupportingResources.outputs.keyVaultId
    foundryAppInsightsResourceId: telemetry.outputs.appInsightsId
    foundryCapabilityHostSubnetResourceId: vnet.outputs.subnetIds[2].id // capability-hosts subnet
    privateEndpointSubnetId: enableNetworking ? vnet.outputs.subnetIds[1].id : '' // private-endpoints subnet
    enableFoundryPrivateEndpoint: enableNetworking
    enablePublicNetworkAccess: enableFoundryPublicNetworkAccess
    enableCapabilityHosts: enableCapabilityHosts
    modelDeployments: modelDeployments
    foundryIqIdentityPrincipalId: foundrySupportingResources.outputs.foundryIqIdentityPrincipalId
    foundryProjectOwners: foundryProjectOwners
    foundryProjectUsers: foundryProjectUsers
    tags: {
      'hidden-title': 'Azure AI Foundry account'
      environment: environment
    }
  }
}

// Outputs
output logAnalyticsName string = telemetry.outputs.logAnalyticsName
output logAnalyticsId string = telemetry.outputs.logAnalyticsId
output appInsightsName string = telemetry.outputs.appInsightsName
output appInsightsId string = telemetry.outputs.appInsightsId
output appInsightsConnectionString string = telemetry.outputs.appInsightsConnectionString

output vnetId string = vnet.outputs.vnetId
output vnetName string = vnet.outputs.vnetName
output subnetIds array = vnet.outputs.subnetIds

output storageAccountName string = foundrySupportingResources.outputs.storageAccountName
output storageAccountId string = foundrySupportingResources.outputs.storageAccountId

output audioStorageAccountName string = foundrySupportingResources.outputs.audioStorageAccountName
output audioStorageAccountId string = foundrySupportingResources.outputs.audioStorageAccountId
output audioBlobContainerName string = foundrySupportingResources.outputs.audioBlobContainerName

output keyVaultName string = foundrySupportingResources.outputs.keyVaultName
output keyVaultId string = foundrySupportingResources.outputs.keyVaultId
output keyVaultUri string = foundrySupportingResources.outputs.keyVaultUri

output cosmosDbAccountName string = foundrySupportingResources.outputs.cosmosDbAccountName
output cosmosDbAccountId string = foundrySupportingResources.outputs.cosmosDbAccountId
output cosmosDbEndpoint string = foundrySupportingResources.outputs.cosmosDbEndpoint

output aiSearchName string = foundrySupportingResources.outputs.aiSearchName
output aiSearchId string = foundrySupportingResources.outputs.aiSearchId
output aiSearchEndpoint string = foundrySupportingResources.outputs.aiSearchEndpoint
output aiSearchPrincipalId string = foundrySupportingResources.outputs.aiSearchPrincipalId

output foundryName string = foundry.outputs.foundryName
output foundryResourceId string = foundry.outputs.foundryResourceId
output projectName string = foundry.outputs.projectName
output projectResourceId string = foundry.outputs.projectResourceId
output foundryIdentityResourceId string = foundry.outputs.foundryIdentityResourceId
output foundryIdentityPrincipalId string = foundry.outputs.foundryIdentityPrincipalId
output projectIdentityPrincipalId string = foundry.outputs.projectIdentityPrincipalId
output foundryCapabilityHostResourceId string = foundry.outputs.capabilityHostResourceId
