#!/usr/bin/env bash
set -euo pipefail

need() { command -v "$1" >/dev/null 2>&1 || { echo "[preprovision] ERROR: '$1' not found on PATH." >&2; exit 127; }; }
need az
need azd

: "${AZURE_ENV_NAME:?AZURE_ENV_NAME is required}"
: "${AZURE_LOCATION:?AZURE_LOCATION is required}"

echo "[preprovision] Entra app registrations"

TENANT_ID=$(az account show --query tenantId -o tsv)
APP_DISPLAY_PREFIX="${AZURE_ENV_NAME}"

# Local dev redirects; add prod SWA URL later
SPA_REDIRECT_URIS=(
  "http://localhost:3000"
  "http://localhost:5173"
  "https://example.invalid/callback"
)

############################################
# Create API app (get appId and objectId)
############################################
API_APP_NAME="${APP_DISPLAY_PREFIX}-admin-api-appreg"
API_APP_ID=$(az ad app create --display-name "$API_APP_NAME" --query appId -o tsv)
API_OBJ_ID=$(az ad app show --id "$API_APP_ID" --query id -o tsv)

API_APP_ID_URI="api://${API_APP_ID}"

# Use OBJECT ID for update operations
az ad app update --id "$API_OBJ_ID" --identifier-uris "$API_APP_ID_URI" >/dev/null

# --- begin idempotent scope patch (requires jq) ---
if ! command -v jq >/dev/null 2>&1; then
  echo "[preprovision] ERROR: 'jq' is required (install with 'brew install jq' or your package manager)." >&2
  exit 127
fi

echo "[preprovision] Ensuring API app has oauth2PermissionScopes (access_as_user) via Graph..."

# Get current scopes (may be null)
CURRENT_SCOPES_JSON=$(az rest --method GET \
  --uri "https://graph.microsoft.com/v1.0/applications/$API_OBJ_ID" \
  --query 'api.oauth2PermissionScopes' -o json 2>/dev/null || echo '[]')

# Normalize null -> []
if [ "$CURRENT_SCOPES_JSON" = "null" ] || [ -z "$CURRENT_SCOPES_JSON" ]; then
  CURRENT_SCOPES_JSON='[]'
fi

# If access_as_user already exists, reuse it; otherwise append a new one
EXISTING_SCOPE_ID=$(echo "$CURRENT_SCOPES_JSON" | jq -r '.[] | select(.value=="access_as_user") | .id // empty')
if [ -n "$EXISTING_SCOPE_ID" ]; then
  SCOPE_ID="$EXISTING_SCOPE_ID"
  echo "[preprovision] Scope 'access_as_user' already present ($SCOPE_ID)."
  NEW_SCOPES_JSON="$CURRENT_SCOPES_JSON"
else
  SCOPE_ID=$(uuidgen)
  NEW_SCOPE=$(jq -n --arg id "$SCOPE_ID" '
    { id: $id,
      value: "access_as_user",
      type: "User",
      isEnabled: true,
      adminConsentDisplayName: "Access Admin API",
      adminConsentDescription: "Allow access to the Admin API" }')
  NEW_SCOPES_JSON=$(jq -n --argjson existing "$CURRENT_SCOPES_JSON" --argjson add "$NEW_SCOPE" '
    ($existing // []) + [$add]')
  echo "[preprovision] Adding scope 'access_as_user' ($SCOPE_ID)."
fi

# Patch merged scopes, keep token version v2, and ensure identifierUris includes our API audience
az rest --method PATCH \
  --uri "https://graph.microsoft.com/v1.0/applications/$API_OBJ_ID" \
  --headers "Content-Type=application/json" \
  --body "$(jq -n --arg uri "$API_APP_ID_URI" --argjson scopes "$NEW_SCOPES_JSON" '
    { api: { requestedAccessTokenVersion: 2, oauth2PermissionScopes: $scopes },
      identifierUris: [ $uri ] }')"
# --- end idempotent scope patch ---



echo "[preprovision] API app created:"
echo "  Name:      $API_APP_NAME"
echo "  appId:     $API_APP_ID"
echo "  objectId:  $API_OBJ_ID"
echo "  Audience:  $API_APP_ID_URI"
echo "  Scope:     access_as_user ($SCOPE_ID)"

############################################
# Create SPA app (get appId and objectId)
############################################
SPA_APP_NAME="${APP_DISPLAY_PREFIX}-admin-spa-appreg"
SPA_APP_ID=$(az ad app create --display-name "$SPA_APP_NAME" --query appId -o tsv)
SPA_OBJ_ID=$(az ad app show --id "$SPA_APP_ID" --query id -o tsv)

# Add redirect URIs (OBJECT ID)
az ad app update --id "$SPA_OBJ_ID" --web-redirect-uris "${SPA_REDIRECT_URIS[@]}" >/dev/null

# Allow SPA to request the API scope
# Use SPA OBJECT ID for --id, and API OBJECT ID or appId for --api (either works; we’ll use API OBJECT ID)
az ad app permission add --id "$SPA_OBJ_ID" --api "$API_OBJ_ID" --api-permissions "$SCOPE_ID=Scope" >/dev/null

echo "[preprovision] SPA app created:"
echo "  Name:      $SPA_APP_NAME"
echo "  appId:     $SPA_APP_ID"
echo "  objectId:  $SPA_OBJ_ID"

############################################
# Persist values into this azd environment
############################################
azd env set TENANT_ID "$TENANT_ID"
azd env set API_APP_CLIENT_ID "$API_APP_ID"     # SPA needs the API's CLIENT ID as audience base
azd env set API_APP_ID_URI "$API_APP_ID_URI"
azd env set SPA_CLIENT_ID "$SPA_APP_ID"

echo "[preprovision] Saved to azd env:"
echo "  TENANT_ID=$TENANT_ID"
echo "  API_APP_CLIENT_ID=$API_APP_ID"
echo "  API_APP_ID_URI=$API_APP_ID_URI"
echo "  SPA_CLIENT_ID=$SPA_APP_ID"
echo "[preprovision] Done."

