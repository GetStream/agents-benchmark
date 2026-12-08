# Voice latency, 2026-12-08 (GCP us-east4)

Two voice agent stacks — **Stream Agents** (`acceleration/cmd/router`) and **LiveKit Agents** (`livekit-agents==1.7.0`) — self-hosted side-by-side on one GCP VM in `us-east4` (Northern Virginia, `c3d-standard-8`, 8 vCPU / 32 GB AMD EPYC Genoa) and connected to their respective cloud WebRTC SFUs (Stream Video Edge and LiveKit Cloud `US East B`).

Clients in three GCP regions — **`us-east4`** (Northern Virginia), **`us-west2`** (Los Angeles), and **`europe-west4`** (Netherlands) — ran two measurements against both vendors:

1. **Voice Agent Time to First Audio (TTFA)**: 18 fresh calls per vendor per region (2 warmup + 16 measured = 2 passes over `k01`–`k08` from `shared/questions.yaml`), interleaved in alternating vendor order. Both vendors used the exact same models (`deepgram/flux-general-en` STT, `openai/gpt-6-luna` LLM at temperature 0 / max tokens 256 / reasoning effort none, `inworld/inworld-tts-2-flash` voice `Ashley` TTS) and the exact same prompt and Kitebase fact sheet.
2. **RTC Media Latency (audio & video)**: same-host `sender` → Cloud SFU → `receiver` in each region (zero clock skew) for both **Opus audio** and **640×360 VP8 @ 30 fps video** (40 probes per media type per vendor per region: 5 warmup + 35 measured).

## Results

### Voice Agent Time to First Audio (TTFA)

Measured calls only (warmup left out). `TTFA` runs from the end of the caller's spoken audio (`t_speech_end`, last non-silent 20 ms Opus frame sent) to the first audible agent frame received by the client (`t_first_audio`, 2 consecutive 20 ms frames with PCM RMS ≥ 450). `Total` runs from `t_speech_end` to the end of the agent's spoken reply. `Setup` is measured separately (session/room creation, dispatch, WebRTC join, and remote track subscription before audio starts).

| Region | Vendor | Measured | Errors | Answer check | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 | Max gap p95 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | Stream | 16 | 0 | 16/16 | **1778 ms** | **2053 ms** | 4559 ms | 6619 ms | 1175 ms | 800 ms |
| us-east4 | LiveKit | 16 | 0 | 16/16 | 2077 ms | 2113 ms | **2616 ms** | 7417 ms | 722 ms | 600 ms |
| us-west2 | Stream | 16 | 0 | 16/16 | **1638 ms** | **1770 ms** | **2838 ms** | 6380 ms | 1639 ms | 720 ms |
| us-west2 | LiveKit | 16 | 0 | 16/16 | 1919 ms | 2060 ms | 2861 ms | 7439 ms | 1067 ms | 659 ms |
| europe-west4 | Stream | 16 | 0 | 16/16 | **1658 ms** | **1830 ms** | 2899 ms | 6598 ms | 1667 ms | 781 ms |
| europe-west4 | LiveKit | 16 | 0 | 16/16 | 2139 ms | 2134 ms | **2496 ms** | 6837 ms | 1197 ms | 743 ms |

Key takeaways:

- **Stream Agents was 281–481 ms faster than LiveKit at TTFA p50 in all three regions** (-299 ms in `us-east4`, -281 ms in `us-west2`, -481 ms in `europe-west4`) and faster on TTFA average in all three regions (-60 ms in `us-east4`, -290 ms in `us-west2`, -304 ms in `europe-west4`).
- **Stream `us-east4` p95 outlier (4559 ms):** One call (`us-east4 #12 k05`) hit 4559 ms TTFA (the second-highest `us-east4` Stream call was 2717 ms); with 16 measured calls, the 95th percentile selects the single maximum sample.
- **Session setup:** LiveKit connected and subscribed faster (`722–1197 ms` p50) than Stream (`1175–1667 ms` p50), because Stream's call setup includes creating the Stream Video call, dispatching the router's voice session over HTTP, and waiting for the router to join the SFU before returning.
- **Reply length and answer accuracy:** Offline Deepgram Nova-3 transcription of every recorded agent reply passed **96/96 (100%)** of the `shared/questions.yaml` factual checks across both vendors (Stream averaged 90–95 transcribed characters per reply; LiveKit averaged 94–96).

### Stream router internal turn timing

Stream's router logs per-stage timing for every voice turn (`speech_end_to_audible_ms`), which lets us see where time is spent inside the Stream pipeline across all 55 logged turns (warmup + measured across all 3 regions):

