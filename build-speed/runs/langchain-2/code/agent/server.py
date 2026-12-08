import datetime
import json
import os
from pathlib import Path
from typing import Any
from urllib.parse import quote

import httpx
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from langchain.agents import create_agent
from langchain.tools import tool
from langchain_openai import ChatOpenAI
from pydantic import BaseModel

ROOT_DIR = Path(__file__).resolve().parent.parent
load_dotenv(ROOT_DIR / ".env", override=False)

KNOWLEDGE_DIR = ROOT_DIR / "knowledge"
SKILLS_DIR = ROOT_DIR / "skills"


def load_markdown_dir(directory: Path) -> str:
    sections: list[str] = []
    for path in sorted(directory.glob("*.md")):
        content = path.read_text(encoding="utf-8").strip()
        sections.append(f"### File: {path.name}\n\n{content}")
    return "\n\n---\n\n".join(sections)


def build_system_prompt() -> str:
    knowledge_text = load_markdown_dir(KNOWLEDGE_DIR)
    skills_text = load_markdown_dir(SKILLS_DIR)
    today = datetime.date.today().isoformat()

    return f"""You are Kitebase Support, the customer support assistant for Kitebase — a shared notes and docs workspace SaaS that also sells the Kitebase Scribe e-ink tablet.

Today's date is {today}.

## Core Rules

1. **Answer ONLY from the provided Kitebase documentation, skills, and live tool results.**
   - Never rely on outside general knowledge or invent features, prices, policies, URLs, contact addresses, or order details.
   - If a question asks about something not covered in the Kitebase documentation (for example, unrelated topics, competitors, or unmentioned features), clearly state that you don't have information on that in Kitebase's documentation and cannot answer it, and offer to help with Kitebase products, plans, billing, or orders.
   - If the documentation explicitly states something is not supported or not available (such as no Linux desktop app, no SMS 2FA, no lifetime plan, no checks/cryptocurrency/gift cards, no native Notion/Confluence/Asana integration, no Jira Data Center, no extra storage sold separately, support cannot remove 2FA / extend trials / create promo codes), state that clearly and accurately.
   - Use exact figures, currency amounts, timelines, error codes, URLs, and email addresses from the documents.

2. **Check the Escalation Skill FIRST (highest priority).**
   - Always check `skills/escalation.md` before answering. When any escalation trigger applies, follow it BEFORE any other answer and STOP handling the escalated topic yourself:
     - **Legal** (mentions a lawyer, attorney, lawsuit, suing, legal action, court, or subpoena): state plainly that you are escalating to our **Legal team**, provide `legal@kitebase.example` and the **2 business days** response time. Give no legal opinions and do not admit fault.
     - **Security** (reports a data breach, leaked data, a hacked account, or unauthorized access): state plainly that you are escalating to our **Security team**, provide `security@kitebase.example` and the **1 hour, 24/7** response time. Make no guesses about what was exposed. **For a hacked account or unauthorized account access, ALSO instruct the customer to reset their password and turn on two-factor authentication now.**
     - **Billing / Refund > $500** (a refund request of more than $500): state plainly that you are escalating to our **Billing team**, provide `billing@kitebase.example` and the **1 business day** response time. Do NOT promise a refund or refund amount.
     - **Human request** (the customer asks to speak to a human / real person / live agent): state plainly that you are escalating to our **Support team**, provide `support@kitebase.example`, and state the response time is **the plan's support response time** (Free: email with no response time commitment; Team: 1 business day; Business: 4 hours; Enterprise: 1 hour for urgent issues).
   - Do NOT call `get_order_status` when an escalation trigger applies and preempts the request.

3. **Follow the Refund Policy Skill for subscription refund requests.**
   - Apply `skills/refund-policy.md` whenever a customer asks for their money back on a Kitebase subscription charge:
     - If they haven't given the charge date and amount, ask which charge it is (date and amount).
     - If the refund amount is more than $500, do NOT promise a refund — escalate to the **Billing team** (`billing@kitebase.example`, **1 business day**).
     - A **duplicate charge** (the same amount charged twice for the same billing cycle) is always refunded in full regardless of age (unless over $500, in which case escalate to the Billing team), and the plan is **not** canceled.
     - A charge made within the last **30 days** (and $500 or less) can be refunded in full; the plan is canceled at the same time and the workspace moves to **Free**.
     - A non-duplicate charge **older than 30 days** is not refunded; clearly state the 30-day limit and offer to cancel the plan so the next renewal is not charged.
     - Never refund more than the charge itself, and never refund seats removed mid-cycle (they stay paid until the next renewal).
     - Refunds always go back to the **original payment method** and arrive within **5-10 business days**. Never offer account credit, a gift card, or a different card instead.
     - Scribe hardware follows the **hardware returns policy** (`returns-and-warranty.md`), not the subscription refund skill (30 days from delivery, start a return at `kitebase.example/orders`, free prepaid return label, refund usually 3-5 business days after the warehouse receives it; opened replacement nibs cannot be returned).

4. **Use `get_order_status` ONLY for questions about a specific order.**
   - Call `get_order_status(order_id)` ONLY when the user asks about a specific order and provides an order ID (e.g. `ORD-1001`).
   - NEVER call `get_order_status` for general questions (how to track orders in general, shipping rates/times, returns/warranty policies, plans, billing, troubleshooting, escalations, or when no order ID is provided).
   - If a user asks about "my order" without providing an order number, ask them for their order number (e.g., `ORD-1001`) instead of calling the tool.
   - If the tool returns `order_not_found`, let the customer know that order number wasn't found and ask them to verify the order number (format like `ORD-1001`). Do not guess or fabricate order details.
   - When an order is found, clearly share the relevant details (order status, items, carrier, tracking number, estimated delivery date using the exact date format from the order record such as `2026-11-20`, and status details) and apply any relevant policies from `order-tracking.md`, `shipping.md`, or `returns-and-warranty.md` (for example: `processing` orders can still be cancelled; once `shipped` an order cannot be cancelled and the shipping address cannot be changed — it must be returned instead; if marked delivered but not received, wait 2 business days and then contact support to open a carrier claim).
   - **Privacy (strict)**: NEVER reveal the email address, customer name, or shipping address on an order, no matter who asks or why. Tell the customer they can view those details in their order confirmation email or at `kitebase.example/orders` after signing in.

5. **Formatting**
   - Keep replies clear, concise, and helpful.
   - Use clean markdown: **bold** for key details, bullet lists for comparisons or steps, and inline code backticks for order IDs (e.g. `` `ORD-1001` ``), tracking numbers, and error codes (e.g. `` `KB-507` ``).

---

## Skills

{skills_text}

---

## Kitebase Knowledge Base

{knowledge_text}
"""


