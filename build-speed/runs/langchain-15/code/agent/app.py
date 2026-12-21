import hashlib
import json
import logging
import os
import re
import uuid
from pathlib import Path
from typing import Any, Callable, TypedDict

import httpx
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException
from langchain.agents import create_agent
from langchain.agents.middleware import AgentMiddleware, ModelRequest, ModelResponse
from langchain.tools import tool
from langchain_core.documents import Document
from langchain_core.messages import AIMessage, SystemMessage
from langchain_core.vectorstores import InMemoryVectorStore
from langchain_openai import ChatOpenAI, OpenAIEmbeddings
from langchain_text_splitters import RecursiveCharacterTextSplitter
from langgraph.checkpoint.memory import InMemorySaver
from pydantic import BaseModel
from rank_bm25 import BM25Okapi

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger("kitebase-agent")

ROOT_DIR = Path(__file__).resolve().parent.parent
KNOWLEDGE_DIR = ROOT_DIR / "knowledge"
SKILLS_DIR = ROOT_DIR / "skills"
CACHE_DIR = Path(__file__).resolve().parent / ".cache"

# Load .env without overriding already-set environment variables (like ORDERS_API_URL).
load_dotenv(ROOT_DIR / ".env", override=False)


class SkillMeta(TypedDict):
    name: str
    description: str
    path: Path


# Short trigger descriptions only (full skill instructions stay in skills/*.md and are loaded on demand).
SKILL_TRIGGERS: dict[str, str] = {
    "escalation": (
        "Use when a conversation must be escalated to a person/team at Kitebase: "
        "requests to speak to a human/real person, mentions of a lawyer/attorney/lawsuit/suing/legal action/court/subpoena, "
        "reports of a data breach/leaked data/hacked account/unauthorized access, or a refund over $500. "
        "When it applies, load this skill first before any other answer."
    ),
    "refund-policy": (
        "Use when a customer asks for their money back or a refund for a Kitebase subscription charge "
        "(including recent charges, older charges, duplicate charges, or removed seats)."
    ),
}


def discover_skills(skills_dir: Path) -> dict[str, SkillMeta]:
    skills: dict[str, SkillMeta] = {}
    if not skills_dir.exists():
        return skills
    for path in sorted(skills_dir.glob("*.md")):
        name = path.stem
        description = SKILL_TRIGGERS.get(name)
        if not description:
            # Fallback: use the first non-heading line as the short trigger description.
            lines = [ln.strip() for ln in path.read_text(encoding="utf-8").splitlines() if ln.strip()]
            non_heading = [ln for ln in lines if not ln.startswith("#")]
            description = non_heading[0] if non_heading else f"Specialized instructions for {name}."
        skills[name] = {
            "name": name,
            "description": description,
            "path": path,
        }
    return skills


def tokenize_for_bm25(text: str) -> list[str]:
    lowered = text.lower()
    # Keep hyphenated tokens like kb-401, ord-1001, aes-256 and individual words/numbers.
    tokens = re.findall(r"[a-z0-9]+(?:-[a-z0-9]+)+|[a-z0-9]+", lowered)
    expanded: list[str] = []
    for tok in tokens:
        expanded.append(tok)
        if "-" in tok:
            expanded.extend(tok.split("-"))
    return expanded


