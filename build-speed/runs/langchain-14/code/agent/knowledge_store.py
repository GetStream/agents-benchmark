"""Hybrid RAG knowledge store for Kitebase documentation (knowledge/*.md)."""

from __future__ import annotations

import hashlib
import json
import re
from pathlib import Path
from typing import Any

from langchain_core.documents import Document
from langchain_core.vectorstores import InMemoryVectorStore
from langchain_openai import OpenAIEmbeddings
from langchain_text_splitters import MarkdownHeaderTextSplitter, RecursiveCharacterTextSplitter
from rank_bm25 import BM25Okapi

TOKEN_RE = re.compile(r"[a-z0-9]+(?:-[a-z0-9]+)*")


def _tokenize(text: str) -> list[str]:
    lowered = text.lower()
    tokens = TOKEN_RE.findall(lowered)
    # Also add split parts of hyphenated tokens (e.g. "kb-401" -> "kb-401", "kb", "401")
    expanded: list[str] = []
    for tok in tokens:
        expanded.append(tok)
        if "-" in tok:
            expanded.extend(part for part in tok.split("-") if part)
    return expanded


def _compute_corpus_hash(knowledge_dir: Path) -> str:
    hasher = hashlib.sha256()
    for path in sorted(knowledge_dir.glob("*.md")):
        hasher.update(path.name.encode("utf-8"))
        hasher.update(b"\0")
        hasher.update(path.read_bytes())
        hasher.update(b"\0")
    return hasher.hexdigest()


def _load_documents(knowledge_dir: Path) -> list[Document]:
    header_splitter = MarkdownHeaderTextSplitter(
        headers_to_split_on=[("#", "title"), ("##", "section")],
        strip_headers=False,
    )
    text_splitter = RecursiveCharacterTextSplitter(
        chunk_size=1400,
        chunk_overlap=150,
    )

    docs: list[Document] = []
    for path in sorted(knowledge_dir.glob("*.md")):
        raw = path.read_text(encoding="utf-8").strip()
        if not raw:
            continue

        # Extract the document's top-level H1 title
        first_line = raw.splitlines()[0].strip()
        doc_title = first_line.lstrip("# ").strip() if first_line.startswith("#") else path.stem

        # Keep concise files intact as a single coherent chunk; split longer ones by header/size
        if len(raw) <= 1400:
            content = f"Source: {path.name}\n\n{raw}"
            docs.append(
                Document(
                    id=f"{path.stem}::0",
                    page_content=content,
                    metadata={"source": path.name, "title": doc_title},
                )
            )
        else:
            header_chunks = header_splitter.split_text(raw)
            sub_chunks = text_splitter.split_documents(header_chunks)
            for idx, chunk in enumerate(sub_chunks):
                prefix = f"Source: {path.name} ({doc_title})\n\n"
                docs.append(
                    Document(
                        id=f"{path.stem}::{idx}",
                        page_content=prefix + chunk.page_content,
                        metadata={
                            "source": path.name,
                            "title": doc_title,
                            **chunk.metadata,
                        },
                    )
                )
    return docs


class KnowledgeStore:
    """Hybrid dense (OpenAI embeddings + InMemoryVectorStore) + lexical (BM25) store."""

    def __init__(self, knowledge_dir: Path, cache_dir: Path) -> None:
        self.knowledge_dir = knowledge_dir
        self.cache_dir = cache_dir
        self.index_path = cache_dir / "knowledge_index.json"
        self.meta_path = cache_dir / "knowledge_index.meta.json"
        self.embeddings = OpenAIEmbeddings(model="text-embedding-3-small")

        self.documents: list[Document] = _load_documents(knowledge_dir)
        self.doc_by_id: dict[str, Document] = {
            doc.id: doc for doc in self.documents if doc.id is not None
        }

        self.vector_store = self._load_or_build_vector_store()
        self.bm25 = BM25Okapi([_tokenize(doc.page_content) for doc in self.documents])

    def _load_or_build_vector_store(self) -> InMemoryVectorStore:
        corpus_hash = _compute_corpus_hash(self.knowledge_dir)
        if self.index_path.exists() and self.meta_path.exists():
            try:
                meta: dict[str, Any] = json.loads(self.meta_path.read_text(encoding="utf-8"))
                if meta.get("corpus_hash") == corpus_hash and meta.get("embedding_model") == "text-embedding-3-small":
                    return InMemoryVectorStore.load(str(self.index_path), self.embeddings)
            except Exception:
                pass

        store = InMemoryVectorStore(self.embeddings)
        store.add_documents(self.documents)
        self.cache_dir.mkdir(parents=True, exist_ok=True)
        store.dump(str(self.index_path))
        self.meta_path.write_text(
            json.dumps(
                {
                    "corpus_hash": corpus_hash,
                    "embedding_model": "text-embedding-3-small",
                    "doc_count": len(self.documents),
                },
                indent=2,
            ),
            encoding="utf-8",
        )
        return store

    def search(self, query: str, k: int = 5) -> list[Document]:
        """Hybrid vector + BM25 retrieval combined with Reciprocal Rank Fusion."""
        rrf_k = 60
        scores: dict[str, float] = {}

        # 1. Dense semantic search via LangChain InMemoryVectorStore
        dense_results = self.vector_store.similarity_search_with_score(query, k=min(10, len(self.documents)))
        for rank, (doc, _sim) in enumerate(dense_results, start=1):
            doc_id = doc.id or doc.metadata.get("source", str(rank))
            scores[doc_id] = scores.get(doc_id, 0.0) + 1.0 / (rrf_k + rank)

        # 2. Lexical BM25 search for exact codes, numbers, and product terms
        query_tokens = _tokenize(query)
        if query_tokens:
            bm25_scores = self.bm25.get_scores(query_tokens)
            ranked_indices = sorted(
                range(len(self.documents)),
                key=lambda i: bm25_scores[i],
                reverse=True,
            )[:10]
            for rank, idx in enumerate(ranked_indices, start=1):
                if bm25_scores[idx] <= 0:
                    break
                doc = self.documents[idx]
                doc_id = doc.id or doc.metadata.get("source", str(idx))
                scores[doc_id] = scores.get(doc_id, 0.0) + 1.0 / (rrf_k + rank)

        top_ids = sorted(scores, key=lambda doc_id: scores[doc_id], reverse=True)[:k]
        results: list[Document] = []
        for doc_id in top_ids:
            if doc_id in self.doc_by_id:
                results.append(self.doc_by_id[doc_id])
        return results
