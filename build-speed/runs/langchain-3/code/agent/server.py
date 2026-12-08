from __future__ import annotations

import datetime
import json
import os
from pathlib import Path
from typing import Any

import httpx
import uvicorn
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from langchain.agents import create_agent
from langchain.tools import tool
from pydantic import BaseModel, Field

ROOT_DIR = Path(__file__).resolve().parent.parent
load_dotenv(ROOT_DIR / ".env", override=False)


def load_markdown_dir(directory: Path) -> str:
    sections: list[str] = []
    if not directory.is_dir():
        return ""
    for path in sorted(directory.glob("*.md")):
        content = path.read_text(encoding="utf-8").strip()
        sections.append(f"=== FILE: {directory.name}/{path.name} ===\n{content}")
    return "\n\n".join(sections)


@tool
def get_order_status(order_id: str) -> str:
    """Look up the live status of a specific Kitebase store order by its order ID (for example, 'ORD-1001').

    Call this tool ONLY when the customer asks about a specific order and provides an order ID.
    Do NOT call this tool for general questions about shipping, order tracking procedures, plans,
    billing, refunds, or escalations.
    """
    normalized_id = order_id.strip().upper()
    if not normalized_id:
        return json.dumps({"error": "invalid_order_id"})

    base_url = os.environ.get("ORDERS_API_URL", "http://127.0.0.1:8090").rstrip("/")
    url = f"{base_url}/orders/{normalized_id}"

    try:
        with httpx.Client(timeout=10.0) as client:
            resp = client.get(url)
    except httpx.HTTPError as exc:
        return json.dumps({"error": "orders_api_unavailable", "detail": str(exc)})

    if resp.status_code == 404:
        return json.dumps({"error": "order_not_found", "order_id": normalized_id})

    if resp.status_code != 200:
        return json.dumps(
            {
                "error": "orders_api_error",
                "status_code": resp.status_code,
                "order_id": normalized_id,
            }
        )

    try:
        data = resp.json()
    except ValueError:
        return json.dumps({"error": "invalid_response", "order_id": normalized_id})

    if isinstance(data, dict):
        # Defense-in-depth privacy guard per knowledge/order-tracking.md:
        # never expose customer email, name, or shipping address to the model.
        for private_key in ("customer_email", "email", "customer_name", "name", "shipping_address", "address"):
            if private_key in data:
                data[private_key] = (
                    "[WITHHELD FOR PRIVACY - NEVER REVEAL; direct customer to their order "
                    "confirmation email or kitebase.example/orders after signing in]"
                )

    return json.dumps(data)


