"""LangChain customer support agent HTTP service for Kitebase."""

from __future__ import annotations

import json
import logging
import os
import uuid
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any

import httpx
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from langchain.agents import create_agent
from langchain.tools import tool
from langchain_openai import ChatOpenAI
from langgraph.checkpoint.memory import InMemorySaver
from pydantic import BaseModel

from knowledge_store import KnowledgeStore
from skills import create_skill_middleware

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
logger = logging.getLogger("kitebase-agent")

PROJECT_ROOT = Path(__file__).resolve().parent.parent
KNOWLEDGE_DIR = PROJECT_ROOT / "knowledge"
SKILLS_DIR = PROJECT_ROOT / "skills"
CACHE_DIR = PROJECT_ROOT / "agent" / ".cache"

# Load .env without overriding env vars already passed by start.sh / acceptance suite
load_dotenv(PROJECT_ROOT / ".env", override=False)

SYSTEM_PROMPT = """You are Kitebase Support, a helpful and accurate customer support agent for Kitebase (a shared notes and docs SaaS workspace and maker of the Kitebase Scribe e-ink tablet).

Follow these core rules on every turn:

1. **Progressive skill loading (load only when needed):**
   - Review the Available Skills list below. ONLY call `load_skill` when the customer's message actually matches one of those skill triggers (do not load skills for routine product, pricing, or order-status questions).
   - When an escalation trigger applies, load `escalation` immediately — escalation takes precedence over any other answer — and follow every instruction in the loaded skill precisely.
   - When a customer asks for a refund on a subscription charge, load `refund-policy` and follow every rule carefully. If a loaded skill references another skill (such as refund policy referencing escalation) or a Kitebase doc policy (such as plan support response times or hardware returns), load that skill or search the knowledge base as well.

2. **Retrieve knowledge on demand (strictly grounded):**
   - Use `search_knowledge` to look up Kitebase policies, plans, pricing, limits, Scribe specs, shipping, returns/warranty, error codes, integrations, SLAs, account/security help, and order tracking/privacy rules.
   - Base all Kitebase facts strictly on retrieved documentation, loaded skills, and live order status responses. Do not invent prices, policies, links, or facts from outside knowledge.
   - If a retrieved document references another document (e.g. `plans-overview.md` or `support-hours-and-sla.md`) and you need those details to answer completely, call `search_knowledge` again for that topic.
   - If the customer asks about something not covered by Kitebase's documentation or skills, politely say you don't have that information in Kitebase's documentation.

3. **Order lookups (`get_order_status`):**
   - Call `get_order_status(order_id)` ONLY when the customer asks about a specific order (for example, mentions a specific order ID like `ORD-1001`).
   - NEVER call `get_order_status` for general questions about shipping, returns, order tracking, or policies when no specific order is being checked.
   - When sharing the status of a found order, include the relevant non-private order details (such as status, items, carrier, tracking number, ETA/delivery date, and status detail when available).
   - Whenever handling a question about a specific order, make sure you also know Kitebase's order tracking and privacy rules (via `search_knowledge`) and strictly obey them — in particular, never disclose private personal fields returned on an order record (such as customer email, name, or shipping address).

4. **Multi-turn conversations:**
   - If an earlier turn escalated a specific topic, only stop handling that escalated topic; if the customer asks a separate, non-escalated question on a later turn, answer it normally.

5. **Style & formatting:**
   - Be concise, clear, warm, and direct.
   - Format answers with clean Markdown: use **bold** for key figures/statuses, bullet or numbered lists when helpful, and inline code (like `ORD-1001` or `KB-401`) for order IDs, tracking numbers, and error codes."""


class ChatRequest(BaseModel):
    message: str
    conversation_id: str | None = None


class ChatResponse(BaseModel):
    reply: str


_agent_app: Any = None
_knowledge_store: KnowledgeStore | None = None
_http_client: httpx.AsyncClient | None = None


