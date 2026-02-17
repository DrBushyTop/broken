using './main.bicep'

// Development environment configuration with public network access enabled for troubleshooting

param environment = 'dev'
param enableSupportingServicesPublicNetworkAccess = true
param enableFoundryPublicNetworkAccess = true
param enableNetworking = false
param appShortName = 'demo123'

param enableCapabilityHosts = false

param location = 'swedencentral'

param aiSearchSku = 'basic'

// Model deployments configuration
// Note: SKU is limited to Standard or DataZoneStandard
param modelDeployments = [
  // {
  //   name: 'gpt-5'
  //   model: {
  //     format: 'OpenAI'
  //     name: 'gpt-5.1'
  //     version: '2025-11-13'
  //   }
  //   sku: {
  //     name: 'DataZoneStandard'
  //     capacity: 50
  //   }
  // }
  {
    name: 'gpt-5-mini'
    model: {
      format: 'OpenAI'
      name: 'gpt-5-mini'
      version: '2025-08-07'
    }
    sku: {
      name: 'DataZoneStandard'
      capacity: 100
    }
  }
  {
    name: 'text-embedding-3-large'
    model: {
      format: 'OpenAI'
      name: 'text-embedding-3-large'
      version: '1'
    }
    sku: {
      name: 'Standard'
      capacity: 100
    }
  }
]

// You can override other parameters here as needed for dev environment
// param storageAccountSku = 'Standard_LRS'
// param enableCosmosDbFreeTier = true
