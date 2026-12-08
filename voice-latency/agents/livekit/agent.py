"""LiveKit voice agent worker for voice-latency benchmark.

Uses direct provider keys (DEEPGRAM_API_KEY, OPENAI_API_KEY, INWORLD_API_KEY) and the exact
same STT, LLM, TTS, voice and instructions as the Stream Agents router on the same host.
"""
import logging
import os
from pathlib import Path

from dotenv import load_dotenv
from livekit.agents import Agent, AgentSession, JobContext, WorkerOptions, cli
from livekit.plugins import deepgram, inworld, openai

load_dotenv()
logger = logging.getLogger("voicebench-livekit")

INSTRUCTIONS = (Path(__file__).parent / "instructions.md").read_text(encoding="utf-8").strip()
STT_MODEL = os.environ.get("VOICEBENCH_STT", "flux-general-en").removeprefix("deepgram/")
LLM_MODEL = os.environ.get("VOICEBENCH_LLM", "gpt-6-luna").removeprefix("openai/")
TTS_MODEL = os.environ.get("VOICEBENCH_TTS", "inworld-tts-2-flash").removeprefix("inworld/")
TTS_VOICE = os.environ.get("VOICEBENCH_VOICE", "Ashley")
MAX_TOKENS = int(os.environ.get("VOICEBENCH_MAX_TOKENS", "256"))
AGENT_NAME = os.environ.get("VOICEBENCH_AGENT_NAME", "kitebase-voice")


async def entrypoint(ctx: JobContext) -> None:
    await ctx.connect()
    llm_opts: dict[str, object] = {}
    if LLM_MODEL.startswith("gpt-6"):
        llm_opts["reasoning_effort"] = "none"
    session = AgentSession(
        stt=deepgram.STTv2(model=STT_MODEL),
        llm=openai.LLM(
            model=LLM_MODEL,
            temperature=0,
            max_completion_tokens=MAX_TOKENS,
            **llm_opts,
        ),
        tts=inworld.TTS(model=TTS_MODEL, voice=TTS_VOICE),
        turn_detection="stt",
    )
    agent = Agent(instructions=INSTRUCTIONS)
    await session.start(agent=agent, room=ctx.room)


if __name__ == "__main__":
    cli.run_app(
        WorkerOptions(
            entrypoint_fnc=entrypoint,
            agent_name=AGENT_NAME,
            num_idle_processes=2,
        )
    )
