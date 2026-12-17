"""Hybrid RAG knowledge store built with LangChain embeddings + InMemoryVectorStore + BM25."""

from __future__ import annotations

import hashlib
import json
import os
import re
from pathlib import Path
from typing import List

from langchain_core.documents import Document
from langchain_core.vectorstores import InMemoryVectorStore
from langchain_openai import OpenAIEmbeddings
from rank_bm25 import BM25Okapi


def _tokenize(text: str) -> List[str]:
    """Tokenize text while preserving codes like KB-401, ORD-1001, 2FA, SOC 2."""
    return re.findall(r"[a-z0-9]+(?:[-_.][a-z0-9]+)*", text.lower())


class KnowledgeStore:
    """Hybrid semantic (LangChain InMemoryVectorStore) + lexical (BM25) retriever over knowledge/*.md."""

    def __init__(self, knowledge_dir: Path, cache_path: Path) -> None:
        self.knowledge_dir = knowledge_dir
        self.cache_path = cache_path
        self.embeddings = OpenAIEmbeddings(model="text-embedding-3-small")
        self.documents: List[Document] = []
        self.vector_store: InMemoryVectorStore | None = None
        self.bm25: BM25Okapi | None = None
        self._load_and_index()

    def _read_documents(self) -> tuple[List[Document], str]:
        files = sorted(self.knowledge_dir.glob("*.md"))
        docs: List[Document] = []
        hasher = hashlib.sha256()

        for path in files:
            raw = path.read_text(encoding="utf-8").strip()
            hasher.update(path.name.encode("utf-8"))
            hasher.update(b"\0")
            hasher.update(raw.encode("utf-8"))
            hasher.update(b"\0")

            title = path.stem.replace("-", " ").title()
            for line in raw.splitlines():
                stripped = line.strip()
                if stripped.startswith("# "):
                    title = stripped[2:].strip()
                    break

            docs.append(
                Document(
                    id=path.name,
                    page_content=f"Source: {path.name}\n{raw}",
                    metadata={"source": path.name, "title": title},
                )
            )

        return docs, hasher.hexdigest()

    def _load_and_index(self) -> None:
        self.documents, digest = self._read_documents()

        # Build lexical BM25 index over documents
        corpus_tokens = [_tokenize(doc.page_content) for doc in self.documents]
        self.bm25 = BM25Okapi(corpus_tokens)

        # Build or load cached LangChain InMemoryVectorStore
        meta_path = self.cache_path.with_suffix(".meta.json")
        if self.cache_path.exists() and meta_path.exists():
            try:
                meta = json.loads(meta_path.read_text(encoding="utf-8"))
                if meta.get("digest") == digest and meta.get("model") == "text-embedding-3-small":
                    self.vector_store = InMemoryVectorStore.load(
                        str(self.cache_path), embedding=self.embeddings
                    )
                    return
            except Exception:
                pass

        store = InMemoryVectorStore(embedding=self.embeddings)
        store.add_documents(self.documents)
        self.cache_path.parent.mkdir(parents=True, exist_ok=True)
        store.dump(str(self.cache_path))
        meta_path.write_text(
            json.dumps({"digest": digest, "model": "text-embedding-3-small"}),
            encoding="utf-8",
        )
        self.vector_store = store

    def search(self, query: str, k: int = 5) -> List[Document]:
        """Hybrid search using Reciprocal Rank Fusion over vector similarity and BM25."""
        if not self.documents or self.vector_store is None or self.bm25 is None:
            return []

        rrf_k = 60.0
        scores: dict[str, float] = {}
        doc_by_source: dict[str, Document] = {
            doc.metadata["source"]: doc for doc in self.documents
        }

        # 1. Semantic vector search via LangChain InMemoryVectorStore
        vec_k = min(len(self.documents), max(k * 2, 10))
        vec_results = self.vector_store.similarity_search_with_score(query, k=vec_k)
        for rank, (doc, _sim) in enumerate(vec_results, start=1):
            src = doc.metadata.get("source", "")
            if src:
                scores[src] = scores.get(src, 0.0) + 1.2 / (rrf_k + rank)

        # 2. Lexical BM25 search (boosts exact codes like KB-409, SCIM, VAT, 2FA, etc.)
        q_tokens = _tokenize(query)
        if q_tokens:
            bm25_scores = self.bm25.get_scores(q_tokens)
            ranked_indices = sorted(
                range(len(self.documents)),
                key=lambda i: bm25_scores[i],
                reverse=True,
            )
            for rank, idx in enumerate(ranked_indices[:vec_k], start=1):
                if bm25_scores[idx] > 0:
                    src = self.documents[idx].metadata["source"]
                    scores[src] = scores.get(src, 0.0) + 1.0 / (rrf_k + rank)

        top_sources = sorted(scores.keys(), key=lambda s: scores[s], reverse=True)[:k]
        return [doc_by_source[s] for s in top_sources if s in doc_by_source]
