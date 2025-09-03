param namePrefix string
param location string
param tags object
param apiBaseUrl string

var spaName = '${namePrefix}-spa'

resource swa 'Microsoft.Web/staticSites@2023-12-01' = {
  name: spaName
  location: location
  tags: union(tags, { 'app': spaName })
  sku: {
    name: 'Standard'
    tier: 'Standard'
  }
  properties: {
    repositoryUrl: 'https://example.invalid/placeholder'
    branch: 'main'
    buildProperties: {
      skipGithubActionWorkflowGeneration: true
    }
  }
}

output name string = swa.name
output defaultHostname string = swa.properties.defaultHostname