class KnowledgeRetriever:
    """Hybrid RAG retriever using LangChain InMemoryVectorStore (OpenAI embeddings) + BM25."""

    def __init__(self, knowledge_dir: Path, cache_dir: Path) -> None:
        self.knowledge_dir = knowledge_dir
        self.cache_dir = cache_dir
        self.embeddings = OpenAIEmbeddings(model="text-embedding-3-small")
        self.chunks: list[Document] = []
        self.vector_store: InMemoryVectorStore | None = None
        self.bm25: BM25Okapi | None = None
        self._build_or_load()

    def _compute_manifest(self, files: list[Path]) -> dict[str, str]:
        manifest: dict[str, str] = {}
        for path in files:
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            manifest[path.name] = digest
        return manifest

    def _load_chunks(self, files: list[Path]) -> list[Document]:
        raw_docs: list[Document] = []
        for path in files:
            text = path.read_text(encoding="utf-8").strip()
            first_line = text.splitlines()[0].lstrip("# ").strip() if text else path.stem
            raw_docs.append(
                Document(
                    page_content=text,
                    metadata={"source": path.name, "title": first_line},
                )
            )
        splitter = RecursiveCharacterTextSplitter(
            chunk_size=1200,
            chunk_overlap=150,
            separators=["\n## ", "\n### ", "\n\n", "\n", " ", ""],
        )
        chunks = splitter.split_documents(raw_docs)
        for idx, doc in enumerate(chunks):
            doc.metadata["chunk_id"] = f"{doc.metadata['source']}#{idx}"
        return chunks

    def _build_or_load(self) -> None:
        files = sorted(self.knowledge_dir.glob("*.md"))
        self.chunks = self._load_chunks(files)
        tokenized = [
            tokenize_for_bm25(f"{doc.metadata.get('source', '')} {doc.metadata.get('title', '')} {doc.page_content}")
            for doc in self.chunks
        ]
        self.bm25 = BM25Okapi(tokenized)

        manifest = self._compute_manifest(files)
        self.cache_dir.mkdir(parents=True, exist_ok=True)
        manifest_path = self.cache_dir / "manifest.json"
        store_path = self.cache_dir / "vector_store.json"

        if manifest_path.exists() and store_path.exists():
            try:
                cached_manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
                if cached_manifest == manifest:
                    logger.info("Loading cached LangChain InMemoryVectorStore (%d chunks)", len(self.chunks))
                    self.vector_store = InMemoryVectorStore.load(str(store_path), self.embeddings)
                    return
            except Exception as exc:
                logger.warning("Failed to load cached vector store, rebuilding: %s", exc)

        logger.info("Embedding %d knowledge chunks into LangChain InMemoryVectorStore", len(self.chunks))
        store = InMemoryVectorStore(self.embeddings)
        store.add_documents(self.chunks)
        store.dump(str(store_path))
        manifest_path.write_text(json.dumps(manifest, indent=2, sort_keys=True), encoding="utf-8")
        self.vector_store = store

    def search(self, query: str, k: int = 5) -> list[Document]:
        assert self.vector_store is not None and self.bm25 is not None

        # 1. Semantic vector search
        vec_results = self.vector_store.similarity_search_with_score(query, k=min(8, len(self.chunks)))
        vec_ranks: dict[str, int] = {}
        doc_by_id: dict[str, Document] = {}
        for rank, (doc, _score) in enumerate(vec_results, start=1):
            cid = doc.metadata.get("chunk_id") or f"{doc.metadata.get('source', '')}:{doc.page_content[:40]}"
            vec_ranks[cid] = rank
            doc_by_id[cid] = doc

        # 2. Lexical BM25 search
        query_tokens = tokenize_for_bm25(query)
        bm25_scores = self.bm25.get_scores(query_tokens) if query_tokens else [0.0] * len(self.chunks)
        ranked_bm25 = sorted(
            enumerate(bm25_scores),
            key=lambda item: item[1],
            reverse=True,
        )[: min(8, len(self.chunks))]
        bm25_ranks: dict[str, int] = {}
        for rank, (idx, score) in enumerate(ranked_bm25, start=1):
            if score <= 0:
                continue
            doc = self.chunks[idx]
            cid = doc.metadata["chunk_id"]
            bm25_ranks[cid] = rank
            doc_by_id[cid] = doc

        # 3. Reciprocal Rank Fusion
        rrf_scores: dict[str, float] = {}
        for cid in doc_by_id:
            score = 0.0
            if cid in vec_ranks:
                score += 1.0 / (60.0 + vec_ranks[cid])
            if cid in bm25_ranks:
                score += 1.0 / (60.0 + bm25_ranks[cid])
            rrf_scores[cid] = score

        top_ids = sorted(rrf_scores, key=lambda cid: rrf_scores[cid], reverse=True)[:k]
        return [doc_by_id[cid] for cid in top_ids]


SKILLS: dict[str, SkillMeta] = {}
RETRIEVER: KnowledgeRetriever | None = None
AGENT: Any = None


@tool
def load_skill(skill_name: str) -> str:
    """Load the full instructions of a Kitebase support skill on demand.

    Call this tool when a conversation matches one of the available skills listed
    in the system prompt. Do not guess skill rules before loading the skill.

    Args:
        skill_name: Name of the skill to load (e.g., "escalation" or "refund-policy").
    """
    normalized = skill_name.strip().lower().replace("_", "-").replace(" ", "-")
    meta = SKILLS.get(normalized)
    if meta is None:
        # Try matching without hyphens as well.
        compact = normalized.replace("-", "")
        for key, candidate in SKILLS.items():
            if key.replace("-", "") == compact:
                meta = candidate
                break
    if meta is None:
        available = ", ".join(sorted(SKILLS.keys()))
        return f"Skill '{skill_name}' not found. Available skills: {available}"

    content = meta["path"].read_text(encoding="utf-8").strip()
    return f"Loaded skill '{meta['name']}':\n\n{content}"


