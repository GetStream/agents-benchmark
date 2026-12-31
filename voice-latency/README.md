# Voice latency

Measures **RTC setup**, **audio and video round-trip time (RTT)** and **voice agent time to first audio (TTFA)** from US East (`us-east4`), US West (`us-west2`) and Europe (`europe-west4`).

In the [December 21, 2026 Stream vs LiveKit run](reports/2026-12-21-us-east4/REPORT.md) (historical — collected before this PR with sequential vendor blocks, a single RTC join observation per region, LiveKit `1.7.0`/`v2.9.0`, `e2-small` clients, and the old non-interpolated `percentile()`), Stream had lower observed TTFA in all three regions (recomputed linear medians: **210–447 ms** faster, `1409–1708 ms` vs `1749–1918 ms`). Earlier runs: [December 17 Stream vs LiveKit](reports/2026-12-17-us-east4/REPORT.md), [December 15 FastJoin RTC comparison](reports/2026-12-15-rtc-stream-fastjoin/REPORT.md) and [December 8 Stream vs LiveKit](reports/2026-12-08-us-east4/REPORT.md).

## What is measured

1. **Voice Agent TTFA (`voicebench voice`)** — Compares two full production voice agent stacks on the same GCP `c3d-standard-8` VM in `us-east4` (Northern Virginia) with the exact same direct provider keys, models, voice, `temperature`, `max_tokens`, `reasoning_effort`, and system prompt (`agents/instructions.md`), each using its disclosed production low-latency turn-handling settings:
   - **STT**: Deepgram Flux (`deepgram/flux-general-en`, built-in end-of-turn)
   - **LLM**: OpenAI `gpt-6-luna` over the Responses API (temperature 0, max 256 tokens, reasoning effort none, `store: false`)
   - **TTS**: Inworld `inworld/inworld-tts-2-flash` (voice `Ashley`)
   - **Turn handling parity**: LiveKit (`livekit-agents==1.9.7`) runs with prewarmed Silero VAD, `turn_detection="stt"`, `min_delay=0`, `eager_eot_threshold=0.4`, `preemptive_generation`, and tuned `inworld.TTS` buffering (`buffer_char_threshold=60`, `max_buffer_delay_ms=500`). Stream forwards optional production flow-control (`GEMMA_BASE_URL`, `ROUTER_SPECULATIVE_REPLIES`, `ROUTER_UNIFIED_REPLIES`, `ROUTER_FLOW_JUDGE`, `ROUTER_CHORUS_ASR_URL`) and auth (`ROUTER_AUTH_MODE`) env vars via `infra/setup-server.sh`.
   - **Caller audio**: pre-synthesized 48 kHz mono WAVs for the 8 Kitebase knowledge questions in `shared/questions.yaml`, trimmed to exact speech end so every vendor and region hears bit-for-bit identical audio.
   - **TTFA** is measured purely on the client's monotonic clock over WebRTC: from the moment the final spoken frame is encoded and pulled for transmission (`SendPCMWithHook`) to the first audible agent speech frame decoded (`2` consecutive 20 ms frames above RMS threshold). Inbound audio is kept active during question playback so early/overlapping replies are captured (`early_reply: true`) rather than dropped. Total reply duration, `Setup API`, and `Setup RTC` are recorded separately (LiveKit uses JWT `RoomAgentDispatch` so room creation + agent dispatch happen inside the WebRTC join; `readiness_fallback` flags if the 3 s fallback fired). Each recorded reply (including all onset frames) is transcribed offline with Deepgram Nova-3 after closing the media session, separating `asr_error` / `not_scored` from `failed` checks.
   - **Balanced AB/BA crossover**: `infra/run-bench.sh` runs `voice.calls=50` (`2` warmup + `48` measured = 6 full passes over `k01`–`k08`), alternating vendor order call-by-call and reversing which vendor goes first on each pass for every question.
   - **Statistics**: `voicebench report` uses standard linear-interpolated quantiles (so `p50` is the true median and `p95` is not `max`) and emits deterministic 10,000-iteration 95% **stratified paired bootstrap** CIs matched by `(region, index, question_id)` for `LiveKit − Stream` (reporting both difference of medians and median paired difference, plus voice setup and RTC join+subscribe CIs). `Max pause p95` reflects the longest silence gap between loud frames (including natural inter-sentence pauses), not RTP packet loss.
   - **Caveat**: Single-turn clean TTS clips measure raw TTFA without testing mid-sentence hesitation or background-noise false-interruption rates; aggressive endpointing lowers TTFA with zero quality penalty on trimmed clips.

2. **RTC Audio & Video Latency and Setup (`voicebench rtc`)** — On each dedicated-vCPU regional client VM (default `c3-standard-4` in `us-east4`, `us-west2`, `europe-west4`), two WebRTC peers (`sender` and `receiver`) on the same host (zero clock skew) join the same call/room on each vendor's global Cloud SFU (Stream Video vs LiveKit Cloud, using stock `livekit/server-sdk-go/v2 v2.20.1`):
   - **Setup (`-join-only`)**: `rtc.join_trials=12` (`2` warmup + `10` measured) independent, interleaved sender+receiver pairs per vendor per region. LiveKit auto-creates rooms via JWT `RoomConfiguration`, pumps silence immediately on publish (matching Stream's continuous pull source), and publishes audio+video concurrently (no redundant `CreateRoom` RPC). Both vendors report `ICE RTT`, candidate type, and remote SFU IP from their selected Pion `PeerConnection` candidate pair.
   - **Audio**: 40 ms 1000 Hz Opus pulses injected into continuous 48 kHz silence (scheduled relative to the prior `sentAt`). Both vendors use the exact same post-encode pull boundary (`opusSpeaker.WritePCMWithHook`), and receiver VP8 decoding is paused during audio probes (RTP draining continues, reducing—not completely eliminating—cross-media CPU contention).
   - **Video**: realistic 1280×720 @ 30 fps VP8 GOP (~20 KB multi-packet keyframes on start, probe flips, PLI/FIR, and every 4 s when idle, with ~3.7 KB `libvpx` P-frames in between — ~1.0–1.15 Mbps wire bitrate vs 2.0 Mbps advertised), toggling dark (`avgY≈20`) and bright (`avgY≈235`), assembled with wrap-aware RTP sequence continuity checks and strided full-frame luma averaging on keyframes. Lost flip keyframes superseded by a subsequent PLI/GOP keyframe are recorded as errors instead of inflated RTTs.
   - **One-way network approximation**: Raw `RTT avg/p50/p95` is the primary metric. Local codec decode time (`Local decode`) is calibrated on-host for both Opus and VP8 and subtracted before dividing by 2 for an approximate one-way figure (`Approx. 1-way = max(0, RTT - local_decode) / 2`).
   - **Reproducibility**: Each `infra/run-bench.sh` run uses an isolated remote run directory (`~/runs/<run_id>`) and writes `manifest.json` with git SHA, dirty flag, `VA_COMMIT`, machine type, regions, vendors, and SHA-256 hashes of `config.yaml`, `questions.yaml`, and `audio/*.wav`.

## Running it

```bash
chmod +x infra/*.sh agents/prepare.sh
infra/gcp-server-create.sh        # server VM in GCP us-east4
infra/setup-server.sh             # build and start Stream router + LiveKit worker
infra/gcp-clients-create.sh       # 3 c3-standard-4 clients: us-east4, us-west2, europe-west4
infra/run-bench.sh                # runs RTC + interleaved Join + Voice TTFA -> reports/<date>/
infra/gcp-delete.sh
infra/gcp-server-delete.sh
```
