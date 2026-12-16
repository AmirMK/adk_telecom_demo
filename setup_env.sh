#!/usr/bin/env bash
# ==============================================================================
# End-to-End GCP Environment Setup & Config Updater for Telecom Telemetry Agent
#
# Performs:
#   Step 1: Enables required GCP APIs + BigQuery MCP server
#   Step 2: Creates the Artifact & Staging GCS buckets (+ model_config.json)
#   Step 3: Creates the BigQuery dataset, loads data/naas_circuit_daily_telemetry.csv,
#           and creates the telemetry_analysis_results table
#   Step 4: Prompts for remaining agent/Jira settings and updates telcom_demo/config.py
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_CSV="${SCRIPT_DIR}/data/naas_circuit_daily_telemetry.csv"
CONFIG_FILE="${SCRIPT_DIR}/telcom_demo/config.py"

echo "=============================================================================="
echo " Telecom Telemetry Assistant — GCP Project & Environment Setup"
echo "=============================================================================="

# ------------------------------------------------------------------------------
# 0. Collect Primary GCP & Bucket Inputs (via CLI args or interactive prompt)
# ------------------------------------------------------------------------------
GCP_PROJECT_ID="${1:-}"
GCP_LOCATION="${2:-}"
BUCKET_NAME="${3:-}"

if [[ -z "${GCP_PROJECT_ID}" ]]; then
  read -r -p "Enter GCP Project ID: " GCP_PROJECT_ID
fi
if [[ -z "${GCP_PROJECT_ID}" ]]; then
  echo "Error: GCP Project ID is required." >&2
  exit 1
fi

if [[ -z "${GCP_LOCATION}" ]]; then
  read -r -p "Enter GCP Location [default: us-central1]: " GCP_LOCATION
  GCP_LOCATION="${GCP_LOCATION:-us-central1}"
fi

if [[ -z "${BUCKET_NAME}" ]]; then
  read -r -p "Enter Artifact GCS Bucket Name (without gs://): " BUCKET_NAME
fi
BUCKET_NAME="${BUCKET_NAME#gs://}"
if [[ -z "${BUCKET_NAME}" ]]; then
  echo "Error: Artifact GCS Bucket Name is required." >&2
  exit 1
fi

DEFAULT_STAGING_BUCKET="${GCP_PROJECT_ID}-adk-staging"
read -r -p "Enter Staging GCS Bucket Name [default: ${DEFAULT_STAGING_BUCKET}]: " STAGING_BUCKET
STAGING_BUCKET="${STAGING_BUCKET:-${DEFAULT_STAGING_BUCKET}}"
STAGING_BUCKET="${STAGING_BUCKET#gs://}"

read -r -p "Enter BigQuery Dataset Name [default: telcom_demo]: " BQ_DATASET
BQ_DATASET="${BQ_DATASET:-telcom_demo}"

# ------------------------------------------------------------------------------
# Step 1: Enable Required GCP APIs & BigQuery MCP Server
# ------------------------------------------------------------------------------
echo ""
echo "=== [Step 1/4] Enabling GCP APIs & BigQuery MCP on project '${GCP_PROJECT_ID}' ==="
gcloud services enable \
  aiplatform.googleapis.com \
  bigquery.googleapis.com \
  storage.googleapis.com \
  serviceusage.googleapis.com \
  --project="${GCP_PROJECT_ID}"

echo "Enabling official BigQuery MCP service..."
gcloud beta services mcp enable bigquery.googleapis.com \
  --project="${GCP_PROJECT_ID}" || echo "Warning: Ensure gcloud beta components are installed for 'services mcp enable'."

