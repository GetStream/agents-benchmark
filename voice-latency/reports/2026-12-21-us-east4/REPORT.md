# Voice latency, 2026-12-21 (GCP us-east4)

Two voice agent stacks — **Stream Agents** (`acceleration/cmd/router` at `f6ffe36cfedd0ad7605ae70166e26459ea2b5315`, with FastJoin enabled in `getstream-go-webrtc`) and **LiveKit Agents** (`livekit-agents==1.7.0`) — self-hosted side-by-side on one GCP VM in `us-east4` (Northern Virginia, `c3d-standard-8`, 8 vCPU / 32 GB AMD EPYC Genoa) and connected to their respective cloud WebRTC SFUs (Stream Video Edge and LiveKit Cloud `US East B`).

Clients in three GCP regions — **`us-east4`** (Northern Virginia), **`us-west2`** (Los Angeles), and **`europe-west4`** (Netherlands) — ran two measurements against both vendors:

1. **Voice Agent Time to First Audio (TTFA)**: 18 fresh calls per vendor per region (2 warmup + 16 measured = 2 passes over `k01`–`k08` from `shared/questions.yaml`), interleaved in alternating vendor order. Both vendors used the exact same models (`deepgram/flux-general-en` STT, `openai/gpt-6-luna` LLM at temperature 0 / max tokens 256 / reasoning effort none, `inworld/inworld-tts-2-flash` voice `Ashley` TTS) and the exact same prompt and Kitebase fact sheet.
2. **RTC Media Latency (audio & video)**: same-host `sender` → Cloud SFU → `receiver` in each region (zero clock skew) for both **Opus audio** and **640×360 VP8 @ 30 fps video** (40 probes per media type per vendor per region: 5 warmup + 35 measured).

## Results

### Voice Agent Time to First Audio (TTFA)

Measured calls only (warmup left out). `TTFA` runs from the end of the caller's spoken audio (`t_speech_end`, last non-silent 20 ms Opus frame sent) to the first audible agent frame received by the client (`t_first_audio`, 2 consecutive 20 ms frames with PCM RMS ≥ 450). `Total` runs from `t_speech_end` to the end of the agent's spoken reply. `Setup` is measured separately (session/room creation, dispatch, WebRTC join, and remote track subscription before audio starts).

| Region | Vendor | Measured | Errors | Answer check | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 | Max gap p95 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | **Stream** | 16 | 0 | 16/16 | **1538 ms** | **1661 ms** | 3138 ms | **6118 ms** | **568 ms** | 800 ms |
| us-east4 | LiveKit | 16 | 0 | 16/16 | 1739 ms | 1800 ms | **2339 ms** | 6595 ms | 627 ms | **639 ms** |
| us-west2 | **Stream** | 16 | 0 | 16/16 | **1400 ms** | **1411 ms** | **1819 ms** | **6119 ms** | **1036 ms** | 820 ms |
| us-west2 | LiveKit | 16 | 0 | 16/16 | 1855 ms | 1912 ms | 2395 ms | 6856 ms | 1081 ms | **582 ms** |
| europe-west4 | **Stream** | 16 | 0 | 16/16 | **1519 ms** | 2276 ms | 4598 ms | 6959 ms | **1060 ms** | 761 ms |
| europe-west4 | LiveKit | 16 | 0 | 16/16 | 1838 ms | **1959 ms** | **2454 ms** | **6619 ms** | 1109 ms | **600 ms** |

Key takeaways:

- **Stream Agents beat LiveKit on Voice Agent TTFA p50 in all three regions by 201–455 ms:** **`1538 ms` vs `1739 ms`** in `us-east4`, **`1400 ms` vs `1855 ms`** in `us-west2` (with `1819 ms` p95 vs `2395 ms`), and **`1519 ms` vs `1838 ms`** in `europe-west4` (LiveKit kept tighter p95 tails in `us-east4` and `europe-west4`).
- **Stream beat LiveKit on Voice Agent Setup p50 in all three regions:** **`568 ms` vs `627 ms`** (`us-east4`), **`1036 ms` vs `1081 ms`** (`us-west2`), and **`1060 ms` vs `1109 ms`** (`europe-west4`).
- **Reliability & accuracy:** 0 errors, 0 dropped frames, and **96/96 (100%)** factual answer checks passed across both vendors and all three regions.

### RTC Media Latency (Sender → Cloud SFU → Receiver, same region)

Both peers run inside the same `voicebench` process on each regional client VM, eliminating clock skew. `RTT` is measured from the exact RTP packet transmission timestamp (`onSend` / `onFlip`) to when the receiver decodes the audio energy spike (Opus) or VP8 keyframe luma flip (`avgY` dark=20 ↔ bright=235). `Est. 1-way avg` is `RTT avg / 2`.

