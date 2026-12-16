"""MCP toolset builders for BigQuery and Jira."""

import base64
import google.auth
import google.auth.transport.mtls
import google.auth.transport.requests
from google.adk.agents.readonly_context import ReadonlyContext
from google.adk.tools.mcp_tool import McpToolset
from google.adk.tools.mcp_tool.mcp_session_manager import StreamableHTTPConnectionParams
from google.adk.utils import _mtls_utils

from .config import BQ_MCP_URL, JIRA_API_TOKEN, JIRA_EMAIL, JIRA_MCP_URL, GCP_PROJECT_ID


class _DynamicMtlsStreamableHTTPParams(StreamableHTTPConnectionParams):
    """Dynamically resolves the .mtls.googleapis.com URL at runtime when client certs exist."""

    def __getattribute__(self, name: str):
        val = super().__getattribute__(name)
        if name == "url" and isinstance(val, str):
            if (
                _mtls_utils.use_client_cert_effective()
                and google.auth.transport.mtls.has_default_client_cert_source()
            ):
                return _mtls_utils.effective_googleapis_endpoint(val)
        return val


def _bq_mcp_header_provider(_context: ReadonlyContext) -> dict[str, str]:
    """Dynamically fetches and refreshes runtime ADC (Agent Identity) credentials, with local gcloud CLI fallback."""
    token = None
    project_id = GCP_PROJECT_ID
    try:
        credentials, detected_project = google.auth.default(
            scopes=["https://www.googleapis.com/auth/bigquery"]
        )
        credentials.refresh(google.auth.transport.requests.Request())
        token = credentials.token
        project_id = detected_project or GCP_PROJECT_ID
    except Exception:
        import subprocess

        token = subprocess.check_output(
            ["gcloud", "auth", "print-access-token"], text=True, timeout=10
        ).strip()

    headers = {
        "x-goog-user-project": project_id or GCP_PROJECT_ID,
    }
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return headers


def get_bigquery_mcp_toolset() -> McpToolset:
    """Creates an authenticated McpToolset connected to the official BigQuery MCP endpoint."""
    return McpToolset(
        connection_params=_DynamicMtlsStreamableHTTPParams(
            url=BQ_MCP_URL,
        ),
        header_provider=_bq_mcp_header_provider,
        tool_filter=["execute_sql_readonly"],
    )


def get_jira_mcp_toolset() -> McpToolset:
    """Creates an authenticated McpToolset connected to the Atlassian Jira MCP endpoint."""
    basic_auth_token = base64.b64encode(
        f"{JIRA_EMAIL}:{JIRA_API_TOKEN}".encode("utf-8")
    ).decode("utf-8")

    return McpToolset(
        connection_params=StreamableHTTPConnectionParams(
            url=JIRA_MCP_URL,
            headers={
                "Authorization": f"Basic {basic_auth_token}",
            },
        ),
    )