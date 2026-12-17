# Voice latency, 2026-12-17 (GCP us-east4)

Two voice agent stacks — **Stream Agents** (`acceleration/cmd/router` at `0dbe921b49e8f921f1202c09fe25e562870f9e0f`, with FastJoin enabled in `getstream-go-webrtc`) and **LiveKit Agents** (`livekit-agents==1.7.0`) — self-hosted side-by-side on one GCP VM in `us-east4` (Northern Virginia, `c3d-standard-8`, 8 vCPU / 32 GB AMD EPYC Genoa) and connected to their respective cloud WebRTC SFUs (Stream Video Edge and LiveKit Cloud `US East B`).

Clients in three GCP regions — **`us-east4`** (Northern Virginia), **`us-west2`** (Los Angeles), and **`europe-west4`** (Netherlands) — ran two measurements against both vendors:

1. **Voice Agent Time to First Audio (TTFA)**: 18 fresh calls per vendor per region (2 warmup + 16 measured = 2 passes over `k01`–`k08` from `shared/questions.yaml`), interleaved in alternating vendor order. Both vendors used the exact same models (`deepgram/flux-general-en` STT, `openai/gpt-6-luna` LLM at temperature 0 / max tokens 256 / reasoning effort none, `inworld/inworld-tts-2-flash` voice `Ashley` TTS) and the exact same prompt and Kitebase fact sheet.
2. **RTC Media Latency (audio & video)**: same-host `sender` → Cloud SFU → `receiver` in each region (zero clock skew) for both **Opus audio** and **640×360 VP8 @ 30 fps video** (40 probes per media type per vendor per region: 5 warmup + 35 measured).

## Results

### Voice Agent Time to First Audio (TTFA)

Measured calls only (warmup left out). `TTFA` runs from the end of the caller's spoken audio (`t_speech_end`, last non-silent 20 ms Opus frame sent) to the first audible agent frame received by the client (`t_first_audio`, 2 consecutive 20 ms frames with PCM RMS ≥ 450). `Total` runs from `t_speech_end` to the end of the agent's spoken reply. `Setup` is measured separately (session/room creation, dispatch, WebRTC join, and remote track subscription before audio starts).

| Region | Vendor | Measured | Errors | Answer check | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 | Max gap p95 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | **LiveKit** | 16 | 0 | 16/16 | **2079 ms** | **2114 ms** | **3140 ms** | **7499 ms** | 712 ms | **600 ms** |
| us-east4 | Stream | 16 | 0 | 16/16 | 2358 ms | 3206 ms | 7400 ms | 7798 ms | **566 ms** | 680 ms |
| us-west2 | **LiveKit** | 16 | 0 | 16/16 | **1922 ms** | **2012 ms** | **2702 ms** | **6601 ms** | 1171 ms | **582 ms** |
| us-west2 | Stream | 16 | 0 | 16/16 | 3919 ms | 5020 ms | 11219 ms | 10639 ms | **1034 ms** | 780 ms |
| europe-west4 | **LiveKit** | 16 | 0 | 16/16 | **1938 ms** | **2096 ms** | **2757 ms** | 6895 ms | 1159 ms | **639 ms** |
| europe-west4 | Stream | 16 | 0 | 16/16 | 2059 ms | 2234 ms | 3158 ms | **6559 ms** | **1059 ms** | 760 ms |

Key takeaways:

