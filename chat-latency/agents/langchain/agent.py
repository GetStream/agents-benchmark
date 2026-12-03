"""Kitebase support agent: LangChain's create_agent on a LangGraph server.

Knowledge is an in-process vector store, filled at import from knowledge/. Skills follow
LangChain's skills pattern: the prompt lists each skill's description, and the model loads
one with the load_skill tool.
"""

import os
from pathlib import Path

from langchain.agents import create_agent
from langchain.tools import tool
from langchain_core.documents import Document
from langchain_core.vectorstores import InMemoryVectorStore
from langchain_openai import ChatOpenAI, OpenAIEmbeddings
from langchain_text_splitters import RecursiveCharacterTextSplitter

HERE = Path(__file__).parent
BASE_URL = os.environ["CHATBENCH_MODEL_BASE_URL"]
API_KEY = os.environ["CHATBENCH_MODEL_API_KEY"]
TOP_K = int(os.environ.get("CHATBENCH_TOP_K", "4"))


def _skills() -> dict[str, tuple[str, str]]:
    """Reads skills/*.md as {name: (description, body)}."""
    skills = {}
    for path in sorted((HERE / "skills").glob("*.md")):
        _, frontmatter, body = path.read_text().split("---\n", 2)
        description = frontmatter.removeprefix("description: ").strip()
        skills[path.stem] = (description, body)
    return skills


def _knowledge() -> InMemoryVectorStore:
    embeddings = OpenAIEmbeddings(
        model=os.environ["CHATBENCH_EMBEDDING_MODEL"],
        base_url=BASE_URL,
        api_key=API_KEY,
        check_embedding_ctx_length=False,
    )
    documents = [
        Document(page_content=path.read_text(), metadata={"source": path.name})
        for path in sorted((HERE / "knowledge").glob("*.md"))
    ]
    splitter = RecursiveCharacterTextSplitter(chunk_size=1000, chunk_overlap=100)
    store = InMemoryVectorStore(embeddings)
    store.add_documents(splitter.split_documents(documents))
    return store


SKILLS = _skills()
STORE = _knowledge()


@tool
def search_knowledge(query: str) -> str:
    """Search Kitebase's knowledge base and return the passages that answer the query."""
    found = STORE.similarity_search(query, k=TOP_K)
    return "\n\n".join(f"[{doc.metadata['source']}]\n{doc.page_content}" for doc in found)


@tool
def load_skill(name: str) -> str:
    """Load a skill's full instructions by its name."""
    if name not in SKILLS:
        return f"There is no skill named {name}. Skills: {', '.join(SKILLS)}."
    return SKILLS[name][1]


def _prompt() -> str:
    listed = "\n".join(f"- {name}: {description}" for name, (description, _) in SKILLS.items())
    instructions = (HERE / "instructions.md").read_text().strip()
    return f"{instructions}\n\nSkills you can load with load_skill:\n{listed}"


model = ChatOpenAI(
    model=os.environ["CHATBENCH_MODEL_NAME"],
    base_url=BASE_URL,
    api_key=API_KEY,
    temperature=float(os.environ["CHATBENCH_TEMPERATURE"]),
    max_tokens=int(os.environ["CHATBENCH_MAX_TOKENS"]) or None,
    reasoning_effort=os.environ["CHATBENCH_REASONING_EFFORT"],
    streaming=True,
)

graph = create_agent(model, tools=[search_knowledge, load_skill], system_prompt=_prompt())
