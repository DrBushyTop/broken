// Custom type for subnet configuration
@export()
type subnetType = {
  name: string
  addressPrefix: string
  delegations: resourceInput<'Microsoft.Network/virtualNetworks/subnets@2023-11-01'>.properties.delegations?
  serviceEndpoints: resourceInput<'Microsoft.Network/virtualNetworks/subnets@2023-11-01'>.properties.serviceEndpoints?
  privateEndpointNetworkPolicies: resourceInput<'Microsoft.Network/virtualNetworks/subnets@2023-11-01'>.properties.privateEndpointNetworkPolicies?
  privateLinkServiceNetworkPolicies: resourceInput<'Microsoft.Network/virtualNetworks/subnets@2023-11-01'>.properties.privateLinkServiceNetworkPolicies?
}

// Parameters
param location string = resourceGroup().location
param vnetName string
param addressPrefixes resourceInput<'Microsoft.Network/virtualNetworks@2023-11-01'>.properties.addressSpace.addressPrefixes

param subnets subnetType[]
param tags object = {}

// Virtual Network
resource vnet 'Microsoft.Network/virtualNetworks@2023-11-01' = {
  name: vnetName
  location: location
  tags: union(tags, { 'hidden-title': 'virtual network' })
  properties: {
    addressSpace: {
      addressPrefixes: addressPrefixes
    }
    subnets: [
      for subnet in subnets: {
        name: subnet.name
        properties: {
          addressPrefix: subnet.addressPrefix
          delegations: subnet.?delegations ?? []
          serviceEndpoints: subnet.?serviceEndpoints ?? []
          privateEndpointNetworkPolicies: subnet.?privateEndpointNetworkPolicies ?? 'Disabled'
          privateLinkServiceNetworkPolicies: subnet.?privateLinkServiceNetworkPolicies ?? 'Enabled'
        }
      }
    ]
  }
}

// Outputs
output vnetId string = vnet.id
output vnetName string = vnet.name
output subnetIds array = [
  for (subnet, i) in subnets: {
    name: subnet.name
    id: vnet.properties.subnets[i].id
  }
]
