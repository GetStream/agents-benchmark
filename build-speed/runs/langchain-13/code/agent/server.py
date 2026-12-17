"""FastAPI server wrapping the Kitebase LangChain support agent."""

from __future__ import annotations

import logging
import uuid
from contextlib import asynccontextmanager
from typing import Any, Optional

from fastapi import FastAPI, HTTPException
from pydantic import BaseModel

from agent.support_agent import create_kitebase_agent

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
logger = logging.getLogger("kitebase.agent")

_agent: Any = None


@asynccontextmanager
async def lifespan(_app: FastAPI):
    global _agent
    logger.info("Initializing Kitebase LangChain support agent...")
    _agent = create_kitebase_agent()
    logger.info("Kitebase LangChain support agent is ready.")
    yield
    _agent = None


app = FastAPI(title="Kitebase Support LangChain Agent", lifespan=lifespan)


class ChatRequest(BaseModel):
    message: str
    session_id: Optional[str] = None


class ChatResponse(BaseModel):
    reply: str


def _extract_reply_text(result: dict) -> str:
    messages = result.get("messages", [])
    for msg in reversed(messages):
        msg_type = getattr(msg, "type", None) or (msg.get("type") if isinstance(msg, dict) else None)
        if msg_type == "ai":
            content = getattr(msg, "content", None) if not isinstance(msg, dict) else msg.get("content")
            if isinstance(content, str) and content.strip():
                return content.strip()
            if isinstance(content, list):
                parts = []
                for block in content:
                    if isinstance(block, str):
                        parts.append(block)
                    elif isinstance(block, dict) and block.get("type") == "text":
                        parts.append(str(block.get("text", "")))
                joined = "".join(parts).strip()
                if joined:
                    return joined
    return ""


@app.get("/health")
async def health():
    if _agent is None:
        raise HTTPException(status_code=503, detail="Agent not initialized")
    return {"status": "ok"}


@app.post("/chat", response_model=ChatResponse)
async def chat(req: ChatRequest):
    if _agent is None:
        raise HTTPException(status_code=503, detail="Agent not initialized")
    message = req.message.strip()
    if not message:
        raise HTTPException(status_code=400, detail="message must not be empty")

    # Each request without session_id starts a brand new conversation.
    thread_id = req.session_id.strip() if req.session_id and req.session_id.strip() else str(uuid.uuid4())
    config = {
        "configurable": {"thread_id": thread_id},
        "recursion_limit": 25,
    }

    try:
        result = await _agent.ainvoke(
            {"messages": [{"role": "user", "content": message}]},
            config=config,
        )
    except Exception as exc:
        logger.exception("Agent invocation failed")
        raise HTTPException(status_code=500, detail=f"Agent error: {exc}") from exc

    reply = _extract_reply_text(result)
    if not reply:
        raise HTTPException(status_code=500, detail="Agent returned an empty reply")
    return ChatResponse(reply=reply)