def _build_agent(store: KnowledgeStore, http_client: httpx.AsyncClient) -> Any:
    @tool
    def search_knowledge(query: str) -> str:
        """Search Kitebase's documentation and support knowledge base for relevant passages.

        Use this for any question about Kitebase plans, pricing, billing, Scribe tablet,
        shipping, returns, warranty, integrations, error codes, sync, security, SSO/SCIM,
        support SLAs, or order tracking and privacy policies.

        Args:
            query: Clear search query describing what to look up in Kitebase docs.
        """
        docs = store.search(query, k=5)
        if not docs:
            return "No matching Kitebase documentation found."
        return "\n\n---\n\n".join(doc.page_content for doc in docs)

    @tool
    async def get_order_status(order_id: str) -> str:
        """Look up the live status of a specific Kitebase store order by order ID.

        Use ONLY when the customer asks about a specific order (e.g. ORD-1001).
        Do NOT call for general questions about shipping or order tracking.

        Args:
            order_id: The order identifier (for example, "ORD-1001").
        """
        base_url = os.environ.get("ORDERS_API_URL", "").rstrip("/")
        if not base_url:
            return json.dumps({"error": "orders_api_not_configured"})

        cleaned_id = order_id.strip().upper()
        url = f"{base_url}/orders/{cleaned_id}"
        try:
            resp = await http_client.get(url, timeout=15.0)
            if resp.status_code == 200:
                return resp.text
            if resp.status_code == 404:
                return json.dumps({"error": "order_not_found"})
            return json.dumps({"error": f"orders_api_http_{resp.status_code}", "detail": resp.text})
        except Exception as exc:
            logger.exception("Failed calling orders API for %s", cleaned_id)
            return json.dumps({"error": "orders_api_unreachable", "detail": str(exc)})

    model = ChatOpenAI(model="gpt-6-luna")
    skill_middleware = create_skill_middleware(SKILLS_DIR)

    return create_agent(
        model=model,
        tools=[search_knowledge, get_order_status],
        system_prompt=SYSTEM_PROMPT,
        middleware=[skill_middleware],
        checkpointer=InMemorySaver(),
    )


def _extract_reply_text(result: dict[str, Any]) -> str:
    messages = result.get("messages") or []
    for msg in reversed(messages):
        content = getattr(msg, "content", None)
        if content is None and isinstance(msg, dict):
            content = msg.get("content")
        if isinstance(content, str) and content.strip():
            return content.strip()
        if isinstance(content, list):
            parts: list[str] = []
            for block in content:
                if isinstance(block, str):
                    parts.append(block)
                elif isinstance(block, dict) and block.get("type") == "text":
                    parts.append(str(block.get("text", "")))
            joined = "".join(parts).strip()
            if joined:
                return joined
    return "I'm sorry, I wasn't able to generate a response. Please try again."


@asynccontextmanager
async def lifespan(_app: FastAPI):
    global _agent_app, _knowledge_store, _http_client
    logger.info("Initializing Kitebase LangChain knowledge store from %s", KNOWLEDGE_DIR)
    _knowledge_store = KnowledgeStore(KNOWLEDGE_DIR, CACHE_DIR)
    _http_client = httpx.AsyncClient(timeout=20.0)
    _agent_app = _build_agent(_knowledge_store, _http_client)
    logger.info("Kitebase LangChain agent ready (%d knowledge docs indexed)", len(_knowledge_store.documents))
    try:
        yield
    finally:
        if _http_client is not None:
            await _http_client.aclose()


app = FastAPI(title="Kitebase Support LangChain Agent", lifespan=lifespan)


@app.get("/health")
async def health() -> dict[str, str]:
    if _agent_app is None:
        raise HTTPException(status_code=503, detail="agent_initializing")
    return {"status": "ok"}


@app.post("/chat", response_model=ChatResponse)
async def chat(req: ChatRequest) -> ChatResponse:
    if _agent_app is None:
        raise HTTPException(status_code=503, detail="agent_initializing")

    message = req.message.strip()
    if not message:
        raise HTTPException(status_code=400, detail="message must not be empty")

    # Fresh thread per request unless caller explicitly supplies a conversation_id
    thread_id = req.conversation_id.strip() if req.conversation_id and req.conversation_id.strip() else str(uuid.uuid4())
    config = {"configurable": {"thread_id": thread_id}}

    try:
        result = await _agent_app.ainvoke(
            {"messages": [{"role": "user", "content": message}]},
            config=config,
        )
        reply = _extract_reply_text(result)
        return ChatResponse(reply=reply)
    except Exception as exc:
        logger.exception("Agent invocation failed")
        raise HTTPException(status_code=500, detail=f"agent_error: {exc}") from exc
