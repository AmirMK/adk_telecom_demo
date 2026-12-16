#!/usr/bin/env bash
# ==============================================================================
# Step 2: Create Client-to-Agent Gateway & Attach Model Armor Templates
# Creates the Agent Gateway, AuthzExtension, and AuthzPolicy (CONTENT_AUTHZ).
# Reads project, project number, and region from telcom_demo/deployment_metadata.json.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
METADATA_FILE="${ROOT_DIR}/telcom_demo/deployment_metadata.json"
CONFIG_FILE="${ROOT_DIR}/telcom_demo/config.py"

if [[ ! -f "${METADATA_FILE}" ]]; then
  echo "Error: Deployment metadata not found at ${METADATA_FILE}." >&2
  echo "Please deploy the agent first by running: python deploy.py" >&2
  exit 1
fi

eval "$(python3 - "${METADATA_FILE}" "${CONFIG_FILE}" <<'PYEOF'
import json, re, sys
from pathlib import Path

meta = json.loads(Path(sys.argv[1]).read_text())
runtime_id = meta.get("remote_agent_runtime_id", "")
m = re.match(r"^projects/([^/]+)/locations/([^/]+)/reasoningEngines/([^/]+)$", runtime_id)
if not m:
    sys.stderr.write(f"Error: Invalid remote_agent_runtime_id in {sys.argv[1]}. Please deploy the agent first.\n")
    sys.exit(1)

proj_from_meta, region, engine_id = m.group(1), m.group(2), m.group(3)
project_id = ""
cfg_path = Path(sys.argv[2])
if cfg_path.exists():
    cfg_text = cfg_path.read_text()
    pm = re.search(r'GCP_PROJECT_ID\s*=\s*os\.getenv\(\s*["\']GCP_PROJECT_ID["\']\s*,\s*["\']([^"\']+)["\']\s*\)', cfg_text)
    if pm and pm.group(1) != "xxx":
        project_id = pm.group(1)

print(f'META_PROJECT="{proj_from_meta}"')
print(f'PROJECT_ID="{project_id}"')
print(f'REGION="{region}"')
print(f'ENGINE_ID="{engine_id}"')
PYEOF
)"

if [[ -z "${PROJECT_ID}" ]]; then
  PROJECT_ID="$(gcloud projects describe "${META_PROJECT}" --format="value(projectId)")"
fi

if [[ "${META_PROJECT}" =~ ^[0-9]+$ ]]; then
  PROJECT_NUMBER="${META_PROJECT}"
else
  PROJECT_NUMBER="$(gcloud projects describe "${PROJECT_ID}" --format="value(projectNumber)")"
fi

GATEWAY_NAME="${GATEWAY_NAME:-agent-gateway-v0}"
INPUT_TEMPLATE_ID="${INPUT_TEMPLATE_ID:-temcom_agent_input_template}"
OUTPUT_TEMPLATE_ID="${OUTPUT_TEMPLATE_ID:-temcom_agent_output_template}"

echo "=============================================================================="
echo " [Step 2/4] Setting Up Client-to-Agent Gateway & Model Armor Bindings"
echo "   Project ID     : ${PROJECT_ID}"
echo "   Project Number : ${PROJECT_NUMBER}"
echo "   Region         : ${REGION}"
echo "   Gateway Name   : ${GATEWAY_NAME}"
echo "=============================================================================="

# 2A. Create the Agent Gateway (using the verified v1 schema)
echo ""
echo "-> [2A] Creating Agent Gateway '${GATEWAY_NAME}'..."
if gcloud network-services agent-gateways describe "${GATEWAY_NAME}" --location="${REGION}" --project="${PROJECT_ID}" >/dev/null 2>&1; then
  echo "   Agent Gateway '${GATEWAY_NAME}' already exists."
else
  curl -s -X POST \
    -H "Authorization: Bearer $(gcloud auth print-access-token)" \
    -H "Content-Type: application/json" \
    "https://networkservices.googleapis.com/v1/projects/${PROJECT_ID}/locations/${REGION}/agentGateways?agentGatewayId=${GATEWAY_NAME}" \
    -d "{
      \"googleManaged\": {
        \"governedAccessPath\": \"CLIENT_TO_AGENT\"
      },
      \"protocols\": [\"MCP\"],
      \"registries\": [
        \"//agentregistry.googleapis.com/projects/${PROJECT_ID}/locations/${REGION}\"
      ]
    }"
  echo ""
  echo "   Waiting 10s for gateway creation operation to finish..."
  sleep 10
fi

# 2B. Create the AuthzExtension pointing to the Input & Output Model Armor templates
echo ""
echo "-> [2B] Importing AuthzExtension '${GATEWAY_NAME}-aisecurity-authzextension'..."
EXT_YAML="$(mktemp)"
cat > "${EXT_YAML}" <<EOF
name: projects/${PROJECT_ID}/locations/${REGION}/authzExtensions/${GATEWAY_NAME}-aisecurity-authzextension
service: modelarmor.${REGION}.rep.googleapis.com
timeout: 10s
failOpen: true
metadata:
  model_armor_settings: '[{"response_template_id":"projects/${PROJECT_ID}/locations/${REGION}/templates/${OUTPUT_TEMPLATE_ID}","request_template_id":"projects/${PROJECT_ID}/locations/${REGION}/templates/${INPUT_TEMPLATE_ID}"}]'
EOF

gcloud service-extensions authz-extensions import "${GATEWAY_NAME}-aisecurity-authzextension" \
  --source="${EXT_YAML}" \
  --location="${REGION}" \
  --project="${PROJECT_ID}"
rm -f "${EXT_YAML}"

# 2C. Create the AuthzPolicy binding the AuthzExtension to the Agent Gateway
echo ""
echo "-> [2C] Importing AuthzPolicy '${GATEWAY_NAME}-aisecurity-authzpolicy'..."
POLICY_YAML="$(mktemp)"
cat > "${POLICY_YAML}" <<EOF
name: projects/${PROJECT_ID}/locations/${REGION}/authzPolicies/${GATEWAY_NAME}-aisecurity-authzpolicy
target:
  resources:
    - "projects/${PROJECT_NUMBER}/locations/${REGION}/agentGateways/${GATEWAY_NAME}"
policyProfile: CONTENT_AUTHZ
action: CUSTOM
customProvider:
  authzExtension:
    resources:
      - "projects/${PROJECT_NUMBER}/locations/${REGION}/authzExtensions/${GATEWAY_NAME}-aisecurity-authzextension"
EOF

gcloud network-security authz-policies import "${GATEWAY_NAME}-aisecurity-authzpolicy" \
  --source="${POLICY_YAML}" \
  --location="${REGION}" \
  --project="${PROJECT_ID}"
rm -f "${POLICY_YAML}"

echo ""
echo "Step 2 complete: Agent Gateway '${GATEWAY_NAME}' and Model Armor policies are configured."
