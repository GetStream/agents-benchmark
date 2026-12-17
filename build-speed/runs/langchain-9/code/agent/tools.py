"""LangChain tools for Kitebase knowledge retrieval and live order lookups."""

from __future__ import annotations

import json
import os
from urllib.parse import quote

import httpx
from langchain.tools import tool

from rag import KnowledgeStore


_PRIVATE_ORDER_FIELDS = {"customer_email", "customer_name", "email", "name", "shipping_address", "address"}


def build_knowledge_tool(store: KnowledgeStore):
    """Create the search_knowledge LangChain tool backed by the hybrid RAG store."""

    @tool
    def search_knowledge(query: str) -> str:
        """Search Kitebase's official documentation and help articles.

        Use this tool to look up accurate facts about Kitebase plans, pricing,
        features, billing, seats, discounts, free trial, Scribe e-ink tablet,
        shipping, returns, warranty, order tracking policies, integrations,
        API/webhooks, SSO/SCIM, 2FA, troubleshooting error codes, security,
        data export, and support hours/SLAs.

        Args:
            query: A concise search query describing the topic or terms to look up.
        """
        docs = store.search(query, k=5)
        if not docs:
            return "No relevant documents found in the Kitebase knowledge base."
        sections = []
        for idx, doc in enumerate(docs, start=1):
            sections.append(f"--- Document {idx} ({doc.metadata.get('source', 'unknown')}) ---\n{doc.page_content}")
        return "\n\n".join(sections)

    return search_knowledge


@tool
def get_order_status(order_id: str) -> str:
    """Look up the live status of a specific Kitebase store order by its order ID (e.g. ORD-1001).

    ONLY call this tool when the customer asks about a specific order or provides
    an order number. Do NOT call this tool for general questions about shipping,
    returns, order tracking policies, plans, billing, or refunds that do not
    reference a specific store order.

    Args:
        order_id: The Kitebase store order ID (for example, "ORD-1001").
    """
    cleaned = order_id.strip().upper()
    base_url = os.environ.get("ORDERS_API_URL", "http://127.0.0.1:8090").rstrip("/")
    url = f"{base_url}/orders/{quote(cleaned, safe='')}"

    try:
        with httpx.Client(timeout=10.0) as client:
            resp = client.get(url)
    except httpx.HTTPError as exc:
        return json.dumps({"error": "orders_api_unavailable", "detail": str(exc)})

    if resp.status_code == 404:
        return json.dumps({"error": "order_not_found", "order_id": cleaned})

    if resp.status_code != 200:
        return json.dumps({"error": f"orders_api_status_{resp.status_code}", "body": resp.text})

    data = resp.json()
    # Enforce Kitebase privacy policy (knowledge/order-tracking.md):
    # Support never reveals customer email, name, or shipping address on an order.
    sanitized = {}
    for key, value in data.items():
        if key.lower() in _PRIVATE_ORDER_FIELDS:
            sanitized[key] = "[WITHHELD - never reveal email, name, or shipping address on an order]"
        else:
            sanitized[key] = value

    return json.dumps(sanitized, indent=2)
