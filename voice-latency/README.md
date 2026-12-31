# Voice latency

Measures **RTC setup**, **audio and video round-trip time (RTT)** and **voice agent time to first audio (TTFA)** from US East (`us-east4`), US West (`us-west2`) and Europe (`europe-west4`).

In the [December 21, 2026 Stream vs LiveKit run](reports/2026-12-21-us-east4/REPORT.md) (with FastJoin enabled), Stream beat LiveKit on Voice Agent TTFA p50 in all three regions by **201–455 ms** (`1400–1538 ms` vs `1739–1855 ms`), beat LiveKit on Voice Agent setup in all three regions (`568–1060 ms` vs `627–1109 ms`), beat LiveKit on RTC Join + Subscribe by **9–59%** (`300–949 ms` vs `732–1227 ms`), and delivered lower average audio RTT in all three regions (`2.1–10.3 ms` vs `5.0–11.9 ms`). Earlier runs: [December 17 Stream vs LiveKit](reports/2026-12-17-us-east4/REPORT.md), [December 15 FastJoin RTC comparison](reports/2026-12-15-rtc-stream-fastjoin/REPORT.md) and [December 8 Stream vs LiveKit](reports/2026-12-08-us-east4/REPORT.md).

## What is measured

1. **Voice Agent TTFA (`voicebench voice`)** — Both voice agents run on the same GCP `c3d-standard-8` VM in `us-east4` (Northern Virginia) with the exact same direct provider keys, models, voice, `temperature`, `max_tokens`, `reasoning_effort`, and system prompt (`agents/instructions.md`), each configured with its production low-latency turn-handling settings:
   - **STT**: Deepgram Flux (`deepgram/flux-general-en`, built-in end-of-turn)
   - **LLM**: OpenAI `gpt-6-luna` over the Responses API (temperature 0, max 256 tokens, reasoning effort none, `store: false`)
   - **TTS**: Inworld `inworld/inworld-tts-2-flash` (voice `Ashley`)
   - **Turn handling parity**: LiveKit (`livekit-agents==1.9.7`) runs with prewarmed Silero VAD, `turn_detection="stt"`, `min_delay=0`, `eager_eot_threshold=0.4`, `preemptive_generation`, and tuned `inworld.TTS` buffering (`buffer_char_threshold=60`, `max_buffer_delay_ms=500`). Stream forwards optional production flow-control (`GEMMA_BASE_URL`, `ROUTER_SPECULATIVE_REPLIES`, `ROUTER_UNIFIED_REPLIES`, `ROUTER_FLOW_JUDGE`, `ROUTER_CHORUS_ASR_URL`) and auth (`ROUTER_AUTH_MODE`) env vars via `infra/setup-server.sh`.
   - **Caller audio**: pre-synthesized 48 kHz mono WAVs for the 8 Kitebase knowledge questions in `shared/questions.yaml`, trimmed to exact speech end so every vendor and region hears bit-for-bit identical audio.
   - **TTFA** is measured purely on the client's monotonic clock over WebRTC: from the moment the final spoken frame is encoded and pulled for transmission (`SendPCMWithHook`) to the first audible agent speech frame decoded (`2` consecutive 20 ms frames above RMS threshold). Total reply duration, `Setup API`, and `Setup RTC` are recorded separately (LiveKit uses JWT `RoomAgentDispatch` so room creation + agent dispatch happen inside the WebRTC join). Every recorded agent reply (including all onset frames) is transcribed offline with Deepgram Nova-3 to run the `shared/questions.yaml` answer check.
   - **True call-by-call interleaving**: `infra/run-bench.sh` runs `voice.calls=42` (`2` warmup + `40` measured = 5 passes over `k01`–`k08`), invoking `voicebench-stream` and `voicebench-livekit` one call index at a time in alternating vendor order so both share any provider latency drift.
   - **Statistics**: `voicebench report` uses standard linear-interpolated quantiles (so `p50` is the true median and `p95` is not `max`) and emits deterministic 95% paired bootstrap confidence intervals (matched by region and call index) for `LiveKit − Stream` TTFA differences (per region and pooled). `Max pause p95` reflects the longest silence gap between loud frames (including natural inter-sentence pauses), not RTP packet loss.
   - **Caveat**: Single-turn clean TTS clips measure raw TTFA without testing mid-sentence hesitation or background-noise false-interruption rates; aggressive endpointing lowers TTFA with zero quality penalty on trimmed clips.

2. **RTC Audio & Video Latency and Setup (`voicebench rtc`)** — On each dedicated-vCPU regional client VM (default `c3d-standard-4` in `us-east4`, `us-west2`, `europe-west4`), two WebRTC peers (`sender` and `receiver`) on the same host (zero clock skew) join the same call/room on each vendor's global Cloud SFU (Stream Video vs LiveKit Cloud, using stock `livekit/server-sdk-go/v2 v2.20.1`):
   - **Setup (`-join-only`)**: `rtc.join_trials=12` (`2` warmup + `10` measured) independent, interleaved sender+receiver pairs per vendor per region. LiveKit auto-creates rooms via JWT `RoomConfiguration` and publishes audio+video concurrently (no redundant `CreateRoom` RPC). Both vendors report `ICE RTT` and remote SFU IP from their underlying Pion `PeerConnection` stats.
   - **Audio**: 40 ms 1000 Hz Opus pulses injected into continuous 48 kHz silence (honoring `rtc.probe_interval_ms`). Both vendors fire `onSend` **after** Opus encoding, immediately before handing the encoded packet to WebRTC, and receiver VP8 decoding is paused during audio probes (while RTP draining continues) so there is zero cross-media CPU contention.
   - **Video**: realistic textured multi-packet 640×360 VP8 @ 30 fps keyframes (~26 KB each, ~22 RTP packets) toggling dark (`avgY≈20`) and bright (`avgY≈235`), measured with strided full-frame luma averaging.
   - **One-way network estimate**: Local codec decode time (`Local decode`) is calibrated on-host for both Opus and VP8 before probing and subtracted before dividing by 2 (`Est. 1-way net avg = max(0, RTT - local_decode) / 2`).

## Running it

```bash
chmod +x infra/*.sh agents/prepare.sh
infra/gcp-server-create.sh        # server VM in GCP us-east4
infra/setup-server.sh             # build and start Stream router + LiveKit worker
infra/gcp-clients-create.sh       # 3 c3d-standard-4 clients: us-east4, us-west2, europe-west4
infra/run-bench.sh                # runs RTC + interleaved Join + Voice TTFA -> reports/<date>/
infra/gcp-delete.sh
infra/gcp-server-delete.sh
```