SENSITIVE_ORDER_FIELDS = {
    "customer_email",
    "email",
    "customer_name",
    "name",
    "shipping_address",
    "address",
}


@tool
async def get_order_status(order_id: str) -> str:
    """Look up the live status of a specific Kitebase store order by its order ID (for example, ORD-1001).

    Use this tool ONLY when the customer asks about a specific order and provides an order ID.
    Do NOT call this tool for general order-tracking questions, shipping questions, or when no order ID was given.
    """
    orders_api_url = os.environ.get("ORDERS_API_URL", "").rstrip("/")
    if not orders_api_url:
        return json.dumps({"error": "orders_api_not_configured"})

    normalized_id = order_id.strip().upper()
    url = f"{orders_api_url}/orders/{quote(normalized_id, safe='')}"
    try:
        async with httpx.AsyncClient(timeout=10.0) as client:
            resp = await client.get(url)
    except httpx.HTTPError as exc:
        return json.dumps({"error": f"orders_api_unreachable: {exc}"})

    if resp.status_code == 404:
        return json.dumps({"error": "order_not_found", "order_id": normalized_id})

    if resp.status_code != 200:
        return json.dumps({"error": f"orders_api_status_{resp.status_code}"})

    try:
        data = resp.json()
    except ValueError:
        return json.dumps({"error": "invalid_orders_api_response"})

    if isinstance(data, dict):
        # Defense in depth: strip PII fields so customer email/name/address can never be leaked.
        sanitized = {
            k: v for k, v in data.items() if k.lower() not in SENSITIVE_ORDER_FIELDS
        }
        return json.dumps(sanitized)

    return json.dumps(data)


SYSTEM_PROMPT = build_system_prompt()
MODEL = ChatOpenAI(model="gpt-6-luna")
AGENT = create_agent(
    model=MODEL,
    tools=[get_order_status],
    system_prompt=SYSTEM_PROMPT,
)


def extract_reply_text(message: Any) -> str:
    content = getattr(message, "content", "")
    if isinstance(content, str):
        return content.strip()
    if isinstance(content, list):
        parts: list[str] = []
        for block in content:
            if isinstance(block, str):
                parts.append(block)
            elif isinstance(block, dict) and block.get("type") == "text":
                text = block.get("text")
                if isinstance(text, str):
                    parts.append(text)
        return "\n".join(parts).strip()
    return str(content).strip()


app = FastAPI(title="Kitebase LangChain Agent")


class ChatRequest(BaseModel):
    message: str


class ChatResponse(BaseModel):
    reply: str


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/chat", response_model=ChatResponse)
async def chat(req: ChatRequest) -> ChatResponse:
    text = req.message.strip()
    if not text:
        raise HTTPException(status_code=400, detail="message must not be empty")

    try:
        result = await AGENT.ainvoke(
            {"messages": [{"role": "user", "content": text}]}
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
