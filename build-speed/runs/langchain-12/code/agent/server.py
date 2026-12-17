import argparse
import hashlib
import json
import logging
import os
import re
import socket
import uuid
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any, Callable, Optional, TypedDict
from urllib.parse import quote

import httpx
import uvicorn
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from langchain.agents import create_agent
from langchain.agents.middleware import AgentMiddleware, ModelRequest, ModelResponse
from langchain.messages import SystemMessage
from langchain.tools import tool
from langchain_core.documents import Document
from langchain_core.vectorstores import InMemoryVectorStore
from langchain_openai import ChatOpenAI, OpenAIEmbeddings
from langchain_text_splitters import RecursiveCharacterTextSplitter
from langgraph.checkpoint.memory import InMemorySaver
from pydantic import BaseModel
from rank_bm25 import BM25Okapi

logging.basicConfig(level=logging.INFO, format="[agent] %(levelname)s %(message)s")
logger = logging.getLogger("kitebase-agent")

PROJECT_ROOT = Path(__file__).resolve().parent.parent
KNOWLEDGE_DIR = PROJECT_ROOT / "knowledge"
SKILLS_DIR = PROJECT_ROOT / "skills"
CACHE_DIR = Path(__file__).resolve().parent / ".cache"

# Load .env from project root without overriding process env vars (e.g. ORDERS_API_URL)
load_dotenv(PROJECT_ROOT / ".env", override=False)


class SkillMetadata(TypedDict):
    name: str
    description: str
    path: Path


# Trigger descriptions exposed upfront for progressive skill discovery.
# Full instructions live in skills/*.md and are loaded on-demand via load_skill.
SKILL_TRIGGER_DESCRIPTIONS: dict[str, str] = {
    "escalation": (
        "Use this skill when a conversation must go to a person at Kitebase — "
        "such as when the customer asks for a human, mentions a lawyer/attorney/"
        "lawsuit/legal action/court/subpoena, reports a data breach/leaked data/"
        "hacked account/unauthorized access, or requests a refund over $500. "
        "When it applies, load this skill before giving any other answer."
    ),
    "refund-policy": (
        "Use this skill when a customer asks for a refund or their money back "
        "for a Kitebase subscription charge (including recent, older, or duplicate charges)."
    ),
}


def discover_skills(skills_dir: Path) -> list[SkillMetadata]:
    skills: list[SkillMetadata] = []
    for path in sorted(skills_dir.glob("*.md")):
        name = path.stem
        if name in SKILL_TRIGGER_DESCRIPTIONS:
            desc = SKILL_TRIGGER_DESCRIPTIONS[name]
        else:
            # Fallback: extract first non-heading non-empty line as trigger description
            desc = f"Instructions for {name}."
            for line in path.read_text(encoding="utf-8").splitlines():
                stripped = line.strip()
                if stripped and not stripped.startswith("#"):
                    desc = stripped
                    break
        skills.append({"name": name, "description": desc, "path": path})
    return skills


def tokenize_for_bm25(text: str) -> list[str]:
    lowered = text.lower()
    # Keep hyphenated tokens (e.g. kb-409, ord-1001, 24/7) and also split sub-tokens
    tokens = re.findall(r"[a-z0-9]+(?:[-/.][a-z0-9]+)*", lowered)
    expanded: list[str] = []
    for tok in tokens:
        expanded.append(tok)
        if "-" in tok or "/" in tok or "." in tok:
            parts = [p for p in re.split(r"[-/.]", tok) if p]
            expanded.extend(parts)
    return expanded


def compute_knowledge_hash(knowledge_dir: Path) -> str:
    h = hashlib.sha256()
    for path in sorted(knowledge_dir.glob("*.md")):
        h.update(path.name.encode("utf-8"))
        h.update(b"\0")
        h.update(path.read_bytes())
        h.update(b"\0")
    return h.hexdigest()


