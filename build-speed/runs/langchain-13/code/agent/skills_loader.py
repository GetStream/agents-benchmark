"""Progressive skill loading using LangChain AgentMiddleware and load_skill tool."""

from __future__ import annotations

from pathlib import Path
from typing import Awaitable, Callable, Dict, List

from langchain.agents.middleware import AgentMiddleware, ModelRequest, ModelResponse
from langchain.messages import SystemMessage
from langchain.tools import tool

PROJECT_ROOT = Path(__file__).resolve().parent.parent
SKILLS_DIR = PROJECT_ROOT / "skills"

# Only short skill names and trigger descriptions are exposed up front.
# Full instructions in skills/*.md are loaded on demand by load_skill().
SKILLS_INDEX: List[Dict[str, str]] = [
    {
        "name": "escalation",
        "file": "escalation.md",
        "description": (
            "Use when a conversation must go to a person at Kitebase: mentions of a lawyer, "
            "attorney, lawsuit, suing, legal action, court, or subpoena; reports of a data breach, "
            "leaked data, hacked account, or unauthorized access; refund requests over $500; "
            "or when the customer asks to speak with a human. When it applies, load this first."
        ),
    },
    {
        "name": "refund-policy",
        "file": "refund-policy.md",
        "description": (
            "Use when a customer asks for a refund or their money back for a Kitebase "
            "subscription charge."
        ),
    },
]

_SKILL_BY_NORMALIZED_NAME: Dict[str, Dict[str, str]] = {}
for _entry in SKILLS_INDEX:
    _norm = _entry["name"].lower().replace("_", "-").strip()
    _SKILL_BY_NORMALIZED_NAME[_norm] = _entry
    _SKILL_BY_NORMALIZED_NAME[_norm.replace("-", "_")] = _entry
    _SKILL_BY_NORMALIZED_NAME[_norm.replace("-", " ")] = _entry


@tool
def load_skill(skill_name: str) -> str:
    """Load the full instructions for a specialized Kitebase support skill on demand.

    Call this tool ONLY when the customer's request matches one of the available skills'
    trigger descriptions listed in the system prompt.

    Args:
        skill_name: Short name of the skill to load ("escalation" or "refund-policy").
    """
    key = skill_name.lower().strip()
    entry = _SKILL_BY_NORMALIZED_NAME.get(key) or _SKILL_BY_NORMALIZED_NAME.get(key.replace("_", "-"))
    if not entry:
        available = ", ".join(s["name"] for s in SKILLS_INDEX)
        return f"Skill '{skill_name}' not found. Available skills: {available}"

    skill_path = SKILLS_DIR / entry["file"]
    if not skill_path.exists():
        return f"Skill file for '{entry['name']}' is missing."

    content = skill_path.read_text(encoding="utf-8").strip()
    return f"Loaded skill: {entry['name']}\n\n{content}"


class SkillMiddleware(AgentMiddleware):
    """LangChain middleware that exposes skill summaries up front for progressive disclosure."""

    tools = [load_skill]

    def __init__(self) -> None:
        lines = [
            f"- **{skill['name']}**: {skill['description']}"
            for skill in SKILLS_INDEX
        ]
        self._skills_addendum = (
            "\n\n## Available Skills (Progressive Loading)\n\n"
            + "\n".join(lines)
            + "\n\nWhen a customer's message matches any skill above, call `load_skill` with the "
            "skill name to load its full instructions before replying, and follow every rule in it. "
            "If one loaded skill references another skill, load that skill too."
        )

    def _inject_skills(self, request: ModelRequest) -> ModelRequest:
        if request.system_message is not None:
            new_content = list(request.system_message.content_blocks) + [
                {"type": "text", "text": self._skills_addendum}
            ]
        else:
            new_content = [{"type": "text", "text": self._skills_addendum}]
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
