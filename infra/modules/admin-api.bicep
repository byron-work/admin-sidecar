param namePrefix string
param location string
param tags object
param tenantId string
param apiAppClientId string
param apiAppIdUri string

var planName = '${namePrefix}-plan'
var apiName  = '${namePrefix}-api'

resource plan 'Microsoft.Web/serverfarms@2023-01-01' = {
  name: planName
  location: location
  sku: {
    name: 'B1'
    tier: 'Basic'
    size: 'B1'
    capacity: 1
  }
  tags: tags
  kind: 'linux'
  properties: {
    reserved: true
  }
}

resource api 'Microsoft.Web/sites@2023-01-01' = {
  name: apiName
  location: location
  kind: 'app,linux'
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: plan.id
    siteConfig: {
      // keep your existing runtime; change to 'PYTHON|3.11' if your API is Python
      linuxFxVersion: 'NODE|18-lts'
      alwaysOn: true
    }
    httpsOnly: true
  }
}

resource auth 'Microsoft.Web/sites/config@2023-12-01' = {
  // child resource syntax (simpler and linter-friendly)
  name: 'authsettingsV2'
  parent: api
  properties: {
    platform: {
      enabled: true
    }
    globalValidation: {
      requireAuthentication: true
      unauthenticatedClientAction: 'Return401'
    }
    identityProviders: {
      azureActiveDirectory: {
        enabled: true
        registration: {
          clientId: apiAppClientId
          // If you prefer to avoid hardcoded cloud URL, swap to:
          // openIdIssuer: '${environment().authentication.loginEndpoint}${tenantId}/v2.0'
          openIdIssuer: 'https://login.microsoftonline.com/${tenantId}/v2.0'
        }
        validation: {
          allowedAudiences: [
            apiAppIdUri
          ]
        }
      }
    }
    login: {
      tokenStore: {
        enabled: false
      }
    }
  }
}

output name string = api.name
// defaultHostName isn't available at compile time; construct the URL from the site name
output url string = 'https://${api.name}.azurewebsites.net'
output principalId string = api.identity.principalId