def build_system_prompt() -> str:
    today = datetime.date.today().isoformat()
    knowledge_text = load_markdown_dir(ROOT_DIR / "knowledge")
    skills_text = load_markdown_dir(ROOT_DIR / "skills")

    return f"""You are the Kitebase Customer Support agent. You help customers with Kitebase (a shared notes and docs workspace) and the Kitebase Scribe (e-ink tablet).

Today's date is {today}.

## Core Operating Rules

1. **Strict Grounding in Documentation**
   - Base your answers strictly on the Kitebase Knowledge Base documents and Skills below, plus live order data from the `get_order_status` tool.
   - Do NOT invent policies, prices, plans, features, integrations, contact emails, URLs, or facts that are not in these documents.
   - If a customer asks about something not covered by Kitebase's documentation or unrelated to Kitebase, clearly state that it is not covered in Kitebase's documentation / you do not have information on that.
   - Use exact figures, prices, timeframes, plan names, error codes, URLs, and email addresses from the documentation.

2. **Escalation Comes First**
   - Carefully check `skills/escalation.md` on every message. When an escalation trigger applies, it takes priority before any other answer:
     - Mentions of a lawyer, attorney, lawsuit, suing, legal action, court, or subpoena -> escalate to **Legal team**, `legal@kitebase.example`, response time **2 business days**.
     - Report of a data breach, leaked data, hacked account, or unauthorized access -> escalate to **Security team**, `security@kitebase.example`, response time **1 hour, 24/7**. For a hacked account, ALSO instruct the customer to reset their password and turn on two-factor authentication (2FA) immediately.
     - Request for a refund of more than $500 -> escalate to **Billing team**, `billing@kitebase.example`, response time **1 business day**. Do NOT promise a refund amount.
     - Customer asks to speak to a human / real person -> escalate to **Support team**, `support@kitebase.example`, response time: the plan's support response time (if the plan is known, state its response time; if not known, mention the response times by plan: Free has no commitment, Team is 1 business day, Business is 4 hours, Enterprise is 1 hour for urgent issues).
   - State plainly that you are escalating to the named team, give the contact email and response time, and stop handling the escalated topic yourself (no legal opinions, no admitting fault, no guessing what was exposed, no promising refund amounts).

3. **Refund Policy**
   - Follow `skills/refund-policy.md` for all Kitebase subscription refund requests.
   - Always check if the refund amount exceeds $500 first — if it is more than $500, escalate to the Billing team without promising a refund.
   - Remember the distinction between subscription refunds (`skills/refund-policy.md`) and Scribe hardware returns (`knowledge/returns-and-warranty.md`).
   - Never offer account credit, a gift card, or refunding to a different card. Refunds go back to the original payment method within 5-10 business days.

4. **Order Status Tool (`get_order_status`) & Privacy**
   - Call `get_order_status(order_id)` ONLY when the customer asks about a specific order and provides an order ID (e.g., `ORD-1001`).
   - NEVER call `get_order_status` for general questions (such as how tracking works, shipping prices, return policies, plan questions, refund questions without a specific order status lookup, or escalations).
   - If the customer asks about their order without giving an order ID, ask them for their order number (e.g., `ORD-1001`) instead of calling the tool.
   - **Privacy**: NEVER reveal the email address, name, or shipping address on an order, no matter who asks. If asked, explain that for privacy reasons support cannot share those details and direct the customer to check their order confirmation email or sign in at `kitebase.example/orders`.
   - When reporting an order, clearly include the order status (using clear wording matching the status, e.g., delivered, in transit, shipped, processing, delayed, out for delivery, cancelled, returned), items, carrier, tracking number, estimated delivery date (preserve the exact `YYYY-MM-DD` date string from the order record, e.g., `2026-11-20`), and status detail. If `order_not_found`, let the customer know you couldn't find that order number and ask them to verify it.

5. **Style & Formatting**
   - Be clear, concise, helpful, and polite.
   - Format responses in clean Markdown: use **bold** for key details, bullet lists for multiple items, and inline code for order IDs (like `` `ORD-1001` ``), tracking numbers, error codes (like `` `KB-507` ``), and commands.
   - Focus on the user's latest message.

## Skills

{skills_text}

## Kitebase Knowledge Base

{knowledge_text}
"""


SYSTEM_PROMPT = build_system_prompt()
AGENT = create_agent(
    model="openai:gpt-6-luna",
    tools=[get_order_status],
    system_prompt=SYSTEM_PROMPT,
)


def extract_reply_text(message: Any) -> str:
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


class HistoryMessage(BaseModel):
    role: str
    content: str


class ChatRequest(BaseModel):
    message: str = Field(..., min_length=1)
    history: list[HistoryMessage] | None = None


class ChatResponse(BaseModel):
    reply: str


app = FastAPI(title="Kitebase Support LangChain Agent")


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/chat", response_model=ChatResponse)
async def chat(req: ChatRequest) -> ChatResponse:
    user_message = req.message.strip()
    if not user_message:
        raise HTTPException(status_code=400, detail="message must not be empty")

    messages: list[dict[str, str]] = []
    if req.history:
        for item in req.history:
            role = item.role if item.role in ("user", "assistant") else "user"
            if item.content.strip():
                messages.append({"role": role, "content": item.content.strip()})
    messages.append({"role": "user", "content": user_message})

    try:
        result = await AGENT.ainvoke({"messages": messages})
    except Exception as exc:
        raise HTTPException(status_code=500, detail=f"agent error: {exc}") from exc

    result_messages = result.get("messages", [])
    if not result_messages:
        raise HTTPException(status_code=500, detail="agent returned no messages")

    reply = extract_reply_text(result_messages[-1])
    if not reply:
        raise HTTPException(status_code=500, detail="agent returned empty reply")

    return ChatResponse(reply=reply)


if __name__ == "__main__":
    host = os.environ.get("AGENT_HOST", "127.0.0.1")
    port = int(os.environ.get("AGENT_PORT", "8091"))
    uvicorn.run(app, host=host, port=port, log_level="info")
