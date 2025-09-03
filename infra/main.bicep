@description('Location for Admin resources')
param location string = 'eastus'

@description('Short name prefix for resource names')
param namePrefix string = 'cwydadmin'

@description('Tags to apply')
param tags object = {}

@description('Tenant ID for Entra ID')
param tenantId string

@description('API app registration clientId (GUID)')
param apiAppClientId string

@description('Application ID URI for the API, e.g. api://<api-app-id>')
param apiAppIdUri string

// -------- Existing PrivateGPT Storage inputs --------
@description('Subscription id that hosts the existing Storage account')
param existingStorageSubscriptionId string

@description('Resource group name that hosts the existing Storage account')
param existingStorageResourceGroup string

@description('Existing Storage account name (example: stvcpeza55eurge)')
param existingStorageAccountName string = 'stvcpeza55eurge'

@description('Existing Storage container name (example: content)')
param existingStorageContainerName string = 'content'

// -------- Optional: wire existing Azure AI Search too --------
@description('If true, grant Search Index Data Contributor to the API and emit settings')
param enableExistingSearch bool = true

@description('Existing Search subscription id (leave blank to use current subscription)')
param existingSearchSubscriptionId string = ''

@description('Existing Search resource group (leave blank to use current RG)')
param existingSearchResourceGroup string = ''

@description('Existing Search service name')
param existingSearchServiceName string = 'gptkb-vcpeza55eurge'

@description('Existing Search index name')
param existingSearchIndexName string = '<SET_YOUR_INDEX_NAME>'

// ========== Deploy Admin API ==========
module api 'modules/admin-api.bicep' = {
  name: '${namePrefix}-api'
  params: {
    namePrefix: namePrefix
    location: location
    tags: tags
    tenantId: tenantId
    apiAppClientId: apiAppClientId
    apiAppIdUri: apiAppIdUri
  }
}

// ========== Role assignment: Storage Blob Data Contributor ==========
var blobContributorRoleId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', 'ba92f5b4-2d11-453d-a403-e96b0029c9fe')

// Reference existing Storage in another subscription/RG
resource stg 'Microsoft.Storage/storageAccounts@2023-01-01' existing = {
  scope: resourceGroup(existingStorageSubscriptionId, existingStorageResourceGroup)
  name: existingStorageAccountName
}

// Assign role at the Storage RG scope via module (avoids cross-scope errors)
module stgRole 'modules/role-assign-rg.bicep' = {
  name: '${namePrefix}-stg-role'
  scope: resourceGroup(existingStorageSubscriptionId, existingStorageResourceGroup)
  params: {
    principalId: api.outputs.principalId
    roleDefinitionId: blobContributorRoleId
    nameSeed: 'blob-data-contributor'
  }
}

// ========== Optional: Search wiring ==========
var searchRoleId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '7ca78c08-252a-4471-8644-bb5ff32d4ba0')

var searchSubForScope = existingSearchSubscriptionId == '' ? subscription().subscriptionId : existingSearchSubscriptionId
var searchRgForScope  = existingSearchResourceGroup  == '' ? resourceGroup().name             : existingSearchResourceGroup

resource search 'Microsoft.Search/searchServices@2023-11-01' existing = if (enableExistingSearch) {
  scope: resourceGroup(searchSubForScope, searchRgForScope)
  name: existingSearchServiceName
}

module searchRole 'modules/role-assign-rg.bicep' = if (enableExistingSearch) {
  name: '${namePrefix}-search-role'
  scope: resourceGroup(searchSubForScope, searchRgForScope)
  params: {
    principalId: api.outputs.principalId
    roleDefinitionId: searchRoleId
    nameSeed: 'search-index-data-contributor'
  }
}

// ========== Deploy Admin SPA ==========
module spa 'modules/admin-spa.bicep' = {
  name: '${namePrefix}-spa'
  params: {
    namePrefix: namePrefix
    location: location
    tags: tags
    // admin-spa.bicep may not use this param directly; it's wired later in postprovision
    apiBaseUrl: api.outputs.url
  }
}

// ========== Outputs (used by postprovision hook) ==========
output apiName string = api.outputs.name
output apiUrl string = api.outputs.url
output spaName string = spa.outputs.name
output storageAccountName string = existingStorageAccountName
output storageContainerName string = existingStorageContainerName
output searchServiceName string = existingSearchServiceName
output searchIndexName string = existingSearchIndexName