| Stage | p50 | avg | p95 | Notes |
| --- | ---: | ---: | ---: | --- |
| `stt_ms` | 10.9 ms | 11.2 ms | 19.6 ms | Deepgram Flux streaming STT finalization |
| `cadence_ms` | 350.3 ms | 304.1 ms | 380.6 ms | Turn cadence / silence window before end-of-turn |
| `decision_ms` | 618.8 ms | 654.0 ms | 903.8 ms | Stream's turn-taking decision model |
| `model_to_first_text_ms` | 358.9 ms | 621.2 ms | 1538.3 ms | OpenAI `gpt-6-luna` TTFT |
| `text_to_tts_ms` | 88.2 ms | 84.1 ms | 120.1 ms | Sentence chunking / TTS dispatch |
| `tts_to_audio_ms` | 122.6 ms | 132.7 ms | 230.9 ms | Inworld `inworld-tts-2-flash` time to first audio |
| **`speech_end_to_audible_ms`** | **1601.4 ms** | **1804.6 ms** | **2749.9 ms** | Router-side total (client adds ~60–160 ms network + decode) |

The single largest stage inside Stream's pipeline was `decision_ms` (618.8 ms p50) — Stream's turn-taking decision model — followed by `model_to_first_text_ms` (358.9 ms p50) and `cadence_ms` (350.3 ms p50).

### RTC Media Latency (Sender → Cloud SFU → Receiver, same region)

Both peers run inside the same `voicebench` process on each regional client VM, eliminating clock skew. `RTT` is measured from the exact RTP packet transmission timestamp (`onSend` / `onFlip`) to when the receiver decodes the audio energy spike (Opus) or VP8 keyframe luma flip (`avgY` dark=20 ↔ bright=235). `Est. 1-way avg` is `RTT avg / 2`.

| Region | Media | Vendor | Probes | Errors | RTT avg | RTT p50 | RTT p95 | Est. 1-way avg | Join | Subscribe | ICE RTT |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | audio | **Stream** | 35 | 0 | **3.4 ms** | **3.3 ms** | **3.9 ms** | **1.7 ms** | 347 ms | 456 ms | 2.7 ms |
| us-east4 | audio | LiveKit | 35 | 0 | 5.2 ms | 5.2 ms | 6.4 ms | 2.6 ms | 760 ms | 167 ms | n/a |
| us-east4 | video | **LiveKit** | 35 | 0 | **9.7 ms** | **9.1 ms** | 12.9 ms | **4.9 ms** | 760 ms | 167 ms | n/a |
| us-east4 | video | Stream | 35 | 0 | 10.5 ms | 10.7 ms | **12.2 ms** | 5.2 ms | 347 ms | 456 ms | 2.7 ms |
| us-west2 | audio | **Stream** | 35 | 0 | **8.8 ms** | **8.8 ms** | **9.0 ms** | **4.4 ms** | 1067 ms | 423 ms | 8.5 ms |
| us-west2 | audio | LiveKit | 35 | 0 | 10.8 ms | 10.8 ms | 12.2 ms | 5.4 ms | 1195 ms | 133 ms | n/a |
| us-west2 | video | **Stream** | 35 | 0 | **13.7 ms** | **13.9 ms** | **14.8 ms** | **6.8 ms** | 1067 ms | 423 ms | 8.8 ms |
| us-west2 | video | LiveKit | 35 | 0 | 15.7 ms | 15.6 ms | 17.1 ms | 7.9 ms | 1195 ms | 133 ms | n/a |
| europe-west4 | audio | **Stream** | 35 | 0 | **10.4 ms** | **10.3 ms** | **10.7 ms** | **5.2 ms** | 1663 ms | 414 ms | 10.1 ms |
| europe-west4 | audio | LiveKit | 35 | 0 | 11.7 ms | 11.9 ms | 13.0 ms | 5.9 ms | 953 ms | 126 ms | n/a |
| europe-west4 | video | Stream | 35 | 0 | **16.9 ms** | **16.9 ms** | **17.9 ms** | 8.5 ms | 1663 ms | 414 ms | 10.1 ms |
| europe-west4 | video | LiveKit | 35 | 0 | **16.9 ms** | 17.1 ms | 18.3 ms | **8.4 ms** | 953 ms | 126 ms | n/a |

Key takeaways:

- **Audio RTC:** Stream Video Edge beat LiveKit Cloud in **all three regions** — `3.4 ms` vs `5.2 ms` RTT in `us-east4` (`1.7 ms` vs `2.6 ms` est. 1-way), `8.8 ms` vs `10.8 ms` in `us-west2`, and `10.4 ms` vs `11.7 ms` in `europe-west4` — with notably tighter jitter (p95 within 0.2–0.6 ms of p50 for Stream vs 1.1–1.4 ms for LiveKit).
- **Video RTC (640×360 VP8 @ 30 fps):** Stream was 2.0 ms faster in `us-west2` (`13.7 ms` vs `15.7 ms`), tied LiveKit in `europe-west4` (`16.9 ms` vs `16.9 ms`), and trailed by 0.8 ms in `us-east4` (`10.5 ms` vs `9.7 ms`).
- **Observed Stream SFU edge IPs:** `us-east4` `150.136.237.132`, `us-west2` `147.224.34.187`, `europe-west4` `132.145.21.109` (each client landed on a local regional edge, matching the 2.7 ms / 8.5 ms / 10.1 ms ICE RTT).