- **FastJoin flipped session setup in Stream's favor in all three regions:** Stream's Voice Agent setup p50 dropped dramatically compared to [2026-12-08](../2026-12-08-us-east4/REPORT.md) — `1175 ms` → **`566 ms`** in `us-east4`, `1639 ms` → **`1034 ms`** in `us-west2`, and `1667 ms` → **`1059 ms`** in `europe-west4` — beating LiveKit (`712 ms` / `1171 ms` / `1159 ms`) by **100–146 ms** in every region.
- **Voice TTFA regressed for Stream relative to Dec 8, while LiveKit held flat (~1922–2079 ms p50):**
  - In `europe-west4` (17:16–17:26 UTC), Stream was close to LiveKit (`2059 ms` vs `1938 ms` TTFA p50; `6559 ms` vs `6895 ms` Total p50) with 0 calls above 3.5 s.
  - In `us-east4` (16:53–17:02 UTC), Stream hit `2358 ms` p50 with 4 tail spikes between 6.8–7.4 s (`7400 ms` p95).
  - In `us-west2` (17:04–17:14 UTC), Stream jumped to `3919 ms` p50 (`5020 ms` avg, `11219 ms` p95, 14/16 calls > 3.5 s), coinciding with the same OpenAI `gpt-6-luna` latency spike window observed in the `chat-latency` run and amplified by Stream's turn-taking `llm-flow` model falling back to `gpt-6-luna` (when no separate Gemma API key is configured on the benchmark VM), making two OpenAI calls per turn instead of one.
- **Reliability & accuracy:** 0 errors, 0 dropped frames, and **96/96 (100%)** factual answer checks passed across both vendors and all three regions.

### RTC Media Latency (Sender → Cloud SFU → Receiver, same region)

Both peers run inside the same `voicebench` process on each regional client VM, eliminating clock skew. `RTT` is measured from the exact RTP packet transmission timestamp (`onSend` / `onFlip`) to when the receiver decodes the audio energy spike (Opus) or VP8 keyframe luma flip (`avgY` dark=20 ↔ bright=235). `Est. 1-way avg` is `RTT avg / 2`.

| Region | Media | Vendor | Probes | Errors | RTT avg | RTT p50 | RTT p95 | Est. 1-way avg | Join | Subscribe | ICE RTT |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | audio | **Stream** | 35 | 0 | **2.5 ms** | **2.3 ms** | **3.4 ms** | **1.3 ms** | **297 ms** | **57 ms** | 1.3 ms |
| us-east4 | audio | LiveKit | 35 | 0 | 5.7 ms | 5.9 ms | 7.1 ms | 2.9 ms | 617 ms | 204 ms | n/a |
| us-east4 | video | **Stream** | 35 | 0 | **8.6 ms** | **8.7 ms** | **10.8 ms** | **4.3 ms** | **297 ms** | **57 ms** | 1.5 ms |
| us-east4 | video | LiveKit | 35 | 0 | 10.7 ms | 10.6 ms | 13.3 ms | 5.3 ms | 617 ms | 204 ms | n/a |
| us-west2 | audio | **Stream** | 35 | 0 | **9.4 ms** | **9.4 ms** | **9.8 ms** | **4.7 ms** | **888 ms** | **44 ms** | 8.6 ms |
| us-west2 | audio | LiveKit | 35 | 0 | 11.5 ms | 11.8 ms | 13.0 ms | 5.8 ms | 950 ms | 290 ms | n/a |
| us-west2 | video | **Stream** | 35 | 0 | **14.6 ms** | **14.6 ms** | **15.5 ms** | **7.3 ms** | **888 ms** | **44 ms** | 8.6 ms |
| us-west2 | video | LiveKit | 35 | 0 | 16.6 ms | 16.9 ms | 18.0 ms | 8.3 ms | 950 ms | 290 ms | n/a |
| europe-west4 | audio | **Stream** | 35 | 0 | **11.3 ms** | **11.3 ms** | **11.6 ms** | **5.6 ms** | **598 ms** | **44 ms** | 10.9 ms |
| europe-west4 | audio | LiveKit | 35 | 0 | 12.0 ms | 11.9 ms | 13.3 ms | 6.0 ms | 1128 ms | 216 ms | n/a |
| europe-west4 | video | **LiveKit** | 35 | 0 | **17.3 ms** | **17.2 ms** | 19.4 ms | **8.7 ms** | 1128 ms | 216 ms | n/a |
| europe-west4 | video | Stream | 35 | 0 | 17.9 ms | 17.9 ms | **18.6 ms** | 8.9 ms | **598 ms** | **44 ms** | 11.0 ms |