# ------------------------------------------------------------------------------
# Step 2: Create GCS Buckets & Upload Fallback Model Config JSON
# ------------------------------------------------------------------------------
echo ""
echo "=== [Step 2/4] Creating GCS Buckets ('gs://${BUCKET_NAME}' & 'gs://${STAGING_BUCKET}') ==="
for BKT in "${BUCKET_NAME}" "${STAGING_BUCKET}"; do
  if gcloud storage buckets describe "gs://${BKT}" --project="${GCP_PROJECT_ID}" >/dev/null 2>&1; then
    echo "Bucket gs://${BKT} already exists."
  else
    echo "Creating bucket gs://${BKT} in ${GCP_LOCATION}..."
    gcloud storage buckets create "gs://${BKT}" \
      --project="${GCP_PROJECT_ID}" \
      --location="${GCP_LOCATION}"
  fi
done

echo ""
echo "=== [Step 3/4] Creating BigQuery Dataset & Tables in '${GCP_PROJECT_ID}:${BQ_DATASET}' ==="
if bq --project_id="${GCP_PROJECT_ID}" show --dataset "${GCP_PROJECT_ID}:${BQ_DATASET}" >/dev/null 2>&1; then
  echo "Dataset ${GCP_PROJECT_ID}:${BQ_DATASET} already exists."
else
  echo "Creating dataset ${GCP_PROJECT_ID}:${BQ_DATASET}..."
  bq --project_id="${GCP_PROJECT_ID}" --location=US mk --dataset "${GCP_PROJECT_ID}:${BQ_DATASET}"
fi

TELEMETRY_TABLE="naas_circuit_daily_telemetry"
RESULTS_TABLE="telemetry_analysis_results"

if [[ ! -f "${DATA_CSV}" ]]; then
  echo "Error: Synthetic CSV file not found at ${DATA_CSV}" >&2
  exit 1
fi

echo "Loading ${DATA_CSV} into ${GCP_PROJECT_ID}:${BQ_DATASET}.${TELEMETRY_TABLE}..."
SCHEMA="telemetry_date:DATE,account_id:STRING,org_name:STRING,industry:STRING,site_name:STRING,city:STRING,circuit_id:STRING,edge_router:STRING,port_interface:STRING,installed_optics:STRING,hardware_precheck:STRING,provisioned_gbps:INTEGER,max_capacity_gbps:INTEGER,daily_burst_rate_usd:INTEGER,ansible_playbook:STRING,downgrade_guardrail_gbps:FLOAT,peak_gbps:FLOAT,avg_gbps:FLOAT,utilization_pct:FLOAT,packet_drop_events:INTEGER"

bq --project_id="${GCP_PROJECT_ID}" load \
  --replace \
  --source_format=CSV \
  --skip_leading_rows=1 \
  "${GCP_PROJECT_ID}:${BQ_DATASET}.${TELEMETRY_TABLE}" \
  "${DATA_CSV}" \
  "${SCHEMA}"

echo "Creating output table ${GCP_PROJECT_ID}.${BQ_DATASET}.${RESULTS_TABLE}..."
bq --project_id="${GCP_PROJECT_ID}" query --use_legacy_sql=false \
  "CREATE TABLE IF NOT EXISTS \`${GCP_PROJECT_ID}.${BQ_DATASET}.${RESULTS_TABLE}\` (
    user_request STRING,
    summary STRING,
    key_findings ARRAY<STRING>,
    detailed_description STRING,
    supporting_data STRING,
    created_at TIMESTAMP,
    chart_spec STRING
  )"

# ------------------------------------------------------------------------------
# Step 4: Prompt for Remaining Variables & Update telcom_demo/config.py
# ------------------------------------------------------------------------------
echo ""
echo "=== [Step 4/4] Configuring Remaining Agent & Jira Settings ==="
read -r -p "Enter Default Model Name [default: gemini-3.8-flash]: " MODEL_NAME
MODEL_NAME="${MODEL_NAME:-gemini-3.8-flash}"

read -r -p "Enter Jira Project Name [default: Cymbal Group]: " JIRA_PROJECT_NAME
JIRA_PROJECT_NAME="${JIRA_PROJECT_NAME:-Cymbal Group}"

read -r -p "Enter Jira Email: " JIRA_EMAIL
read -r -s -p "Enter Jira API Token: " JIRA_API_TOKEN
echo ""

