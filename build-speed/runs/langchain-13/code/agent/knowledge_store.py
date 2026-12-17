"""Hybrid RAG knowledge store built on LangChain InMemoryVectorStore + OpenAIEmbeddings + BM25."""

from __future__ import annotations

import hashlib
import json
import re
from pathlib import Path
from typing import Dict, List, Tuple

from langchain_core.documents import Document
from langchain_core.vectorstores import InMemoryVectorStore
from langchain_openai import OpenAIEmbeddings
from rank_bm25 import BM25Okapi

EMBEDDING_MODEL = "text-embedding-3-large"


def _tokenize(text: str) -> List[str]:
    """Tokenize text into lowercase alphanumeric/code tokens for BM25."""
    return re.findall(r"[a-z0-9][a-z0-9._-]*", text.lower())


def _extract_title(content: str, fallback: str) -> str:
    for line in content.splitlines():
        stripped = line.strip()
        if stripped.startswith("# "):
            return stripped[2:].strip()
    return fallback


class KnowledgeStore:
    """Loads knowledge/*.md into a LangChain InMemoryVectorStore with BM25 hybrid retrieval."""

    def __init__(self, knowledge_dir: Path, cache_path: Path | None = None) -> None:
        self.knowledge_dir = knowledge_dir
        self.cache_path = cache_path
        self.embeddings = OpenAIEmbeddings(model=EMBEDDING_MODEL)
        self.vector_store = InMemoryVectorStore(embedding=self.embeddings)
        self.documents: List[Document] = []
        self._doc_by_id: Dict[str, Document] = {}
        self._bm25: BM25Okapi | None = None
        self._bm25_ids: List[str] = []
        self._load_and_index()

    def _load_cache(self) -> Dict[str, Dict[str, object]]:
        if not self.cache_path or not self.cache_path.exists():
            return {}
        try:
            data = json.loads(self.cache_path.read_text(encoding="utf-8"))
            if isinstance(data, dict) and data.get("model") == EMBEDDING_MODEL:
                entries = data.get("entries", {})
                if isinstance(entries, dict):
                    return entries
        except Exception:
            pass
        return {}

    def _save_cache(self, entries: Dict[str, Dict[str, object]]) -> None:
        if not self.cache_path:
            return
        try:
            self.cache_path.parent.mkdir(parents=True, exist_ok=True)
            payload = {"model": EMBEDDING_MODEL, "entries": entries}
            self.cache_path.write_text(json.dumps(payload), encoding="utf-8")
        except Exception:
            pass

    def _load_and_index(self) -> None:
        md_files = sorted(self.knowledge_dir.glob("*.md"))
        cached_entries = self._load_cache()
        new_cache: Dict[str, Dict[str, object]] = {}

        docs_to_embed: List[Tuple[str, Document, str]] = []
        corpus_tokens: List[List[str]] = []

        for path in md_files:
            content = path.read_text(encoding="utf-8").strip()
            if not content:
                continue
            doc_id = path.name
            title = _extract_title(content, path.stem)
            doc = Document(
                id=doc_id,
                page_content=content,
                metadata={"source": path.name, "title": title},
            )
            self.documents.append(doc)
            self._doc_by_id[doc_id] = doc
            self._bm25_ids.append(doc_id)
            corpus_tokens.append(_tokenize(f"{path.stem.replace('-', ' ')} {title}\n{content}"))

            content_hash = hashlib.sha256(content.encode("utf-8")).hexdigest()
            cached = cached_entries.get(doc_id)
            if (
                isinstance(cached, dict)
                and cached.get("sha256") == content_hash
                and isinstance(cached.get("vector"), list)
            ):
                vector = cached["vector"]
                self.vector_store.store[doc_id] = {
                    "id": doc_id,
                    "vector": vector,
                    "text": doc.page_content,
                    "metadata": doc.metadata,
                }
                new_cache[doc_id] = {"sha256": content_hash, "vector": vector}
            else:
                docs_to_embed.append((doc_id, doc, content_hash))

        if docs_to_embed:
            texts = [doc.page_content for _, doc, _ in docs_to_embed]
            vectors = self.embeddings.embed_documents(texts)
            for (doc_id, doc, content_hash), vector in zip(docs_to_embed, vectors):
                self.vector_store.store[doc_id] = {
                    "id": doc_id,
                    "vector": vector,
                    "text": doc.page_content,
                    "metadata": doc.metadata,
                }
                new_cache[doc_id] = {"sha256": content_hash, "vector": vector}
            self._save_cache(new_cache)

        if corpus_tokens:
            self._bm25 = BM25Okapi(corpus_tokens)

    def search(self, query: str, k: int = 5) -> List[Document]:
        """Hybrid vector + BM25 search combined via Reciprocal Rank Fusion (RRF)."""
        if not self.documents:
            return []

        rrf_scores: Dict[str, float] = {}
        rrf_k = 60.0

        # 1. Semantic vector similarity via LangChain InMemoryVectorStore
        vec_results = self.vector_store.similarity_search_with_score(query, k=min(10, len(self.documents)))
        for rank, (doc, _score) in enumerate(vec_results, start=1):
            doc_id = doc.metadata.get("source") or doc.id
            if doc_id:
                rrf_scores[doc_id] = rrf_scores.get(doc_id, 0.0) + (1.0 / (rrf_k + rank))

        # 2. Lexical BM25 search for exact codes, prices, terms, and product names
        if self._bm25 is not None:
            q_tokens = _tokenize(query)
            if q_tokens:
                bm25_scores = self._bm25.get_scores(q_tokens)
                ranked_bm25 = sorted(
                    zip(self._bm25_ids, bm25_scores),
                    key=lambda item: item[1],
                    reverse=True,
                )
                for rank, (doc_id, score) in enumerate(ranked_bm25[:10], start=1):
                    if score > 0:
                        rrf_scores[doc_id] = rrf_scores.get(doc_id, 0.0) + (1.0 / (rrf_k + rank))

        top_ids = sorted(rrf_scores.keys(), key=lambda d: rrf_scores[d], reverse=True)[:k]
        return [self._doc_by_id[doc_id] for doc_id in top_ids if doc_id in self._doc_by_id]
