"""LiveKit voice agent worker for voice-latency benchmark.

Uses direct provider keys (DEEPGRAM_API_KEY, OPENAI_API_KEY, INWORLD_API_KEY) and the exact
same STT, LLM, TTS, voice, model settings, and instructions as the Stream Agents router on
the same host, configured with LiveKit's recommended low-latency Deepgram Flux settings.
"""
import logging
import math
import os
from pathlib import Path

from dotenv import load_dotenv
from livekit.agents import Agent, AgentSession, JobContext, JobProcess, TurnHandlingOptions, WorkerOptions, cli
from livekit.plugins import deepgram, inworld, openai, silero

load_dotenv()
logger = logging.getLogger("voicebench-livekit")


def _env_bool(name: str, default: bool) -> bool:
    raw = os.environ.get(name)
    if raw is None or raw.strip() == "":
        return default
    val = raw.strip().lower()
    if val in ("1", "true", "yes", "on"):
        return True
    if val in ("0", "false", "no", "off"):
        return False
    raise ValueError(f"invalid boolean for {name}: {raw!r}")


def _env_optional_float(name: str, default: float | None = None) -> float | None:
    raw = os.environ.get(name)
    if raw is None or raw.strip() == "":
        return default
    val = float(raw.strip())
    if not math.isfinite(val):
        raise ValueError(f"non-finite float for {name}: {raw!r}")
    return val


def _env_float(name: str, default: float) -> float:
    val = _env_optional_float(name, default)
    assert val is not None
    return val


INSTRUCTIONS = (Path(__file__).parent / "instructions.md").read_text(encoding="utf-8").strip()
STT_MODEL = os.environ.get("VOICEBENCH_STT", "flux-general-en").removeprefix("deepgram/")
LLM_MODEL = os.environ.get("VOICEBENCH_LLM", "gpt-6-luna").removeprefix("openai/")
TTS_MODEL = os.environ.get("VOICEBENCH_TTS", "inworld-tts-2-flash").removeprefix("inworld/")
TTS_VOICE = os.environ.get("VOICEBENCH_VOICE", "Ashley")
TEMPERATURE = _env_optional_float("VOICEBENCH_TEMPERATURE", 0.0)
MAX_TOKENS = int(os.environ.get("VOICEBENCH_MAX_TOKENS", "256"))
REASONING_EFFORT = os.environ.get("VOICEBENCH_REASONING_EFFORT", "none").strip()
OPENAI_API = os.environ.get("VOICEBENCH_OPENAI_API", "responses").strip().lower()
if OPENAI_API not in ("responses", "chat_completions"):
    raise ValueError(f"unsupported VOICEBENCH_OPENAI_API: {OPENAI_API!r} (expected 'responses' or 'chat_completions')")
EAGER_EOT_THRESHOLD = _env_optional_float("VOICEBENCH_EAGER_EOT_THRESHOLD", 0.4)
MIN_ENDPOINTING_DELAY = _env_float("VOICEBENCH_MIN_ENDPOINTING_DELAY", 0.0)
PREEMPTIVE_GENERATION = _env_bool("VOICEBENCH_PREEMPTIVE_GENERATION", True)
TTS_BUFFER_CHARS = int(os.environ.get("VOICEBENCH_TTS_BUFFER_CHARS", "60"))
TTS_MAX_DELAY_MS = int(os.environ.get("VOICEBENCH_TTS_MAX_DELAY_MS", "500"))
AGENT_NAME = os.environ.get("VOICEBENCH_AGENT_NAME", "kitebase-voice")


def prewarm(proc: JobProcess) -> None:
    proc.userdata["vad"] = silero.VAD.load()


def build_llm():
    if OPENAI_API == "responses":
        kwargs: dict[str, object] = {
            "model": LLM_MODEL,
            "max_output_tokens": MAX_TOKENS,
            "store": False,
        }
        if REASONING_EFFORT:
            kwargs["reasoning"] = {"effort": REASONING_EFFORT}
        if TEMPERATURE is not None and (REASONING_EFFORT in ("", "none")):
            kwargs["temperature"] = TEMPERATURE
        return openai.responses.LLM(**kwargs)

    kwargs = {
        "model": LLM_MODEL,
        "max_completion_tokens": MAX_TOKENS,
        "store": False,
    }
    if REASONING_EFFORT:
        kwargs["reasoning_effort"] = REASONING_EFFORT
    if TEMPERATURE is not None and (REASONING_EFFORT in ("", "none")):
        kwargs["temperature"] = TEMPERATURE
    return openai.LLM(**kwargs)


def build_session(vad=None) -> AgentSession:
    stt_kwargs: dict[str, object] = {"model": STT_MODEL}
    if EAGER_EOT_THRESHOLD is not None:
        stt_kwargs["eager_eot_threshold"] = EAGER_EOT_THRESHOLD

    turn_handling: TurnHandlingOptions = {
        "turn_detection": "stt",
        "endpointing": {"min_delay": MIN_ENDPOINTING_DELAY},
        "preemptive_generation": {"enabled": PREEMPTIVE_GENERATION},
    }

    session_kwargs: dict[str, object] = {
        "stt": deepgram.STTv2(**stt_kwargs),
        "llm": build_llm(),
        "tts": inworld.TTS(
            model=TTS_MODEL,
            voice=TTS_VOICE,
            buffer_char_threshold=TTS_BUFFER_CHARS,
            max_buffer_delay_ms=TTS_MAX_DELAY_MS,
        ),
        "turn_handling": turn_handling,
    }
    if vad is not None:
        session_kwargs["vad"] = vad
    return AgentSession(**session_kwargs)


async def entrypoint(ctx: JobContext) -> None:
    await ctx.connect()
    vad = ctx.proc.userdata.get("vad") or silero.VAD.load()
    session = build_session(vad=vad)
    agent = Agent(instructions=INSTRUCTIONS)
    await session.start(agent=agent, room=ctx.room)


if __name__ == "__main__":
    cli.run_app(
        WorkerOptions(
            entrypoint_fnc=entrypoint,
            prewarm_fnc=prewarm,
            agent_name=AGENT_NAME,
            num_idle_processes=2,
        )
    )