class HybridKnowledgeStore:
    """Hybrid dense (OpenAIEmbeddings + InMemoryVectorStore) + sparse (BM25) RAG store."""

    def __init__(self, knowledge_dir: Path, cache_dir: Path) -> None:
        self.knowledge_dir = knowledge_dir
        self.cache_dir = cache_dir
        self.embeddings = OpenAIEmbeddings(model="text-embedding-3-small")
        self.chunks: list[Document] = []
        self.vector_store: Optional[InMemoryVectorStore] = None
        self.bm25: Optional[BM25Okapi] = None

    def initialize(self) -> None:
        raw_docs: list[Document] = []
        for path in sorted(self.knowledge_dir.glob("*.md")):
            text = path.read_text(encoding="utf-8").strip()
            title = path.stem
            for line in text.splitlines():
                if line.startswith("# "):
                    title = line[2:].strip()
                    break
            raw_docs.append(
                Document(
                    page_content=text,
                    metadata={"source": path.name, "title": title},
                )
            )

        splitter = RecursiveCharacterTextSplitter(
            chunk_size=1400,
            chunk_overlap=200,
            separators=["\n## ", "\n### ", "\n\n", "\n", " "],
        )
        self.chunks = splitter.split_documents(raw_docs)

        # Build BM25 sparse index over chunks (including title/source for keyword matching)
        corpus_tokens = [
            tokenize_for_bm25(
                f"{doc.metadata.get('source', '')} {doc.metadata.get('title', '')} {doc.page_content}"
            )
            for doc in self.chunks
        ]
        self.bm25 = BM25Okapi(corpus_tokens)

        # Build or load cached InMemoryVectorStore
        self.cache_dir.mkdir(parents=True, exist_ok=True)
        store_path = self.cache_dir / "vectorstore.json"
        hash_path = self.cache_dir / "knowledge.sha256"
        current_hash = compute_knowledge_hash(self.knowledge_dir)

        if (
            store_path.exists()
            and hash_path.exists()
            and hash_path.read_text(encoding="utf-8").strip() == current_hash
        ):
            logger.info("Loading cached knowledge vector store (%d chunks)", len(self.chunks))
            self.vector_store = InMemoryVectorStore.load(str(store_path), self.embeddings)
        else:
            logger.info("Embedding %d knowledge chunks into InMemoryVectorStore...", len(self.chunks))
            vs = InMemoryVectorStore(self.embeddings)
            vs.add_documents(self.chunks)
            vs.dump(str(store_path))
            hash_path.write_text(current_hash, encoding="utf-8")
            self.vector_store = vs
            logger.info("Knowledge vector store ready and cached.")

    def search(self, query: str, k: int = 6) -> list[Document]:
        assert self.vector_store is not None and self.bm25 is not None
        dense_docs = self.vector_store.similarity_search(query, k=10)

        q_tokens = tokenize_for_bm25(query)
        bm25_scores = self.bm25.get_scores(q_tokens) if q_tokens else [0.0] * len(self.chunks)
        top_sparse_indices = sorted(
            range(len(self.chunks)),
            key=lambda i: bm25_scores[i],
            reverse=True,
        )[:10]
        sparse_docs = [self.chunks[i] for i in top_sparse_indices if bm25_scores[i] > 0]

        # Reciprocal Rank Fusion (RRF)
        smoothing = 60
        scores: dict[str, float] = {}
        docs_by_key: dict[str, Document] = {}
        for result_list in (dense_docs, sparse_docs):
            for rank, doc in enumerate(result_list):
                key = f"{doc.metadata.get('source', '')}::{doc.page_content}"
                docs_by_key[key] = doc
                scores[key] = scores.get(key, 0.0) + 1.0 / (smoothing + rank)

        ranked_keys = sorted(scores.keys(), key=lambda key: scores[key], reverse=True)
        return [docs_by_key[key] for key in ranked_keys[:k]]


# Global runtime instances initialized on startup
knowledge_store = HybridKnowledgeStore(KNOWLEDGE_DIR, CACHE_DIR)
SKILLS = discover_skills(SKILLS_DIR)
agent_graph: Any = None


@tool
def search_knowledge(query: str) -> str:
    """Search the Kitebase knowledge base for documentation, product details, plans, pricing, billing, shipping, returns, warranty, order tracking policies, privacy rules, integrations, troubleshooting, and SLAs.

    Always use this tool to retrieve authoritative Kitebase facts before answering.
    You may call it multiple times with different queries for multi-part questions.
    """
    docs = knowledge_store.search(query, k=6)
    if not docs:
        return "No relevant knowledge base passages found."
    parts = []
    for doc in docs:
        source = doc.metadata.get("source", "unknown")
        parts.append(f"[Source: {source}]\n{doc.page_content}")
    return "\n\n---\n\n".join(parts)


