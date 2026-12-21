# Voice concurrency on one node, 2026-12-21

How many mocked voice agents one router pod holds on one `n4a-standard-4` GKE node (3.92 CPU allocatable, ~$112/month on demand).

**Validated lower-of-two ceiling: 128 agents (256 on a fresh router pod).** Ramp 1 held **256 agents** cleanly (`256/256` joined, `2432/2432` answered — 100%, reply p50 `1600 ms`, p95 `2080 ms`, `0.0%` broken audio with `0` glitches and `0` dropouts, router CPU `3.15` of `3.92`) and saturated at 512 (`343/512` joined). Ramp 2 (run 60 s later without restarting the router pod) held **128 agents** with completely flat latency (`128/128` joined, `1280/1280` answered, reply p50 `1480 ms`, p95 `1520 ms`, router CPU `1.69` of `3.92` — dramatically improved from Dec 17's `3.55` CPU / `2740 ms` p95) and broke at 256 on reply p95 (`4520 ms`, past the `3000 ms` threshold; `256/256` joined, `4899/5018` answered).

## What ran

- **Router image:** `us-east1-docker.pkg.dev/stream-gcp-2026-v2/stream-services/accelerate:v0.1.47@sha256:c2df845475879b71a6ac176882d10a0af7b4d801dea64524e7dd9cd225994765` (built from `sha-39babebdda0fc2f91ef8f40532da4ef27c5e7f55`).
- **Target:** `https://accelerate-benchmark.gcp.stream-io-api.com`, GKE cluster `us-east1-acceleration`, namespace `accelerate-benchmark`, 1 router pod on an `n4a-standard-4` node (3.92 CPU allocatable) + 1 gateway pod.
- **Models:** `mock/mock-stt`, `mock/mock-tts`, `mock/mock-llm`.
- **Harness:** `perfbench` from `Agents` (`f6ffe36cfedd0ad7605ae70166e26459ea2b5315`) on a dedicated `perfbench` pod, stepping `1, 2, 4, 8, 16, 32, 64, 128, 256, 512` with `hold=120s` and `join-rate=20/s`, patched with 15 s teardown timeouts on `session.Close` / `media.Close` so saturated 512-agent steps exit cleanly without wedging.
- **Concurrency cap:** `limits.max_concurrent: 0` (unlimited) on the stored `perfbench` agent config.

## Ramp 1: held 256

From [`run1.md`](run1.md) and [`run1.report.json`](run1.report.json), started `2026-12-21T22:33:08Z`:

| agents | joined | answered | reply p50 | reply p95 | reply p99 | gap p95 | audio snr p50/min | audio broken | session p95 | router cpu | router mem | host cpu |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1/1 | 10/10 | 1500ms | 1501ms | 1501ms | 40ms | 36/36 dB | 0.0% | 380ms | 0.03 | 87Mi | 0% |
| 16 | 16/16 | 160/160 | 1480ms | 1500ms | 1501ms | 41ms | 36/36 dB | 0.0% | 506ms | 0.23 | 178Mi | 4% |
| 64 | 64/64 | 640/640 | 1480ms | 1500ms | 1500ms | 41ms | 36/36 dB | 0.0% | 291ms | 0.67 | 431Mi | 12% |
| 128 | 128/128 | 1280/1280 | 1520ms | 1540ms | 1560ms | 52ms | 36/34 dB | 0.0% | 297ms | 1.30 | 755Mi | 22% |
| **256** | **256/256** | **2432/2432** | **1600ms** | **2080ms** | **2720ms** | **380ms** | **36/36 dB** | **0.0%** | **7497ms** | **3.15** | **852Mi** | **41%** |
| 512 | 343/512 | 5232/7216 | 940ms | 4900ms | 5820ms | 660ms | 36/34 dB | 0.0% | 27134ms | 3.45 | 1286Mi | 46% |

Compared with `v0.1.36` (Dec 17), `v0.1.47` cut idle router memory from `277 Mi` to `87 Mi`, dropped CPU at 64/128/256 agents (`0.67`/`1.30`/`3.15` vs `0.96`/`1.55`/`3.32`), and tightened 256-agent reply p50/p95 from `1660/2380 ms` to **`1600/2080 ms`** with `2432/2432` (100%) answered and 0 audio dropouts.

## Ramp 2: held 128 (post-overload recovery)

From [`run2.md`](run2.md) and [`run2.report.json`](run2.report.json), started `2026-12-21T22:57:44Z` (60 s after Ramp 1 ended, same router pod):

| agents | joined | answered | reply p50 | reply p95 | reply p99 | gap p95 | audio snr p50/min | audio broken | session p95 | router cpu | router mem | host cpu |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1/1 | 10/10 | 1480ms | 1500ms | 1500ms | 41ms | 36/36 dB | 0.0% | 289ms | 0.21 | 795Mi | 0% |
| 2 | 2/2 | 20/20 | 1499ms | 1500ms | 1520ms | 41ms | 36/36 dB | 0.0% | 608ms | 0.22 | 776Mi | 1% |
| 16 | 16/16 | 160/160 | 1480ms | 1500ms | 1501ms | 41ms | 36/36 dB | 0.0% | 635ms | 0.37 | 776Mi | 4% |
| 32 | 32/32 | 320/320 | 1520ms | 1540ms | 1540ms | 60ms | 36/34 dB | 0.0% | 405ms | 0.53 | 802Mi | 6% |
| 64 | 64/64 | 640/640 | 1480ms | 1499ms | 1500ms | 41ms | 36/35 dB | 0.0% | 290ms | 0.86 | 847Mi | 12% |
| **128** | **128/128** | **1280/1280** | **1480ms** | **1520ms** | **1540ms** | **80ms** | **36/36 dB** | **0.0%** | **401ms** | **1.69** | **847Mi** | **23%** |
| 256 | 256/256 | 4899/5018 | 259ms | 4520ms | 5620ms | 680ms | 35/32 dB | 0.0% | 16317ms | 3.44 | 1010Mi | 40% |

**Post-overload recovery observation:** After Ramp 1's 512-agent saturation and a 60 s cooldown, residual idle CPU was much lower than on Dec 17 (`0.21` vs `~0.59–0.66`), keeping Ramp 2 completely flat through 128 agents (`1480/1520 ms` p50/p95, `1.69` CPU). Residual memory (`~776–795 Mi`) and the ~0.2 CPU overhead still pushed 256 agents past the 3000 ms p95 threshold (`4520 ms`, `3.44` CPU). Under the lower-of-two rule, the validated single-node ceiling remains **128 agents** (while a fresh router pod holds **256 agents**).

## Cost

On-demand GCP `us-east1` pricing for the `n4a-standard-4` node is `$0.154/h` (~`$112/month`); shared state (`CloudSQL db-custom-1-3840` at `$0.0908/h` + `Memorystore Valkey SHARED_CORE_NANO` at `$0.0359/h`) adds `$0.1267/h`.

| Scenario | Agents held | Router node only (per 1k voice-min) | Including CloudSQL + Valkey (per 1k voice-min) |
| --- | ---: | ---: | ---: |
| **Validated lower-of-two ceiling** | **128** | **$0.020** | **$0.036** |
| Fresh router pod (Ramp 1) | 256 | $0.010 | $0.018 |

## Afterwards

The `perfbench` namespace was deleted and both `chat-accelerate-benchmark` and `chat-accelerate-benchmark-gateway` deployments in `accelerate-benchmark` were scaled back to `0/0` replicas.
