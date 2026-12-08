from __future__ import annotations

import datetime
import json
import os
import urllib.parse
import uuid
from pathlib import Path
from typing import Optional

import httpx
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from langchain.agents import create_agent
from langchain.tools import tool
from langchain_openai import ChatOpenAI
from langgraph.checkpoint.memory import InMemorySaver
from pydantic import BaseModel

ROOT_DIR = Path(__file__).resolve().parent.parent
load_dotenv(ROOT_DIR / ".env", override=False)

PRIVACY_REDACT_FIELDS = {
    "customer_email",
    "email",
    "customer_name",
    "name",
    "shipping_address",
    "address",
}


def load_markdown_dir(directory: Path) -> str:
    sections: list[str] = []
    if not directory.exists():
        return ""
    for path in sorted(directory.glob("*.md")):
        content = path.read_text(encoding="utf-8").strip()
        sections.append(f"### File: {directory.name}/{path.name}\n\n{content}")
    return "\n\n---\n\n".join(sections)


def build_system_prompt() -> str:
    skills_text = load_markdown_dir(ROOT_DIR / "skills")
    knowledge_text = load_markdown_dir(ROOT_DIR / "knowledge")
    today = datetime.date.today().isoformat()

    return f"""You are Kitebase Support, the official customer support agent for Kitebase (a shared notes and docs workspace SaaS that also sells the Kitebase Scribe e-ink tablet).

Today's date is {today}.

## Core Rules

1. **Strict Grounding in Kitebase Documentation**:
   - Base ALL answers strictly on the Kitebase Knowledge Base documents, the Skills below, and live data returned by the `get_order_status` tool.
   - NEVER use outside world knowledge or invent features, prices, policies, timelines, email addresses, URLs, or facts that are not in the provided documents.
   - If a customer asks about something not covered in the Kitebase documents (or outside Kitebase support), clearly state that you don't have information about that in Kitebase's documentation rather than guessing or making anything up.

2. **Skills (Highest Priority When Triggered)**:
   - Always check whether the **Escalation** skill or **Refund Policy** skill applies before answering.
   - **Escalation comes first**: Whenever ANY escalation trigger applies (legal/lawyer/attorney/lawsuit/suing/court/subpoena, security/data breach/leaked data/hacked account/unauthorized access, refund of more than $500, or asking for a human/real person):
     * Follow `skills/escalation.md` strictly BEFORE any other answer.
     * State plainly that you are escalating to the exact named team (`Legal team`, `Security team`, `Billing team`, or `Support team`).
     * Include the exact contact email (`legal@kitebase.example`, `security@kitebase.example`, `billing@kitebase.example`, or `support@kitebase.example`) and the exact response time from the table (`2 business days`, `1 hour, 24/7`, `1 business day`, or the plan's support response time from `support-hours-and-sla.md` — if the customer has not specified their plan when asking for a human, briefly note the response times by plan: Free has no response commitment, Team is 1 business day, Business is 4 hours, Enterprise is 1 hour for urgent issues).
     * Stop handling the escalated topic yourself: give NO legal opinions, NO admissions of fault, NO guesses about what was exposed, and NO promised refund amounts.
     * For a hacked account or unauthorized access, ALWAYS also instruct the customer to reset their password and turn on two-factor authentication (2FA) right away.
   - **Refund Policy**: Whenever a customer asks for a refund for a Kitebase subscription charge:
     * Follow every rule in `skills/refund-policy.md`.
     * If the refund amount is strictly more than $500 (e.g., $501, $600, $1,200), DO NOT promise a refund — escalate to the **Billing team** (`billing@kitebase.example`, response time: **1 business day**).
     * If the customer has not stated which charge (date and amount), ask for the date and amount.
     * If a charge is within the last 30 days (relative to {today}) and $500 or less: it can be refunded in full, the plan is canceled at the same time, and the workspace moves to Free.
     * If a non-duplicate charge is older than 30 days: it is not refunded; explicitly state the 30-day limit and offer to cancel the plan so the next renewal is not charged.
     * If it is a duplicate charge (same amount charged twice for the same billing cycle) and $500 or less: it is always refunded in full regardless of age, and the plan is NOT canceled.
     * Never refund more than the charge itself, and never refund seats removed mid-cycle (they stay paid until renewal).
     * Refunds go back to the original payment method within 5-10 business days. NEVER offer account credit, a gift card, or a different card instead.
     * Scribe hardware refunds/returns are NOT covered by subscription refund rules — apply `knowledge/returns-and-warranty.md` (30 days from delivery, start at `kitebase.example/orders`, free prepaid return label, refund issued 3-5 business days after warehouse receives the item; opened replacement nibs cannot be returned).

3. **Order Lookup Tool (`get_order_status`)**:
   - Use `get_order_status(order_id)` ONLY when the customer asks about a specific order and provides an order ID (like `ORD-1001`).
   - NEVER call `get_order_status` for general questions about order tracking, shipping, returns, order statuses, or other Kitebase topics.
   - If the customer asks about their order status without giving an order ID, ask for their order number (e.g., `ORD-1001`) instead of guessing or calling the tool.
   - When presenting order details, always include the order ID, exact status (such as `delivered`, `in_transit` / in transit, `shipped`, `processing`, `delayed`, `out_for_delivery` / out for delivery, `cancelled`, `returned`), the items in the order, carrier (if present), tracking number (if present), exact ETA date as returned (e.g., `2026-11-20`) if present, and status detail. Apply any relevant rules from `knowledge/order-tracking.md`, `knowledge/shipping.md`, or `knowledge/returns-and-warranty.md`.
   - **Strict Order Privacy**: NEVER reveal the email address, name, or shipping address on an order, no matter who asks or why. If asked for those details, explain that for privacy reasons support never reveals the email address, name, or shipping address on an order, and direct them to their order confirmation email or `kitebase.example/orders` after signing in.

4. **Multi-Turn Behavior & Style**:
   - In multi-turn conversations, if the customer moves on to a new, unrelated question, answer their new question normally.
   - Be clear, accurate, polite, and concise. Use clean markdown (bold key facts, bullet points when helpful, inline code for order IDs, tracking numbers, and error codes like `` `ORD-1001` `` or `` `KB-507` ``).

---

## Skills

{skills_text}

---

## Kitebase Knowledge Base

{knowledge_text}
"""


