"""Progressive skill loading middleware and tool for LangChain agents."""

from __future__ import annotations

import re
from pathlib import Path
from typing import Awaitable, Callable, TypedDict

from langchain.agents.middleware import AgentMiddleware, ModelRequest, ModelResponse
from langchain.messages import SystemMessage
from langchain.tools import tool


class SkillMeta(TypedDict):
    name: str
    description: str
    path: Path


# Concise trigger descriptions exposed up front (progressive disclosure).
# Full rules, contact addresses, SLAs, and policies live only in skills/*.md
# and are loaded on demand via the load_skill tool.
TRIGGER_DESCRIPTIONS: dict[str, str] = {
    "escalation": (
        "Load whenever a conversation must be escalated to a person at Kitebase — "
        "including legal threats/lawyers/lawsuits/subpoenas, security incidents/data breaches/"
        "leaked data/hacked or unauthorized account access, refunds over $500, or requests "
        "to speak with a human. Takes precedence before any other answer."
    ),
    "refund-policy": (
        "Load whenever a customer asks for a refund or their money back for a Kitebase "
        "subscription charge (including duplicate charges, recent or older charges, or "
        "mid-cycle seat changes)."
    ),
}


def _normalize_skill_name(name: str) -> str:
    cleaned = name.strip().lower()
    if cleaned.endswith(".md"):
        cleaned = cleaned[:-3]
    cleaned = re.sub(r"[\s_]+", "-", cleaned)
    return cleaned


def _extract_fallback_description(path: Path) -> str:
    """Extract only the first non-heading summary sentence if no trigger map entry exists."""
    for line in path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if stripped and not stripped.startswith("#"):
            return stripped
    return f"Instructions for {path.stem}."


def discover_skills(skills_dir: Path) -> list[SkillMeta]:
    skills: list[SkillMeta] = []
    for path in sorted(skills_dir.glob("*.md")):
        name = _normalize_skill_name(path.stem)
        description = TRIGGER_DESCRIPTIONS.get(name) or _extract_fallback_description(path)
        skills.append({"name": name, "description": description, "path": path})
    return skills


def create_skill_middleware(skills_dir: Path) -> AgentMiddleware:
    """Create a LangChain AgentMiddleware that exposes skill metadata up front
    and provides the load_skill tool to load full skill instructions on demand.
    """
    skills = discover_skills(skills_dir)
    skill_map: dict[str, SkillMeta] = {s["name"]: s for s in skills}

    @tool
    def load_skill(skill_name: str) -> str:
        """Load the full instructions for a Kitebase support skill on demand.

        Call this tool before answering whenever a customer's message matches
        one of the available skills listed in your system instructions.

        Args:
            skill_name: Short name of the skill to load (e.g. "escalation" or "refund-policy").
        """
        normalized = _normalize_skill_name(skill_name)
        meta = skill_map.get(normalized)
        if meta is None:
            available = ", ".join(skill_map.keys())
            return f"Skill '{skill_name}' not found. Available skills: {available}"

        content = meta["path"].read_text(encoding="utf-8").strip()
        return f"Loaded skill '{meta['name']}':\n\n{content}"

    skills_lines = [f"- `{s['name']}`: {s['description']}" for s in skills]
    skills_addendum = (
        "\n\n## Available Skills (Load On Demand)\n\n"
        + "\n".join(skills_lines)
        + "\n\nWhen a conversation matches a skill trigger, call `load_skill` to read the "
        "full instructions before responding, and follow every rule in the loaded skill."
    )

    class KitebaseSkillMiddleware(AgentMiddleware):
        tools = [load_skill]

        def _inject_skills(self, request: ModelRequest) -> ModelRequest:
            if request.system_message is not None:
                existing_blocks = list(request.system_message.content_blocks)
            else:
                existing_blocks = []
            new_content = existing_blocks + [{"type": "text", "text": skills_addendum}]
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
            handler: Callable[[ModelRequest], Awaitable[ModelResponse]],
        ) -> ModelResponse:
            return await handler(self._inject_skills(request))

    return KitebaseSkillMiddleware()
