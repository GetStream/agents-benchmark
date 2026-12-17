# Voice latency (Stream only), 2026-12-11 (GCP us-east4)

Stream-only rerun of the voice latency benchmark against `GetStream/Agents` `main` (`a1e122d20053015143277333b8ac4644ec53cc77`) on a fresh GCP `c3d-standard-8` server VM in `us-east4-a` (Northern Virginia) and three GCP `e2-small` client VMs (`us-east4-a`, `us-west2-a`, `europe-west4-a`), compared directly against the [2026-12-08 us-east4 baseline](../2026-12-08-us-east4/REPORT.md) (`773a88ede056ce1c447c7bf6846a1e382a20e3f8`). LiveKit was skipped (`ONLY=stream`).

## Results

### Voice Agent Time to First Audio (TTFA) & Setup (Time to First Join)

18 calls per region (2 warmup + 16 measured, 48 measured calls total). **0 errors, 48/48 (100%) answer checks passed.**

| Region | Run | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 | Setup avg | Setup p95 | Max gap p95 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | 2026-12-08 | 1778 ms | 2053 ms | 4559 ms | 6619 ms | 1175 ms | 1179 ms | 1209 ms | 800 ms |
| us-east4 | **2026-12-11** | **1378 ms** (-400 ms) | **1393 ms** (-660 ms) | **1978 ms** (-2581 ms) | **6239 ms** (-380 ms) | **1163 ms** (-12 ms) | **1176 ms** (-3 ms) | 1307 ms (+98 ms) | **699 ms** (-101 ms) |
| us-west2 | 2026-12-08 | 1638 ms | 1770 ms | 2838 ms | 6380 ms | 1639 ms | 1666 ms | 2037 ms | 720 ms |
| us-west2 | **2026-12-11** | **1598 ms** (-40 ms) | **1604 ms** (-166 ms) | **2198 ms** (-640 ms) | **6018 ms** (-362 ms) | **1627 ms** (-12 ms) | **1631 ms** (-35 ms) | **1701 ms** (-336 ms) | **700 ms** (-20 ms) |
| europe-west4 | 2026-12-08 | 1658 ms | 1830 ms | 2899 ms | 6598 ms | 1667 ms | 1769 ms | 2149 ms | 781 ms |
| europe-west4 | **2026-12-11** | **1500 ms** (-158 ms) | **1594 ms** (-236 ms) | 2919 ms (+20 ms) | **5879 ms** (-719 ms) | **1644 ms** (-23 ms) | **1670 ms** (-99 ms) | **2063 ms** (-86 ms) | **680 ms** (-101 ms) |

### Stream Router Internal Turn Timing (`n=55` turns, warmup + measured)

| Stage | 2026-12-08 p50 / avg / p95 | 2026-12-11 p50 / avg / p95 | Delta (p50 / avg) |
| --- | ---: | ---: | ---: |
| `stt_ms` | 10.9 / 11.2 / 19.6 ms | 9.6 / 10.0 / 18.5 ms | -1.3 / -1.2 ms |
| `cadence_ms` | 350.3 / 304.1 / 380.6 ms | 350.3 / 340.0 / 382.0 ms | 0.0 / +35.9 ms |
| `decision_ms` | 618.8 / 654.0 / 903.8 ms | **571.6 / 568.7 / 795.4 ms** | **-47.2 / -85.3 ms** |
| `model_to_first_text_ms` | 358.9 / 621.2 / 1538.3 ms | **269.6 / 287.6 / 481.1 ms** | **-89.3 / -333.6 ms** |
| `text_to_tts_ms` | 88.2 / 84.1 / 120.1 ms | 86.9 / 75.7 / 115.9 ms | -1.3 / -8.4 ms |
| `tts_to_audio_ms` | 122.6 / 132.7 / 230.9 ms | 119.8 / 130.2 / 195.3 ms | -2.8 / -2.5 ms |
| **`speech_end_to_audible_ms`** | **1601.4 / 1804.6 / 2749.9 ms** | **1395.3 / 1407.3 / 1799.8 ms** | **-206.1 / -397.3 ms** |

Router-side WebRTC call connection timing across 54 voice sessions (`us-east4` router → Stream Video Edge `sfu-oci-us-east-vp3-*`): `signaling_ms` p50 `85.3 ms` (avg `87.9 ms`), `subscribe_ms` p50 `2.2 ms`, `publish_ms` p50 `0.0 ms`, `join_ms` p50 `116.4 ms` (avg `119.4 ms`, p95 `151.0 ms`).

### RTC Media Latency & Join Time (Sender → Cloud SFU → Receiver, same region)