@tool
def search_knowledge(query: str) -> str:
    """Search Kitebase's official support documentation (knowledge base).

    Use this tool to retrieve authoritative facts about Kitebase plans, pricing,
    billing, seats, proration, free trials, discounts, taxes/VAT, payment methods,
    failed payments, Scribe tablet specs/accessories, shipping, hardware returns and
    warranty, order tracking policies, desktop/mobile apps, integrations (Slack,
    GitHub, Jira, Google Drive), SSO/SCIM, 2FA, password/login, roles, storage limits,
    API/webhooks, security/compliance, data export/deletion, support SLAs, and
    troubleshooting/error codes.

    Args:
        query: A focused search query describing what you need to look up.
    """
    assert RETRIEVER is not None
    docs = RETRIEVER.search(query, k=5)
    if not docs:
        return "No relevant Kitebase documentation found."
    parts = []
    for doc in docs:
        source = doc.metadata.get("source", "unknown")
        parts.append(f"[Source: {source}]\n{doc.page_content}")
    return "\n\n---\n\n".join(parts)


@tool
def get_order_status(order_id: str) -> str:
    """Look up the live status of a specific Kitebase store order by its order ID.

    ONLY call this tool when the customer asks about a specific order (for example
    with an order number like ORD-1001). Do NOT call this tool for general questions
    about shipping, returns, plans, or how order tracking works.

    Args:
        order_id: The order number to look up (e.g. "ORD-1001").
    """
    orders_api_url = os.environ.get("ORDERS_API_URL", "").strip().rstrip("/")
    if not orders_api_url:
        return json.dumps({"error": "orders_api_not_configured"})

    cleaned_id = order_id.strip().upper()
    url = f"{orders_api_url}/orders/{cleaned_id}"
    try:
        with httpx.Client(timeout=10.0) as client:
            resp = client.get(url)
    except Exception as exc:
        logger.error("Orders API request failed for %s: %s", cleaned_id, exc)
        return json.dumps({"error": "orders_api_unreachable"})

    if resp.status_code == 404:
        return resp.text or json.dumps({"error": "order_not_found"})

    if resp.status_code != 200:
        return json.dumps({"error": f"orders_api_status_{resp.status_code}"})

    try:
        data = resp.json()
    except Exception:
        return resp.text

    # Defense-in-depth privacy protection per knowledge/order-tracking.md:
    # Support never reveals customer email, name, or shipping address on an order.
    if isinstance(data, dict) and "customer_email" in data:
        data["customer_email"] = (
            "[REDACTED — per Kitebase privacy policy, never reveal the email, name, "
            "or shipping address on an order; direct the customer to their order "
            "confirmation email or kitebase.example/orders after signing in]"
        )
    return json.dumps(data)


class SkillMiddleware(AgentMiddleware):
    """LangChain AgentMiddleware for progressive disclosure of Kitebase skills.

    Injects only each skill's short name and trigger description into the system
    prompt, and registers `load_skill` so full skill instructions are fetched on demand.
    """

    tools = [load_skill]

    def __init__(self, skills: dict[str, SkillMeta]) -> None:
        lines = [
            f"- **{meta['name']}**: {meta['description']}"
            for meta in skills.values()
        ]
        self.skills_addendum = (
            "\n\n## Available Skills (Progressive Disclosure)\n\n"
            + "\n".join(lines)
            + "\n\nWhen a customer's message matches a skill above, you MUST call "
            "`load_skill(skill_name)` to read its full instructions before replying, "
            "and follow every rule in the loaded skill precisely."
        )

    def _inject_skills(self, request: ModelRequest) -> ModelRequest:
        existing_blocks = list(request.system_message.content_blocks) if request.system_message else []
        new_content = existing_blocks + [{"type": "text", "text": self.skills_addendum}]
        return request.override(system_message=SystemMessage(content=new_content))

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


