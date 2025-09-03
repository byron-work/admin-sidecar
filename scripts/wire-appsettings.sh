#!/usr/bin/env bash
set -euo pipefail

# Inputs set by preprovision or user
: "${TENANT_ID:?TENANT_ID missing}"
: "${API_APP_CLIENT_ID:?API_APP_CLIENT_ID missing}"
: "${API_APP_ID_URI:?API_APP_ID_URI missing}"
: "${SPA_CLIENT_ID:?SPA_CLIENT_ID missing}"

# Resolve deployment outputs from the current RG
API_NAME=$(az deployment group show -g "$AZURE_RESOURCE_GROUP" -n "main" --query "properties.outputs.apiName.value" -o tsv)
SPA_NAME=$(az deployment group show -g "$AZURE_RESOURCE_GROUP" -n "main" --query "properties.outputs.spaName.value" -o tsv)
API_URL="https://$(az webapp show -g "$AZURE_RESOURCE_GROUP" -n "$API_NAME" --query defaultHostName -o tsv)"
SPA_ORIGIN="https://$(az staticwebapp show -g "$AZURE_RESOURCE_GROUP" -n "$SPA_NAME" --query defaultHostname -o tsv)"

echo "[postprovision] Configure SPA app settings"
az staticwebapp appsettings set -g "$AZURE_RESOURCE_GROUP" -n "$SPA_NAME" --setting-names \
  VITE_AAD_TENANT_ID="$TENANT_ID" \
  VITE_AAD_CLIENT_ID="$SPA_CLIENT_ID" \
  VITE_API_AUDIENCE="$API_APP_ID_URI" \
  VITE_API_BASE_URL="$API_URL" >/dev/null

echo "[postprovision] CORS on API for SPA and local dev"
az webapp cors add -g "$AZURE_RESOURCE_GROUP" -n "$API_NAME" --allowed-origins "$SPA_ORIGIN" >/dev/null || true
az webapp cors add -g "$AZURE_RESOURCE_GROUP" -n "$API_NAME" --allowed-origins "http://localhost:3000" "http://localhost:5173" >/dev/null || true

# Optional Storage and Search names from bicep outputs to set as app settings for your API code
STG_NAME=$(az deployment group show -g "$AZURE_RESOURCE_GROUP" -n "main" --query "properties.outputs.storageAccountName.value" -o tsv)
STG_CONT=$(az deployment group show -g "$AZURE_RESOURCE_GROUP" -n "main" --query "properties.outputs.storageContainerName.value" -o tsv)
SEARCH_SVC=$(az deployment group show -g "$AZURE_RESOURCE_GROUP" -n "main" --query "properties.outputs.searchServiceName.value" -o tsv 2>/dev/null || echo "")
SEARCH_IDX=$(az deployment group show -g "$AZURE_RESOURCE_GROUP" -n "main" --query "properties.outputs.searchIndexName.value" -o tsv 2>/dev/null || echo "")

echo "[postprovision] API app settings"
SETTINGS=( "AZURE_AUTH_TYPE=ManagedIdentity" "STORAGE_ACCOUNT_NAME=$STG_NAME" "STORAGE_CONTAINER_NAME=$STG_CONT" )
if [ -n "$SEARCH_SVC" ] && [ -n "$SEARCH_IDX" ] && [ "$SEARCH_IDX" != "<SET_YOUR_INDEX_NAME>" ]; then
  SETTINGS+=( "SEARCH_SERVICE_NAME=$SEARCH_SVC" "SEARCH_INDEX_NAME=$SEARCH_IDX" )
fi

az webapp config appsettings set -g "$AZURE_RESOURCE_GROUP" -n "$API_NAME" --settings "${SETTINGS[@]}" >/dev/null

echo "[postprovision] Done."