Key takeaways:

- **Audio RTC:** Stream Video Edge beat LiveKit Cloud in **all three regions** — **`2.5 ms` vs `5.7 ms`** RTT in `us-east4` (`1.3 ms` vs `2.9 ms` est. 1-way), **`9.4 ms` vs `11.5 ms`** in `us-west2`, and **`11.3 ms` vs `12.0 ms`** in `europe-west4` — with tighter p95 jitter in every region.
- **Video RTC (640×360 VP8 @ 30 fps):** Stream beat LiveKit in `us-east4` (**`8.6 ms` vs `10.7 ms`**) and `us-west2` (**`14.6 ms` vs `16.6 ms`**), and was within `0.6 ms` in `europe-west4` (`17.9 ms` vs `17.3 ms`, with tighter p95 at `18.6 ms` vs `19.4 ms`).
- **RTC Join + Subscribe (FastJoin):** Stream beat LiveKit by **25–57%** across all three regions — **`354 ms` vs `821 ms`** (`us-east4`), **`932 ms` vs `1240 ms`** (`us-west2`), and **`642 ms` vs `1344 ms`** (`europe-west4`).
- **Observed Stream SFU edge IPs (RTC):** `us-east4` `129.213.87.126`, `us-west2` `192.9.146.243`, `europe-west4` `132.145.21.109` (matching the 1.3–1.5 ms / 8.6 ms / 10.9–11.0 ms ICE RTT).

## Failures

- **Errors: none.** 0 errors and 0 timeouts across all 96 measured voice calls (plus 12 warmup) and all 420 measured RTC probes (plus 60 warmup).

## Setup

| | |
| --- | --- |
| Server | GCP `c3d-standard-8` (`us-east4-a`, Northern Virginia), 8 vCPU / 32 GB (AMD EPYC Genoa), Ubuntu 24.04.5 LTS, dedicated `voicebench-server` VPC (deleted after the run) |
| Clients | GCP `e2-small`, Debian 12, in `us-east4-a`, `us-west2-a`, and `europe-west4-a`, on dedicated `voicebench-clients` VPC with SSH only through IAP (deleted after the run) |
| Models | Deepgram `flux-general-en`, OpenAI `gpt-6-luna` (temp `0`, max tokens `256`, effort `none`), Inworld `inworld-tts-2-flash` (`Ashley`) |
| Stream | router from [Vision-Agents](https://github.com/GetStream/Vision-Agents) `0dbe921b49e8f921f1202c09fe25e562870f9e0f`, Docker, Postgres 19, Redis 7; FastJoin enabled in `getstream-go-webrtc`, Stream Video Cloud SFU |
| LiveKit | `livekit-agents[openai,deepgram,inworld]==1.7.0`, Python 3.12, LiveKit Cloud (`US East B`), Go client `livekit/server-sdk-go/v2` `v2.9.0` |
| Times (UTC) | `us-east4` 16:53:04–17:02:24, `us-west2` 17:04:33–17:14:39, `europe-west4` 17:16:52–17:26:40 |

Commands, from `voice-latency/`:

```bash
infra/gcp-server-create.sh
VA_COMMIT=0dbe921b49e8f921f1202c09fe25e562870f9e0f infra/setup-server.sh
infra/gcp-clients-create.sh
REPORT_DATE=2026-12-17-us-east4 infra/run-bench.sh
infra/gcp-delete.sh
infra/gcp-server-delete.sh
```

## Raw results

- `voice-us-east4.jsonl`, `voice-us-west2.jsonl`, `voice-europe-west4.jsonl`: one line per voice call, with timings, transcript, and answer check.
- `rtc-us-east4.jsonl`, `rtc-us-west2.jsonl`, `rtc-europe-west4.jsonl`: one line per RTC audio/video run, with every probe's RTT and join/subscribe timings.
- `run-<region>.log`: client stdout/stderr logs.
- `tables.md`: generated by `voicebench report --dir reports/2026-12-17-us-east4`.