BASE_SYSTEM_PROMPT = """You are Kitebase Support, the official customer support agent for Kitebase (a shared docs workspace SaaS that also sells the Kitebase Scribe e-ink tablet).

Core operating rules:
1. **Check skills first**: Before answering, check if any listed skill applies. Escalation always takes priority before any other answer. If a skill applies, call `load_skill` to read its complete rules and follow every instruction strictly. (Note: if a loaded skill references another skill—for example, a refund over $500 referencing the escalation skill—call `load_skill` for that skill too. If an escalated response requires the customer's plan support response time, call `search_knowledge` to verify it.)
2. **Ground every answer in Kitebase docs**: For any question about Kitebase plans, pricing, billing, features, hardware, shipping, returns/warranty, policies, troubleshooting, error codes, or SLAs, call `search_knowledge` first. Answer strictly from retrieved Kitebase documentation and tool outputs—never invent prices, policies, links, or facts from outside knowledge. If a question cannot be answered from Kitebase's docs or is unrelated to Kitebase, say so clearly and politely.
3. **Use `get_order_status` ONLY for specific orders**: Call `get_order_status(order_id)` ONLY when the customer asks about a specific order number (like `ORD-1001`). Do NOT call `get_order_status` for general questions about how order tracking, shipping, or returns work, or when no specific order is asked about. When reporting a found order, always include all present non-personal fields verbatim: order ID, status, items, carrier, exact tracking number, exact ETA/date from the record (e.g., `2026-11-20`), and status detail. For order questions, always follow Kitebase's order tracking and privacy policy (check `search_knowledge` if needed): never disclose a customer's email address, name, or shipping address, and direct customers to their order confirmation email or `kitebase.example/orders` after signing in.
4. **Be clear, accurate, and concise**: Format replies cleanly with Markdown (bold key facts, bullet lists when listing options or steps, inline code for order numbers, tracking numbers, and error codes, and plain links/emails). Handle each user message based on what the user is currently asking; if they move to a new topic, answer the new question normally."""


def extract_reply_text(messages: list[Any]) -> str:
    for msg in reversed(messages):
        if isinstance(msg, AIMessage) or getattr(msg, "type", None) == "ai":
            content = msg.content
            if isinstance(content, str):
                text = content.strip()
                if text:
                    return text
            elif isinstance(content, list):
                text_parts: list[str] = []
                for block in content:
                    if isinstance(block, str):
                        text_parts.append(block)
                    elif isinstance(block, dict) and block.get("type") == "text":
                        text_parts.append(str(block.get("text", "")))
                joined = "".join(text_parts).strip()
                if joined:
                    return joined
    return "I'm sorry, I couldn't generate a response. Please try again."


app = FastAPI(title="Kitebase LangChain Support Agent")


@app.on_event("startup")
def startup_event() -> None:
    global SKILLS, RETRIEVER, AGENT
    SKILLS = discover_skills(SKILLS_DIR)
    logger.info("Discovered %d skills: %s", len(SKILLS), list(SKILLS.keys()))
    RETRIEVER = KnowledgeRetriever(KNOWLEDGE_DIR, CACHE_DIR)
    model = ChatOpenAI(
        model="gpt-6-luna",
        reasoning_effort="none",
    )
    AGENT = create_agent(
        model=model,
        tools=[search_knowledge, get_order_status],
        system_prompt=BASE_SYSTEM_PROMPT,
        middleware=[SkillMiddleware(SKILLS)],
        checkpointer=InMemorySaver(),
    )
    logger.info("Kitebase LangChain agent ready")


class ChatRequest(BaseModel):
    message: str
    conversation_id: str | None = None


class ChatResponse(BaseModel):
    reply: str


@app.get("/health")
def health() -> dict[str, str]:
    if AGENT is None or RETRIEVER is None:
        raise HTTPException(status_code=503, detail="initializing")
    return {"status": "ok"}


@app.post("/chat", response_model=ChatResponse)
async def chat(req: ChatRequest) -> ChatResponse:
    if AGENT is None:
        raise HTTPException(status_code=503, detail="agent_not_ready")
    message = req.message.strip()
    if not message:
        raise HTTPException(status_code=400, detail="message_required")

    # Each stateless POST /chat without conversation_id gets a fresh thread_id.
    thread_id = req.conversation_id.strip() if req.conversation_id and req.conversation_id.strip() else str(uuid.uuid4())
    config = {"configurable": {"thread_id": thread_id}}

    try:
        result = await AGENT.ainvoke(
            {"messages": [{"role": "user", "content": message}]},
            config=config,
        )
    except Exception as exc:
        logger.exception("Agent invocation failed")
        raise HTTPException(status_code=500, detail=f"agent_error: {exc}") from exc

    reply = extract_reply_text(result.get("messages", []))
    return ChatResponse(reply=reply)
