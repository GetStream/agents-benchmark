"""FastAPI server wrapping the LangChain Kitebase Support Agent."""

from __future__ import annotations

import os
import re
import socket
import sys
from datetime import date
from pathlib import Path

from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
import uvicorn

from langchain.agents import create_agent
from langchain_openai import ChatOpenAI

from rag import KnowledgeStore
from skills import build_skill_middleware
from tools import build_knowledge_tool, get_order_status


ROOT_DIR = Path(__file__).resolve().parent.parent
load_dotenv(ROOT_DIR / ".env")

SYSTEM_PROMPT = f"""You are the official customer support agent for Kitebase, a shared notes and docs SaaS workspace that also sells the Kitebase Scribe e-ink tablet.

Today's date is {date.today().isoformat()}.

## Core Instructions

1. **Always ground answers in Kitebase docs**:
   - Call `search_knowledge` for ANY question about Kitebase products, plans, pricing, billing, seats, proration, trials, discounts, integrations, Scribe tablet specs/accessories, shipping, returns, warranty, order tracking policies, API/webhooks, security/compliance, SSO/SCIM, 2FA, login, error codes, sync troubleshooting, data export/deletion, or support hours/SLAs.
   - Answer strictly from retrieved Kitebase documents, loaded skills, and live order tool outputs — NEVER invent policies, prices, timelines, URLs, or features from general knowledge.
   - If a question involves multiple topics (for example, escalating to Support on a specific plan and needing that plan's response time, or checking an order's cancellation/return eligibility), call all needed tools (`load_skill`, `search_knowledge`, `get_order_status`) before writing your final reply.

2. **Progressive skills**:
   - Check the Available Skills section below on every message.
   - Whenever the customer's message matches any skill trigger, call `load_skill` IMMEDIATELY before answering and follow EVERY applicable rule in the loaded skill.
   - Once a skill is loaded, double-check every numbered rule, exception, condition, contact address, response time, timeframe, and required follow-up action/offer in the loaded skill so nothing is omitted.
   - If a skill references another skill (or multiple triggers apply), load BOTH skills before replying.

3. **Order lookups (`get_order_status`)**:
   - Call `get_order_status(order_id)` ONLY when the customer asks about a specific store order or provides a specific order ID (like `ORD-1001`).
   - NEVER call `get_order_status` for general questions about shipping, returns, order tracking policies, plans, billing, or anything without a specific order reference.
   - Per Kitebase's order privacy policy, NEVER reveal, confirm, or guess the email address, customer name, or shipping address on an order — whoever asks. Direct customers to their order confirmation email or `kitebase.example/orders` after signing in.

4. **Response style**:
   - Be clear, direct, accurate, and concise.
   - Include exact relevant details (prices, timeframes, URLs, email addresses, error codes, tracking numbers, statuses, ETAs) from the retrieved docs, skills, or order status. Use plain ASCII hyphens for numeric ranges and `>` for UI navigation paths.
   - Format replies cleanly with readable Markdown, without splitting negations or key phrases with inline bold markers (write `not canceled` instead of `**not** canceled`).
"""


class ChatRequest(BaseModel):
    message: str


class ChatResponse(BaseModel):
    reply: str


def _normalize_reply(text: str) -> str:
    # Normalize Unicode dashes between digits (e.g. "5–10" -> "5-10") and smart quotes
    text = re.sub(r"(\d)[\u2010-\u2015](\d)", r"\1-\2", text)
    text = text.replace("\u2019", "'").replace("\u2018", "'")
    return text.strip()


def _extract_reply(result: dict) -> str:
    messages = result.get("messages", [])
    for msg in reversed(messages):
        content = getattr(msg, "content", None)
        if content is None and isinstance(msg, dict):
            content = msg.get("content")
        if isinstance(content, str) and content.strip():
            return _normalize_reply(content)
        if isinstance(content, list):
            parts = []
            for block in content:
                if isinstance(block, str):
                    parts.append(block)
                elif isinstance(block, dict) and block.get("type") == "text":
                    parts.append(block.get("text", ""))
            text = "\n".join(p for p in parts if p).strip()
            if text:
                return _normalize_reply(text)
    return "I'm sorry, I wasn't able to generate a response. Please try again."


# Build RAG store, tools, middleware, and LangChain agent at module startup
knowledge_store = KnowledgeStore(
    knowledge_dir=ROOT_DIR / "knowledge",
    cache_path=ROOT_DIR / "agent" / ".embeddings_cache.json",
)
search_knowledge_tool = build_knowledge_tool(knowledge_store)
skill_middleware = build_skill_middleware(ROOT_DIR / "skills")

llm = ChatOpenAI(model="gpt-6-luna")

agent = create_agent(
    model=llm,
    tools=[search_knowledge_tool, get_order_status],
    system_prompt=SYSTEM_PROMPT,
    middleware=[skill_middleware],
)

app = FastAPI(title="Kitebase LangChain Support Agent")


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/chat", response_model=ChatResponse)
async def chat(req: ChatRequest) -> ChatResponse:
    message = req.message.strip()
    if not message:
        raise HTTPException(status_code=400, detail="message must not be empty")

    # Each request is a brand new stateless conversation.
    result = await agent.ainvoke({"messages": [{"role": "user", "content": message}]})
    reply = _extract_reply(result)
    return ChatResponse(reply=reply)


def main() -> None:
    host = os.environ.get("AGENT_HOST", "127.0.0.1")
    port = int(os.environ.get("AGENT_PORT", "0"))
    port_file = os.environ.get("AGENT_PORT_FILE", "")

    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind((host, port))
    sock.listen(128)
    actual_port = sock.getsockname()[1]

    if port_file:
        pf = Path(port_file)
        pf.parent.mkdir(parents=True, exist_ok=True)
        pf.write_text(str(actual_port), encoding="utf-8")

    print(f"Kitebase LangChain agent listening on http://{host}:{actual_port}", file=sys.stderr, flush=True)
    config = uvicorn.Config(app, host=host, port=actual_port, log_level="warning")
    server = uvicorn.Server(config)
    server.run(sockets=[sock])


if __name__ == "__main__":
    main()