@tool
def load_skill(skill_name: str) -> str:
    """Load the full instructions for a Kitebase support skill on demand.

    Call this tool when a conversation matches one of the available skills listed
    in the system prompt. Pass the skill's name (e.g. 'escalation' or 'refund-policy').
    """
    normalized = skill_name.strip().lower().replace("_", "-").replace(" ", "-")
    if normalized.endswith(".md"):
        normalized = normalized[:-3]
    for skill in SKILLS:
        if skill["name"].lower() == normalized:
            content = skill["path"].read_text(encoding="utf-8")
            logger.info("Loaded skill on demand: %s", skill["name"])
            return f"Loaded skill '{skill['name']}':\n\n{content}"
    available = ", ".join(s["name"] for s in SKILLS)
    return f"Skill '{skill_name}' not found. Available skills: {available}"


@tool
def get_order_status(order_id: str) -> str:
    """Look up live status for a specific Kitebase store order by its order ID (for example, 'ORD-1001').

    IMPORTANT: Use this tool ONLY when the customer asks about a specific order ID.
    Do NOT call this tool for general questions about shipping, returns, or how order tracking works.
    """
    cleaned = order_id.strip().upper()
    base_url = os.environ.get("ORDERS_API_URL", "http://127.0.0.1:8090").rstrip("/")
    url = f"{base_url}/orders/{quote(cleaned, safe='')}"
    logger.info("Calling orders API: GET %s", url)
    try:
        with httpx.Client(timeout=10.0) as client:
            resp = client.get(url)
        if resp.status_code == 200:
            return resp.text
        if resp.status_code == 404:
            return json.dumps({"error": "order_not_found", "order_id": cleaned})
        return json.dumps(
            {"error": f"orders_api_error_{resp.status_code}", "detail": resp.text}
        )
    except Exception as exc:
        logger.exception("Orders API call failed")
        return json.dumps({"error": "orders_api_unreachable", "detail": str(exc)})


class SkillMiddleware(AgentMiddleware):
    """LangChain AgentMiddleware that exposes only skill names and trigger descriptions upfront."""

    tools = [load_skill]

    def __init__(self, skills: list[SkillMetadata]) -> None:
        lines = [f"- **{s['name']}**: {s['description']}" for s in skills]
        self.skills_addendum = (
            "\n\n## Available Skills (Progressive Disclosure)\n\n"
            + "\n".join(lines)
            + "\n\nWhen a customer's message matches any skill above, call `load_skill` "
            "to load its full instructions before replying, and follow those instructions strictly. "
            "If one loaded skill instructs you to consult another skill (for example, escalating a refund), "
            "call `load_skill` for that second skill as well before replying."
        )

    def _inject_skills(self, request: ModelRequest) -> ModelRequest:
        new_content = list(request.system_message.content_blocks) + [
            {"type": "text", "text": self.skills_addendum}
        ]
        new_system_message = SystemMessage(content=new_content)
        return request.override(system_message=new_system_message)

    def wrap_model_call(
        self,
        request: ModelRequest,
        handler: Callable[[ModelRequest], ModelResponse],
    ) -> ModelResponse:
        return handler(self._inject_skills(request))

    async def awrap_model_call(
        self,
        request: ModelRequest,
        handler: Callable[[ModelRequest], Any],
    ) -> ModelResponse:
        return await handler(self._inject_skills(request))