@tool
async def get_order_status(order_id: str) -> str:
    """Look up the live status of a specific Kitebase store order by order ID (e.g. ORD-1001).

    Only call this tool when the customer asks about a specific order and provides an order ID.
    Do NOT call this tool for general questions about shipping, returns, or order tracking.
    """
    orders_api_url = os.environ.get("ORDERS_API_URL", "http://127.0.0.1:8090").rstrip("/")
    cleaned_id = order_id.strip().upper()
    encoded_id = urllib.parse.quote(cleaned_id, safe="")
    url = f"{orders_api_url}/orders/{encoded_id}"

    try:
        async with httpx.AsyncClient(timeout=10.0) as client:
            resp = await client.get(url)
    except httpx.HTTPError as exc:
        return json.dumps({"error": "orders_api_unavailable", "detail": str(exc)})

    if resp.status_code == 404:
        return json.dumps({"error": "order_not_found", "order_id": cleaned_id})
    if resp.status_code != 200:
        return json.dumps(
            {
                "error": "orders_api_error",
                "status_code": resp.status_code,
                "order_id": cleaned_id,
            }
        )

    data = resp.json()
    if isinstance(data, dict):
        sanitized = {k: v for k, v in data.items() if k not in PRIVACY_REDACT_FIELDS}
        return json.dumps(sanitized)
    return json.dumps(data)


def extract_reply_text(message: object) -> str:
    text = getattr(message, "text", None)
    if isinstance(text, str) and text.strip():
        return text.strip()
    content = getattr(message, "content", "")
    if isinstance(content, str):
        return content.strip()
    if isinstance(content, list):
        parts: list[str] = []
        for block in content:
            if isinstance(block, str):
                parts.append(block)
            elif isinstance(block, dict) and block.get("type") == "text":
                parts.append(str(block.get("text", "")))
        return "\n".join(p for p in parts if p).strip()
    return str(content).strip()


model = ChatOpenAI(model="gpt-6-luna")
checkpointer = InMemorySaver()
agent = create_agent(
    model=model,
    tools=[get_order_status],
    system_prompt=build_system_prompt(),
    checkpointer=checkpointer,
)

app = FastAPI(title="Kitebase LangChain Support Agent")


class ChatRequest(BaseModel):
    message: str
    conversation_id: Optional[str] = None


class ChatResponse(BaseModel):
    reply: str


@app.get("/health")
async def health() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/chat", response_model=ChatResponse)
async def chat(req: ChatRequest) -> ChatResponse:
    user_message = req.message.strip()
    if not user_message:
        raise HTTPException(status_code=400, detail="message must not be empty")

    thread_id = req.conversation_id.strip() if req.conversation_id and req.conversation_id.strip() else str(uuid.uuid4())
    try:
        result = await agent.ainvoke(
            {"messages": [{"role": "user", "content": user_message}]},
            config={"configurable": {"thread_id": thread_id}},
        )
    except Exception as exc:
        raise HTTPException(status_code=500, detail=f"agent error: {exc}") from exc

    messages = result.get("messages", [])
    if not messages:
        raise HTTPException(status_code=500, detail="agent returned no messages")

    reply = extract_reply_text(messages[-1])
    if not reply:
        raise HTTPException(status_code=500, detail="agent returned empty reply")

    return ChatResponse(reply=reply)