35 measured probes per media type per region (210 measured probes total, 0 errors). `Join` measures sequential sender + receiver `call.Join()` calls; `Subscribe` measures waiting for remote audio + video tracks after join.

| Region | Media | Run | RTT avg | RTT p50 | RTT p95 | Est. 1-way avg | Join | Subscribe | Join+Sub | ICE RTT | SFU Edge IP |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| us-east4 | audio | 2026-12-08 | 3.4 ms | 3.3 ms | 3.9 ms | 1.7 ms | 347 ms | 456 ms | 803 ms | 2.7 ms | `150.136.237.132` |
| us-east4 | audio | **2026-12-11** | **3.2 ms** (-0.2) | **3.1 ms** (-0.2) | 4.1 ms (+0.2) | **1.6 ms** | 367 ms (+20) | 462 ms (+6) | 829 ms (+26) | 2.7 ms | `150.136.237.132` |
| us-east4 | video | 2026-12-08 | 10.5 ms | 10.7 ms | 12.2 ms | 5.2 ms | 347 ms | 456 ms | 803 ms | 2.7 ms | `150.136.237.132` |
| us-east4 | video | **2026-12-11** | **9.0 ms** (-1.5) | **8.0 ms** (-2.7) | **11.4 ms** (-0.8) | **4.5 ms** | 367 ms (+20) | 462 ms (+6) | 829 ms (+26) | 2.7 ms | `150.136.237.132` |
| us-west2 | audio | 2026-12-08 | 8.8 ms | 8.8 ms | 9.0 ms | 4.4 ms | 1067 ms | 423 ms | 1490 ms | 8.5 ms | `147.224.34.187` |
| us-west2 | audio | **2026-12-11** | 9.5 ms (+0.7) | 9.5 ms (+0.7) | 10.2 ms (+1.2) | 4.8 ms | 1619 ms (+552) | **414 ms** (-9) | 2033 ms (+543) | 9.4 ms | `192.18.143.231` |
| us-west2 | video | 2026-12-08 | 13.7 ms | 13.9 ms | 14.8 ms | 6.8 ms | 1067 ms | 423 ms | 1490 ms | 8.8 ms | `147.224.34.187` |
| us-west2 | video | **2026-12-11** | 14.6 ms (+0.9) | 14.6 ms (+0.7) | 15.5 ms (+0.7) | 7.3 ms | 1619 ms (+552) | **414 ms** (-9) | 2033 ms (+543) | 9.4 ms | `192.18.143.231` |
| europe-west4 | audio | 2026-12-08 | 10.4 ms | 10.3 ms | 10.7 ms | 5.2 ms | 1663 ms | 414 ms | 2077 ms | 10.1 ms | `132.145.21.109` |
| europe-west4 | audio | **2026-12-11** | 11.0 ms (+0.6) | 11.0 ms (+0.7) | 11.1 ms (+0.4) | 5.5 ms | **1300 ms** (-363) | 426 ms (+12) | **1726 ms** (-351) | 11.2 ms | `130.162.181.234` |
| europe-west4 | video | 2026-12-08 | 16.9 ms | 16.9 ms | 17.9 ms | 8.5 ms | 1663 ms | 414 ms | 2077 ms | 10.1 ms | `132.145.21.109` |
| europe-west4 | video | **2026-12-11** | **16.0 ms** (-0.9) | **16.0 ms** (-0.9) | **16.4 ms** (-1.5) | **8.0 ms** | **1300 ms** (-363) | 426 ms (+12) | **1726 ms** (-351) | 11.3 ms | `130.162.181.234` |

## Setup

| | |
| --- | --- |
| Server | GCP `c3d-standard-8` (`us-east4-a`), 8 vCPU / 32 GB AMD EPYC Genoa, Ubuntu 24.04 (deleted after run) |
| Clients | GCP `e2-small`, Debian 12, in `us-east4-a`, `us-west2-a`, `europe-west4-a` (deleted after run) |
| Stream Router | [GetStream/Agents](https://github.com/GetStream/Agents) `a1e122d20053015143277333b8ac4644ec53cc77`, Docker, Postgres 19, Redis 7 |
| Models | Deepgram `flux-general-en`, OpenAI `gpt-6-luna` (temp `0`, max tokens `256`, effort `none`), Inworld `inworld-tts-2-flash` (`Ashley`) |
| Mode | `ONLY=stream` |
| Times (UTC) | `us-east4` 19:37:55–19:42:11, `us-west2` 19:44:00–19:48:25, `europe-west4` 19:50:20–19:54:55 |
