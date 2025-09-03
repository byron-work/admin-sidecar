targetScope = 'resourceGroup'

@description('Principal (objectId) to assign the role to')
param principalId string

@description('Role definition resource ID (built-in role)')
param roleDefinitionId string

@description('Optional deterministic name seed')
param nameSeed string = ''

var assignmentName = nameSeed == ''
  ? guid(resourceGroup().id, principalId, roleDefinitionId)
  : guid(resourceGroup().id, principalId, roleDefinitionId, nameSeed)

resource ra 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: assignmentName
  scope: resourceGroup()
  properties: {
    principalId: principalId
    roleDefinitionId: roleDefinitionId
    principalType: 'ServicePrincipal'
  }
}