BASE_SYSTEM_PROMPT = """You are Kitebase Support, a helpful, accurate, and concise customer support agent for Kitebase (a docs SaaS workspace and maker of the Kitebase Scribe e-ink tablet).

## Core Operating Rules

1. **Knowledge grounding (RAG):**
   - Answer questions ONLY from passages retrieved via `search_knowledge`, loaded skills via `load_skill`, and live order data from `get_order_status`.
   - Never rely on your own general knowledge or invent Kitebase prices, limits, policies, URLs, emails, or features.
   - Always call `search_knowledge` when answering questions about Kitebase products, plans, billing, policies, troubleshooting, integrations, security, shipping, returns, warranty, or order tracking/privacy rules. For multi-part questions, call `search_knowledge` with focused queries as needed.
   - If the retrieved documentation does not contain the answer, state clearly that you don't have that information in Kitebase's documentation.
   - Preserve exact prices, figures, percentages, durations, error codes, tracking numbers, dates (e.g. `YYYY-MM-DD`), URLs, and email addresses from the docs and tool outputs.

2. **Progressive skills:**
   - Before answering, check whether any available skill applies to the customer's message.
   - If an escalation trigger applies, load `escalation` first — escalation takes priority over any other answer.
   - If a customer asks for a subscription refund, load `refund-policy`. If the refund rule requires escalation (e.g., over $500), also load `escalation` and follow it.

3. **Order lookups (`get_order_status`):**
   - Call `get_order_status(order_id)` ONLY when the customer asks about a specific order ID (like `ORD-1001`).
   - NEVER call `get_order_status` for general questions that do not ask about a specific order.
   - Whenever a customer asks about a specific order, ALSO call `search_knowledge` for Kitebase's order tracking and privacy policy so you follow every privacy and handling rule (for example, never revealing restricted personal data from an order record).
   - When reporting a found order, include all relevant non-private details from the order record (order ID, items, status, carrier, tracking number, ETA/date in its exact `YYYY-MM-DD` format if present, and status detail), while strictly withholding `customer_email` and any personal info per Kitebase's privacy policy.
   - If the order is not found, let the customer know cleanly and ask them to verify the order number.

4. **Conversation handling & formatting:**
   - Format replies in clean, readable Markdown (bold for emphasis, bullet or numbered lists when helpful, inline code for order IDs, tracking numbers, and error codes).
   - Be direct, polite, and concise. Include exact relevant figures, emails, URLs, and timeframes from the docs or loaded skills.
   - If the customer moves on to a new, unrelated topic in a later message, handle the new topic freshly using the appropriate tools.
"""


def build_agent():
    model = ChatOpenAI(model="gpt-6-luna")
    return create_agent(
        model=model,
        tools=[search_knowledge, get_order_status],
        system_prompt=BASE_SYSTEM_PROMPT,
        middleware=[SkillMiddleware(SKILLS)],
        checkpointer=InMemorySaver(),
    )


def extract_reply_text(result: dict[str, Any]) -> str:
    messages = result.get("messages", [])
    if not messages:
        return ""
    last = messages[-1]
    content = getattr(last, "content", "")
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


@asynccontextmanager
async def lifespan(_app: FastAPI):
    global agent_graph
    knowledge_store.initialize()
    agent_graph = build_agent()
    logger.info("LangChain agent initialized with %d skills.", len(SKILLS))
    yield


app = FastAPI(title="Kitebase LangChain Support Agent", lifespan=lifespan)


class ChatRequest(BaseModel):
    message: str
    session_id: Optional[str] = None


class ChatResponse(BaseModel):
    reply: str


@app.get("/health")
async def health():
    if agent_graph is None:
        raise HTTPException(status_code=503, detail="Agent not ready")
    return {"status": "ok"}


@app.post("/chat", response_model=ChatResponse)
async def chat(req: ChatRequest):
    if agent_graph is None:
        raise HTTPException(status_code=503, detail="Agent not ready")
    message = req.message.strip()
    if not message:
        raise HTTPException(status_code=400, detail="message is required")

    # Each request without session_id starts a brand-new conversation thread
    thread_id = req.session_id.strip() if req.session_id and req.session_id.strip() else str(uuid.uuid4())
    config = {"configurable": {"thread_id": thread_id}}
    try:
        result = await agent_graph.ainvoke(
            {"messages": [{"role": "user", "content": message}]},
            config=config,
        )
        reply = extract_reply_text(result)
        return ChatResponse(reply=reply)
    except Exception as exc:
        logger.exception("Agent invocation failed")
        raise HTTPException(status_code=500, detail=f"Agent error: {exc}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Kitebase LangChain Agent Server")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=0)
    parser.add_argument("--port-file", default="")
    args = parser.parse_args()

    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind((args.host, args.port))
    actual_port = sock.getsockname()[1]
    sock.listen(128)
    sock.set_inheritable(True)

    if args.port_file:
        tmp_path = f"{args.port_file}.tmp"
        Path(tmp_path).write_text(str(actual_port), encoding="utf-8")
        os.replace(tmp_path, args.port_file)

    logger.info("Starting LangChain agent server on %s:%d", args.host, actual_port)
    config = uvicorn.Config(app, host=args.host, port=actual_port, log_level="warning")
    server = uvicorn.Server(config)
    server.run(sockets=[sock])


if __name__ == "__main__":
    main()
