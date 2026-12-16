"""Agent definitions for the Telecom Network Telemetry Assistant."""

from google.adk.agents import Agent
from google.adk.tools.agent_tool import AgentTool
from google.genai import types

from .callbacks import (
    TwoScopePreloadMemoryTool,
    apply_session_models_callback,
    save_analysis_to_bq_callback,
)
from .config import JIRA_PROJECT_NAME, MODEL_NAME
from .prompts import (
    return_instructions_categorizer_agent,
    return_instructions_jira_agent,
    return_instructions_nl2qsl,
    return_instructions_root_agent,
    return_instructions_telemetry_analysis_agent,
)
from .schemas import RequestCategorizationOutput, TelemetryAnalysisOutput
from .tools import get_bigquery_mcp_toolset, get_jira_mcp_toolset


jira_agent = Agent(
    name="jira_agent",
    model=MODEL_NAME,
    description=(
        "Specialized Jira assistant that creates one or more network/bandwidth change tickets "
        f"(upgrades, downgrades, rollbacks) in the '{JIRA_PROJECT_NAME}' Jira project."
    ),
    instruction=return_instructions_jira_agent(),
    tools=[get_jira_mcp_toolset()],
    output_key="jira_result",
)


request_categorizer_agent = Agent(
    name="request_categorizer_agent",
    model=MODEL_NAME,
    description="Categorizes the user request into one or more telemetry intent categories, or None if unrelated.",
    instruction=return_instructions_categorizer_agent(),
    output_schema=RequestCategorizationOutput,
    output_key="request_categories",
)


telemetry_analysis_agent = Agent(
    name="telemetry_analysis_agent",
    model=MODEL_NAME,
    description="Analyzes telemetry SQL results against the user query and returns a structured report.",
    instruction=return_instructions_telemetry_analysis_agent(),
    generate_content_config=types.GenerateContentConfig(
        temperature=0.0,
    ),
    output_schema=TelemetryAnalysisOutput,
    output_key="analysis_result",
)


telemetry_nl2sql_agent = Agent(
    name="telemetry_nl2sql_agent",
    model=MODEL_NAME,
    description="Translates natural language requests (customer name, facility location, and date range or seasonal event) into BigQuery SQL queries",
    instruction=return_instructions_nl2qsl(),
    tools=[
        TwoScopePreloadMemoryTool(),
        get_bigquery_mcp_toolset(),
        AgentTool(agent=telemetry_analysis_agent),
    ],
)


root_agent = Agent(
    name="telemetry_assistant_agent",
    model=MODEL_NAME,
    description="you help user find insight",
    instruction=return_instructions_root_agent(),
    tools=[
        TwoScopePreloadMemoryTool(),
        AgentTool(agent=request_categorizer_agent),
        AgentTool(agent=jira_agent),
    ],
    sub_agents=[telemetry_nl2sql_agent],
    before_agent_callback=apply_session_models_callback,
    after_agent_callback=save_analysis_to_bq_callback,
)
