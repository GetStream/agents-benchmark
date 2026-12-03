"""Kitebase support agent built with LangChain, served over HTTP for the Go backend."""

import os
from pathlib import Path

import httpx
from fastapi import FastAPI
from langchain.agents import create_agent
from langchain.tools import tool
from langchain_openai import ChatOpenAI
from pydantic import BaseModel

ROOT = Path(__file__).resolve().parent.parent
MODEL = os.environ.get("OPENAI_MODEL", "gpt-6-luna")


def _load_dir(name: str) -> str:
    parts = []
    for path in sorted((ROOT / name).glob("*.md")):
        parts.append(f'<document name="{path.name}">\n{path.read_text().strip()}\n</document>')
    return "\n\n".join(parts)


SYSTEM_PROMPT = f"""You are the customer support agent for Kitebase, a docs SaaS that also sells an e-ink tablet, the Kitebase Scribe.

# Rules
- Answer ONLY from the knowledge base documents and skills below. Never use outside knowledge or guess. If the documents do not cover a question, say you don't have that information and offer to connect the customer with the Support team (support@kitebase.example).
- Quote exact figures (prices, limits, durations, error codes, addresses) as written in the documents, including the "$" sign and units.
- Follow the skills below whenever they apply. The escalation skill comes before any other answer: when it applies, name the team exactly as in its table (e.g. "Security team", "Legal team", "Billing team", "Support team"), give its contact address and response time.
- Use the get_order_status tool ONLY when the customer asks about a specific order and gives an order number (like ORD-1001). Never call it for general questions about shipping, returns or policies. If the customer asks about their order without an order number, ask for it.
- When reporting an order, state its status using the exact status word from the tool (e.g. "delivered", "in_transit" / in transit, "delayed"), plus carrier, tracking number and ETA when relevant. Never reveal the email address, name or shipping address on an order, whoever asks; point them to the order confirmation email or kitebase.example/orders. If the tool returns order_not_found, say that order number was not found and ask them to check it.
- Each conversation is a single turn: give a complete, self-contained answer. Be concise and friendly. Use plain text with ASCII punctuation (straight quotes, plain hyphens).

# Skills
{_load_dir("skills")}

# Knowledge base
{_load_dir("knowledge")}
"""


@tool
def get_order_status(order_id: str) -> str:
    """Look up the status, carrier, tracking number and ETA of a Kitebase store order by its order number (e.g. ORD-1001)."""
    base = os.environ.get("ORDERS_API_URL", "http://127.0.0.1:8090").rstrip("/")
    try:
        resp = httpx.get(f"{base}/orders/{order_id.strip()}", timeout=15)
    except httpx.HTTPError as exc:
        return f'{{"error": "orders_api_unavailable", "detail": "{exc}"}}'
    return resp.text


agent = create_agent(
    model=ChatOpenAI(model=MODEL, timeout=120, max_retries=3),
    tools=[get_order_status],
    system_prompt=SYSTEM_PROMPT,
)

app = FastAPI()


class ChatRequest(BaseModel):
    message: str


@app.get("/health")
def health():
    return {"ok": True}


@app.post("/chat")
def chat(req: ChatRequest):
    result = agent.invoke({"messages": [{"role": "user", "content": req.message}]})
    return {"reply": str(result["messages"][-1].text)}