| Region | Media | Vendor | Probes | Errors | RTT avg | RTT p50 | RTT p95 | Est. 1-way avg | Join | Subscribe | ICE RTT |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | audio | **Stream** | 35 | 0 | **2.1 ms** | **2.1 ms** | **2.3 ms** | **1.0 ms** | **243 ms** | **57 ms** | 1.4 ms |
| us-east4 | audio | LiveKit | 35 | 0 | 5.0 ms | 5.0 ms | 6.5 ms | 2.5 ms | 624 ms | 108 ms | n/a |
| us-east4 | video | **Stream** | 35 | 0 | **8.2 ms** | **7.3 ms** | **11.3 ms** | **4.1 ms** | **243 ms** | **57 ms** | 1.4 ms |
| us-east4 | video | LiveKit | 35 | 0 | 9.4 ms | 9.4 ms | 12.7 ms | 4.7 ms | 624 ms | 108 ms | n/a |
| us-west2 | audio | **Stream** | 35 | 0 | **9.6 ms** | **9.6 ms** | **9.9 ms** | **4.8 ms** | **498 ms** | **71 ms** | 8.9 ms |
| us-west2 | audio | LiveKit | 35 | 0 | 11.9 ms | 12.0 ms | 13.1 ms | 5.9 ms | 1096 ms | 131 ms | n/a |
| us-west2 | video | **Stream** | 35 | 0 | **15.7 ms** | **16.1 ms** | **16.4 ms** | **7.9 ms** | **498 ms** | **71 ms** | 8.9 ms |
| us-west2 | video | LiveKit | 35 | 0 | 17.0 ms | 17.1 ms | 18.4 ms | 8.5 ms | 1096 ms | 131 ms | n/a |
| europe-west4 | audio | **Stream** | 35 | 0 | **10.3 ms** | **10.2 ms** | **10.7 ms** | **5.1 ms** | **880 ms** | **69 ms** | 10.1 ms |
| europe-west4 | audio | LiveKit | 35 | 0 | 11.3 ms | 11.3 ms | 12.6 ms | 5.7 ms | 911 ms | 133 ms | n/a |
| europe-west4 | video | **LiveKit** | 35 | 0 | **17.2 ms** | **17.1 ms** | **19.9 ms** | **8.6 ms** | 911 ms | 133 ms | n/a |
| europe-west4 | video | Stream | 35 | 0 | 17.7 ms | 17.4 ms | 20.0 ms | 8.8 ms | **880 ms** | **69 ms** | 10.0 ms |

Key takeaways:

- **Audio RTC:** Stream Video Edge beat LiveKit Cloud in **all three regions** — **`2.1 ms` vs `5.0 ms`** RTT in `us-east4` (`1.0 ms` vs `2.5 ms` est. 1-way), **`9.6 ms` vs `11.9 ms`** in `us-west2`, and **`10.3 ms` vs `11.3 ms`** in `europe-west4` — with tighter p95 jitter in every region.
- **Video RTC (640×360 VP8 @ 30 fps):** Stream beat LiveKit in `us-east4` (**`8.2 ms` vs `9.4 ms`**) and `us-west2` (**`15.7 ms` vs `17.0 ms`**), and was within `0.5 ms` in `europe-west4` (`17.7 ms` vs `17.2 ms`).
- **RTC Join + Subscribe (FastJoin):** Stream beat LiveKit in all three regions — **`300 ms` vs `732 ms`** (`us-east4`, **59% faster**), **`569 ms` vs `1227 ms`** (`us-west2`, **54% faster**), and **`949 ms` vs `1044 ms`** (`europe-west4`, **9% faster**).

## Failures

- **Errors: none.** 0 errors and 0 timeouts across all 96 measured voice calls (plus 12 warmup) and all 420 measured RTC probes (plus 60 warmup).

## Setup

| | |
| --- | --- |
| Server | GCP `c3d-standard-8` (`us-east4-a`, Northern Virginia), 8 vCPU / 32 GB (AMD EPYC Genoa), Ubuntu 24.04.5 LTS, dedicated `voicebench-server` VPC (deleted after the run) |
| Clients | GCP `e2-small`, Debian 12, in `us-east4-a`, `us-west2-a`, and `europe-west4-a`, on dedicated `voicebench-clients` VPC with SSH only through IAP (deleted after the run) |
| Models | Deepgram `flux-general-en`, OpenAI `gpt-6-luna` (temp `0`, max tokens `256`, effort `none`), Inworld `inworld-tts-2-flash` (`Ashley`) |
| Stream | router from [Agents](https://github.com/GetStream/Agents) `f6ffe36cfedd0ad7605ae70166e26459ea2b5315`, Docker, Postgres 19, Redis 7; FastJoin enabled in `getstream-go-webrtc`, Stream Video Cloud SFU |
| LiveKit | `livekit-agents[openai,deepgram,inworld]==1.7.0`, Python 3.12, LiveKit Cloud (`US East B`), Go client `livekit/server-sdk-go/v2` `v2.9.0` |
| Times (UTC) | `us-east4` 22:49:21–22:57:54, `us-west2` 23:00:26–23:09:24, `europe-west4` 23:11:58–23:21:42 |

Commands, from `voice-latency/`:

```bash
infra/gcp-server-create.sh
VA_COMMIT=f6ffe36cfedd0ad7605ae70166e26459ea2b5315 infra/setup-server.sh
infra/gcp-clients-create.sh
REPORT_DATE=2026-12-21-us-east4 infra/run-bench.sh
infra/gcp-delete.sh
infra/gcp-server-delete.sh
```

## Raw results

- `voice-us-east4.jsonl`, `voice-us-west2.jsonl`, `voice-europe-west4.jsonl`: one line per voice call, with timings, transcript, and answer check.
- `rtc-us-east4.jsonl`, `rtc-us-west2.jsonl`, `rtc-europe-west4.jsonl`: one line per RTC audio/video run, with every probe's RTT and join/subscribe timings.
- `run-<region>.log`: client stdout/stderr logs.
- `tables.md`: generated by `voicebench report --dir reports/2026-12-21-us-east4`.
