"""LangChain tools for Kitebase knowledge base retrieval and live order lookup."""

from __future__ import annotations

import os
from urllib.parse import quote

import httpx
from langchain.tools import tool

from agent.knowledge_store import KnowledgeStore


def build_knowledge_tool(store: KnowledgeStore):
    """Create the LangChain RAG retrieval tool bound to the KnowledgeStore."""

    @tool
    def search_knowledge_base(query: str) -> str:
        """Search the Kitebase documentation knowledge base for relevant articles.

        Use this tool for any question about Kitebase products, plans, pricing, billing,
        seats, trials, discounts, taxes, roles, security, integrations, API, Scribe tablet,
        shipping, returns, warranty, troubleshooting, support hours/SLA, or order tracking policies.

        Args:
            query: Natural-language search query describing what to look up.
        """
        docs = store.search(query, k=5)
        if not docs:
            return "No relevant documentation found in the Kitebase knowledge base."

        sections = []
        for doc in docs:
            source = doc.metadata.get("source", "unknown")
            sections.append(f"--- Document: {source} ---\n{doc.page_content}")
        return "\n\n".join(sections)

    return search_knowledge_base


@tool
def get_order_status(order_id: str) -> str:
    """Look up the live status of a specific Kitebase store order by its order ID.

    ONLY call this tool when the customer asks about a specific order and provides an
    order ID (such as "ORD-1001"). Do NOT call this tool for general questions about
    shipping, tracking, returns, or plans when no specific order ID was given.

    Args:
        order_id: The order number to look up (e.g., "ORD-1001").
    """
    base_url = os.environ.get("ORDERS_API_URL", "").rstrip("/")
    if not base_url:
        return '{"error": "orders_api_not_configured"}'

    cleaned_id = order_id.strip()
    url = f"{base_url}/orders/{quote(cleaned_id, safe='')}"
    try:
        with httpx.Client(timeout=10.0) as client:
            resp = client.get(url)
            if resp.status_code in (200, 404):
                return resp.text
            return f'{{"error": "orders_api_http_{resp.status_code}"}}'
    except httpx.HTTPError as exc:
        return f'{{"error": "orders_api_request_failed", "detail": "{exc}"}}'