read -r -p "Enter Jira MCP URL [default: https://mcp.atlassian.com/v2/mcp]: " JIRA_MCP_URL
JIRA_MCP_URL="${JIRA_MCP_URL:-https://mcp.atlassian.com/v2/mcp}"

BQ_TELEMETRY_TABLE_ID="${GCP_PROJECT_ID}.${BQ_DATASET}.${TELEMETRY_TABLE}"
BQ_TABLE_ID="${GCP_PROJECT_ID}.${BQ_DATASET}.${RESULTS_TABLE}"
MODEL_CONFIG_GCS_BLOB="model_config_fallback/model_config.json"
BQ_MCP_URL="https://bigquery.googleapis.com/mcp"

# Upload initial fallback model_config.json to GCS artifact bucket
echo "Uploading initial model_config_fallback/model_config.json to gs://${BUCKET_NAME}..."
python3 - <<EOF | gcloud storage cp - "gs://${BUCKET_NAME}/model_config_fallback/model_config.json"
import json
print(json.dumps({
    "telemetry_assistant_agent": "${MODEL_NAME}",
    "telemetry_nl2sql_agent": "${MODEL_NAME}",
    "telemetry_analysis_agent": "${MODEL_NAME}",
    "jira_agent": "${MODEL_NAME}"
}, indent=2))
EOF

echo "Updating ${CONFIG_FILE}..."
CONFIG_FILE="${CONFIG_FILE}" \
GCP_PROJECT_ID="${GCP_PROJECT_ID}" \
GCP_LOCATION="${GCP_LOCATION}" \
MODEL_NAME="${MODEL_NAME}" \
BUCKET_NAME="${BUCKET_NAME}" \
MODEL_CONFIG_GCS_BLOB="${MODEL_CONFIG_GCS_BLOB}" \
STAGING_BUCKET="${STAGING_BUCKET}" \
BQ_TELEMETRY_TABLE_ID="${BQ_TELEMETRY_TABLE_ID}" \
BQ_TABLE_ID="${BQ_TABLE_ID}" \
BQ_MCP_URL="${BQ_MCP_URL}" \
JIRA_PROJECT_NAME="${JIRA_PROJECT_NAME}" \
JIRA_EMAIL="${JIRA_EMAIL}" \
JIRA_API_TOKEN="${JIRA_API_TOKEN}" \
JIRA_MCP_URL="${JIRA_MCP_URL}" \
python3 - <<'PYEOF'
import os
import re
from pathlib import Path

cfg_path = Path(os.environ["CONFIG_FILE"])
text = cfg_path.read_text(encoding="utf-8")

def replace_env_default(content: str, var_name: str, new_default: str) -> str:
    escaped = new_default.replace("\\", "\\\\").replace('"', '\\"')
    pattern = re.compile(
        rf'({var_name}\s*=\s*os\.getenv\(\s*["\']{var_name}["\']\s*,\s*)(?:f?["\'][^"\']*["\'])(\s*\))',
        re.MULTILINE,
    )
    return pattern.sub(rf'\g<1>"{escaped}"\g<2>', content)

for var in (
    "GCP_PROJECT_ID",
    "GCP_LOCATION",
    "MODEL_NAME",
    "BUCKET_NAME",
    "MODEL_CONFIG_GCS_BLOB",
    "STAGING_BUCKET",
    "BQ_TELEMETRY_TABLE_ID",
    "BQ_TABLE_ID",
    "BQ_MCP_URL",
    "JIRA_PROJECT_NAME",
    "JIRA_EMAIL",
    "JIRA_API_TOKEN",
    "JIRA_MCP_URL",
):
    val = os.environ.get(var, "")
    if val:
        text = replace_env_default(text, var, val)

cfg_path.write_text(text, encoding="utf-8")
print(f"Successfully updated {cfg_path}")
PYEOF

echo ""
echo "=============================================================================="
echo " Setup Complete!"
echo " Next steps:"
echo "   1. python create_memory_bank.py"
echo "   2. python deploy.py"
echo "=============================================================================="
