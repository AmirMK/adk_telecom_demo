# Telecom Network Telemetry Assistant (Google ADK & Vertex AI Agent Engine)

An end-to-end multi-agent customer operations assistant for a Network-as-a-Service (NaaS) provider, built with the **Google Agent Development Kit (ADK)** and deployed on **Vertex AI Agent Engine**.

---

## Overview

This project builds a collaborative team of five specialized AI agents that help enterprise network customers:
- **Analyze Circuit Telemetry:** Query daily bandwidth utilization, congestion, and packet drops in **BigQuery** via Google Cloud's native **BigQuery MCP server**.
- **Generate Visual Charts:** Automatically render telemetry charts (`telemetry_chart.png`) to **Google Cloud Storage** and log structured analysis results to BigQuery.
- **Validate Network Changes & File Jira Tickets:** Verify proposed bandwidth upgrades/rollbacks against physical router port limits and historical baselines, then create linked change tickets in **Atlassian Jira** via the Jira MCP server.
- **Remember Context Across Sessions:** Persist both **Personal** preferences (chart style, communication style) and **Company-wide** context (active Jira tickets, network constraints) using a dedicated **Vertex AI Memory Bank**.
- **Switch Foundation Models Dynamically:** Run with **Google Gemini**, **Anthropic Claude**, or **xAI Grok** (or any model enabled in Vertex AI Model Garden) without redeploying the agent.

---

## Repository Structure

```text
adk_telecom_demo/
├── README.md                      # Project overview and quickstart guide
├── setup_env.sh                   # Step 1: Bootstraps GCP APIs, GCS buckets, BigQuery tables, & config.py
├── setup_venv.sh                  # Step 2: Creates & activates the Python 3.12 virtual environment (.venv)
├── requirements.txt               # Pinned Python dependencies for local & Agent Engine runtime
├── create_memory_bank.py          # Step 3: Provisions the standalone Vertex AI Memory Bank Engine
├── deploy.py                      # Step 4: Deploys the ADK agent to Agent Engine & binds IAM roles
├── data/
│   ├── naas_circuit_daily_telemetry.csv  # Synthetic NaaS daily circuit telemetry dataset (27,010 rows)
│   └── model_config.json          # Default fallback per-agent model config uploaded to GCS
└── telcom_demo/                   # Core ADK Agent Package
    ├── __init__.py                # Exposes root_agent for ADK discovery
    ├── config.py                  # Project, BigQuery, GCS, Jira, and model settings
    ├── agent.py                   # Defines the 5 specialized ADK agents
    ├── callbacks.py               # Dynamic model setup, Memory Bank integration, chart rendering, & BQ logging
    ├── tools.py                   # BigQuery MCP and Jira MCP toolset definitions
    ├── schemas.py                 # Pydantic schemas for intent classification & telemetry charts
    └── prompts.py                 # System instructions for all agents
```

---

## Prerequisites

1. **Google Cloud SDK (`gcloud`)** installed and authenticated:
   ```bash
   gcloud auth login
   gcloud auth application-default login
   ```
2. **Python 3.12** installed on your local machine.
3. **Atlassian Jira Account & Scoped MCP API Token:**
   Anyone can create a free Atlassian Jira Cloud account, create a Jira project, and generate a scoped MCP token:
   - **Open Atlassian API Tokens:** Go to [https://id.atlassian.com/manage-profile/security/api-tokens](https://id.atlassian.com/manage-profile/security/api-tokens)
   - **Start Scoped Token Creation:** Click **"Create API token with scopes"**.
   - **Name & Expiry:** Enter a token name, pick an expiration date, and click **Next**.
   - **Select the App (Important):** Choose **"Atlassian MCP"** *(do not select "Jira" or "Atlassian MCP (Legacy)")* and click **Next**.
   - **Select Scopes:** Check the permissions you need (or **Select all**) and click **Next**.
   - **Create & Copy:** Click **Create token** and copy the generated key (`ATATT3x...`).
4. *(Optional)* If you plan to use third-party partner models (such as **Claude Haiku 4.5** or **Grok 4.7**), enable them in **Vertex AI -> Model Garden** in the Google Cloud Console.

---

## Quickstart: Deploy on Your Own GCP Project

Run the following four steps from the root of this repository:

### 1. Bootstrap GCP Resources & Configure `config.py`
```bash
./setup_env.sh
```
This interactive script:
- Enables required GCP APIs and the BigQuery MCP service.
- Creates the Cloud Storage artifact and staging buckets, and uploads `data/model_config.json` to `gs://<artifact_bucket>/model_config_fallback/model_config.json`.
- Creates the BigQuery dataset, loads `data/naas_circuit_daily_telemetry.csv` into the telemetry table, and creates the analysis output table.
- Prompts for your Jira and model settings and automatically updates `telcom_demo/config.py`.

### 2. Create & Activate the Python Virtual Environment
```bash
source ./setup_venv.sh
```
Creates a Python 3.12 `.venv`, installs all packages from `requirements.txt`, and activates the environment in your current shell.
*(Optional: You can run `adk web` at this point to test the agent locally).*

### 3. Provision the Memory Bank
```bash
python create_memory_bank.py
```
Creates a dedicated Vertex AI Reasoning Engine for the Memory Bank and saves its ID to `telcom_demo/memory_bank_metadata.json`.

### 4. Deploy the Agent to Vertex AI Agent Engine
```bash
python deploy.py
```
Deploys the multi-agent application to Vertex AI Agent Engine, links it to your Memory Bank, automatically grants the required IAM roles to the new Agent Identity, and saves the deployment metadata to `telcom_demo/deployment_metadata.json`.
