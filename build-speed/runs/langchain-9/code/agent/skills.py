"""Progressive skill loading using LangChain AgentMiddleware + on-demand load_skill tool."""

from __future__ import annotations

from pathlib import Path
from typing import Awaitable, Callable, TypedDict

from langchain.agents.middleware import AgentMiddleware, ModelRequest, ModelResponse
from langchain.messages import SystemMessage
from langchain.tools import tool


class SkillMeta(TypedDict):
    """Lightweight metadata exposed upfront; full content stays on disk until loaded."""

    name: str
    description: str
    path: Path


# Trigger descriptions summarize only *when* to invoke each skill — never the rules/contents.
_TRIGGER_HINTS: dict[str, str] = {
    "escalation": (
        "Use when a conversation must be handed off to a person at Kitebase — including "
        "requests to talk to a human, mentions of a lawyer/attorney/lawsuit/suing/legal action/court/subpoena, "
        "reports of a data breach/leaked data/hacked or compromised account/unauthorized access, "
        "or any refund or money-back request over $500. "
        "When it applies, it takes priority over any other answer."
    ),
    "refund-policy": (
        "Use when a customer asks for a refund, reimbursement, or their money back for a Kitebase "
        "subscription charge (including recent charges, older charges, duplicate or double charges, "
        "removed seats, partial refunds, or refund method / credit / gift card requests)."
    ),
}


def discover_skills(skills_dir: Path) -> list[SkillMeta]:
    """Scan skills/*.md and collect only each skill's short name and trigger description."""
    skills: list[SkillMeta] = []
    for path in sorted(skills_dir.glob("*.md")):
        name = path.stem
        description = _TRIGGER_HINTS.get(name)
        if not description:
            # Fallback: extract first non-heading sentence from the skill file.
            for line in path.read_text(encoding="utf-8").splitlines():
                stripped = line.strip()
                if stripped and not stripped.startswith("#"):
                    description = stripped
                    break
            description = description or f"Specialized instructions for {name}."
        skills.append({"name": name, "description": description, "path": path})
    return skills


def _normalize_skill_name(name: str) -> str:
    return name.strip().lower().replace("_", "-").replace(" ", "-")


def build_skill_middleware(skills_dir: Path) -> AgentMiddleware:
    """Create a LangChain SkillMiddleware that exposes metadata upfront and loads full skills on demand."""
    skill_metas = discover_skills(skills_dir)
    skill_by_key: dict[str, SkillMeta] = {
        _normalize_skill_name(meta["name"]): meta for meta in skill_metas
    }
    available_names = ", ".join(meta["name"] for meta in skill_metas)

    @tool
    def load_skill(skill_name: str) -> str:
        """Load the full instructions for a Kitebase support skill on demand.

        Call this tool whenever a customer's message matches one of the available
        skills listed in your instructions before replying.

        Args:
            skill_name: The skill name to load (e.g., "escalation" or "refund-policy").
        """
        key = _normalize_skill_name(skill_name)
        meta = skill_by_key.get(key)
        if meta is None:
            return f"Skill '{skill_name}' not found. Available skills: {available_names}"
        content = meta["path"].read_text(encoding="utf-8").strip()
        return (
            f"Loaded skill '{meta['name']}':\n\n{content}\n\n"
            "IMPORTANT: Follow EVERY applicable rule, table entry, exact phrase, timeframe, "
            "and required action/offer from this skill carefully. Do not omit any required detail "
            "and do not split key phrases or negations with markdown bold."
        )

    skills_lines = [
        f"- `{meta['name']}`: {meta['description']}" for meta in skill_metas
    ]
    skills_addendum = (
        "\n\n## Available Skills (Progressive Disclosure)\n\n"
        "You have access to specialized support skills whose full rules are loaded on demand "
        "via the `load_skill` tool. Do NOT guess skill rules from memory—whenever a user "
        "message matches any trigger below, call `load_skill` first and follow every rule in it:\n\n"
        + "\n".join(skills_lines)
    )

    class SkillMiddleware(AgentMiddleware):
        """Injects lightweight skill metadata into the system prompt and registers load_skill."""

        tools = [load_skill]

        def _augment_request(self, request: ModelRequest) -> ModelRequest:
            existing_blocks = list(request.system_message.content_blocks)
            new_content = existing_blocks + [{"type": "text", "text": skills_addendum}]
            return request.override(system_message=SystemMessage(content=new_content))

        def wrap_model_call(
            self,
            request: ModelRequest,
            handler: Callable[[ModelRequest], ModelResponse],
        ) -> ModelResponse:
            return handler(self._augment_request(request))

        async def awrap_model_call(
            self,
            request: ModelRequest,
            handler: Callable[[ModelRequest], Awaitable[ModelResponse]],
        ) -> ModelResponse:
            return await handler(self._augment_request(request))

    return SkillMiddleware()