## Failures

- **Errors: none.** 0 errors and 0 timeouts across all 96 measured voice calls (plus 12 warmup) and all 420 measured RTC probes (plus 60 warmup).

## Settings, and what differed

Every agent used the same models, voice, prompt, and Kitebase fact sheet:

- **STT:** `deepgram/flux-general-en` (Deepgram Flux with built-in end-of-turn).
- **LLM:** `openai/gpt-6-luna`, temperature `0`, max output tokens `256`, reasoning effort `none`.
- **TTS:** `inworld/inworld-tts-2-flash`, voice `Ashley`.
- **Prompt & knowledge:** Concise Kitebase voice support instructions (`agents/instructions.md`) with the Kitebase pricing/security/tablet fact sheet embedded directly in the prompt so neither framework's tool-calling or RAG stack confounds voice pipeline latency.
- **Turn detection differences:**
  - **Stream** runs Deepgram Flux plus its built-in cadence + turn-taking decision model (`decision_ms` ~619 ms p50 in this run).
  - **LiveKit** uses `livekit-agents==1.7.0` with `turn_detection="stt"` (Deepgram Flux's native end-of-turn detection) and `deepgram.STTv2(model="flux-general-en")` with direct provider API keys (`OPENAI_API_KEY`, `DEEPGRAM_API_KEY`, `INWORLD_API_KEY`) and `num_idle_processes=2` warm workers.
- **ICE RTT reporting:** `getstream-go-webrtc` exposes the underlying Pion `PeerConnection` stats, so Stream rows include `ICE RTT`; `livekit/server-sdk-go/v2` does not export the subscriber `PeerConnection` directly, so LiveKit's `ICE RTT` column is `n/a` (the measured end-to-end media RTT itself is unaffected).
- **Answer check rescore:** Deepgram Nova-3 transcribed `"2 GB"` in `k04` replies as `"two gigabytes"` for both vendors; `spokenVariants` in `cmd/voicebench/config.go` was updated to recognize `"two gigabyte(s)"` and `voicebench rescore` was run on the saved JSONL transcripts.

## Setup

| | |
| --- | --- |
| Server | GCP `c3d-standard-8` (`us-east4-a`, Northern Virginia), 8 vCPU / 32 GB (AMD EPYC 9B14 Genoa), Ubuntu 24.04.5 LTS, dedicated `voicebench-server` VPC (deleted after the run) |
| Clients | GCP `e2-small`, Debian 12, in `us-east4-a`, `us-west2-a`, and `europe-west4-a`, on dedicated `voicebench-clients` VPC with SSH only through IAP (deleted after the run) |
| Models | Deepgram `flux-general-en`, OpenAI `gpt-6-luna` (temp `0`, max tokens `256`, effort `none`), Inworld `inworld-tts-2-flash` (`Ashley`) |
| Stream | router from [Vision-Agents](https://github.com/GetStream/Vision-Agents) `773a88ede056ce1c447c7bf6846a1e382a20e3f8`, Docker, Postgres 19, Redis 7; Go SDK `v0.6.1-0.20261208201806-773a88ede056`, `getstream-go-webrtc` `e1adb0e63b09`, Stream Video Cloud SFU |
| LiveKit | `livekit-agents[openai,deepgram,inworld]==1.7.0`, Python 3.12, LiveKit Cloud (`US East B`), Go client `livekit/server-sdk-go/v2` `v2.9.0` |
| Times (UTC) | `us-east4` 21:01:37–21:11:23, `us-west2` 21:12:53–21:22:57, `europe-west4` 21:24:40–21:35:27 |

Commands, from `voice-latency/`:

```bash
infra/gcp-server-create.sh
VA_COMMIT=773a88ede056ce1c447c7bf6846a1e382a20e3f8 infra/setup-server.sh
infra/gcp-clients-create.sh
REPORT_DATE=2026-12-08-us-east4 infra/run-bench.sh
infra/gcp-delete.sh
infra/gcp-server-delete.sh
```

## Raw results

- `voice-us-east4.jsonl`, `voice-us-west2.jsonl`, `voice-europe-west4.jsonl`: one line per voice call, with timings, transcript, and answer check.
- `rtc-us-east4.jsonl`, `rtc-us-west2.jsonl`, `rtc-europe-west4.jsonl`: one line per RTC audio/video run, with every probe's RTT and join/subscribe timings.
- `run-<region>.log`: client stdout/stderr logs.
- `tables.md`: generated by `voicebench report --dir reports/2026-12-08-us-east4`.
