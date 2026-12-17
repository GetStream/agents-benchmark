# Voice concurrency on one node, 2026-12-17

How many mocked voice agents one router pod holds on one `n4a-standard-4` GKE node (3.92 CPU allocatable, ~$112/month on demand).

**Validated lower-of-two ceiling: 128 agents (256 on a fresh router pod).** Ramp 1 held **256 agents** cleanly (`256/256` joined, `2371/2382` answered, reply p50 `1660 ms`, p95 `2380 ms`, `0.0%` broken audio) and saturated at 512. Ramp 2 (run 60 s later without restarting the router pod) held **128 agents** (`128/128` joined, `1204/1204` answered) and broke at 256 (`577/5503` unanswered) because residual CPU (`~0.59` idle baseline vs `0.07–0.10` in Ramp 1) and memory (`~835 Mi` vs `277 Mi`) remained elevated after Ramp 1's 512-agent overload. The December 3 stuck-speaking bug at 1 agent did not recur in either ramp (`10/10` answered at 1 agent in both ramps).

## What ran

- **Router image:** `us-east1-docker.pkg.dev/stream-gcp-2026-v2/stream-services/accelerate:v0.1.36@sha256:40621646320d192512778559101cf54a633b48f6d99c625503b1c268fa9efddb`.
- **Target:** `https://accelerate-benchmark.gcp.stream-io-api.com`, GKE cluster `us-east1-acceleration`, namespace `accelerate-benchmark`, 1 router pod on an `n4a-standard-4` node (3.92 CPU allocatable) + 1 gateway pod.
- **Models:** `mock/mock-stt`, `mock/mock-tts`, `mock/mock-llm`.
- **Harness:** `perfbench` from `Vision-Agents` (`0dbe921b49e8f921f1202c09fe25e562870f9e0f`) on a dedicated `perfbench` pod, stepping `1, 2, 4, 8, 16, 32, 64, 128, 256, 512` with `hold=120s` and `join-rate=20/s`, patched with `joinWithin` and 15 s teardown timeouts on `session.Close` / `media.Close` so saturated 512-agent steps exit cleanly without wedging.
- **Concurrency cap note:** Router builds after Dec 10 enforce a default `limits.max_concurrent = 100` on stored agent configs (`0` = unlimited). An initial pre-run hit `429 maximum concurrent sessions reached` at step 128 (`100/128` joined); the stored `perfbench` agent config was patched to `limits.max_concurrent: 0` before Ramp 1 and Ramp 2.

## Ramp 1: held 256

From [`run1.md`](run1.md) and [`run1.report.json`](run1.report.json), started `2026-12-17T17:26:27Z`:

| agents | joined | answered | reply p50 | reply p95 | reply p99 | gap p95 | audio snr p50/min | audio broken | session p95 | router cpu | router mem | host cpu |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1/1 | 10/10 | 1500ms | 1500ms | 1500ms | 41ms | 36/36 dB | 0.0% | 389ms | 0.07 | 277Mi | 1% |
| 16 | 16/16 | 160/160 | 1480ms | 1500ms | 1500ms | 41ms | 36/35 dB | 0.0% | 490ms | 0.38 | 334Mi | 5% |
| 64 | 64/64 | 640/640 | 1480ms | 1500ms | 1500ms | 40ms | 36/35 dB | 0.0% | 319ms | 0.96 | 540Mi | 18% |
| 128 | 128/128 | 1280/1280 | 1480ms | 1500ms | 1520ms | 46ms | 36/35 dB | 0.0% | 315ms | 1.55 | 833Mi | 37% |
| **256** | **256/256** | **2371/2382** | **1660ms** | **2380ms** | **3020ms** | **400ms** | **36/35 dB** | **0.0%** | **1670ms** | **3.32** | **880Mi** | **73%** |
| 512 | 279/512 | 5034/6289 | 880ms | 4820ms | 5780ms | 660ms | 36/34 dB | 0.1% | 18818ms | 3.40 | 1326Mi | 72% |

Up to 128 agents, reply latency stayed completely flat at `1480–1500 ms` p50/p95 — ~260 ms faster than the December 3 run (`1740–1760 ms`). At 256 agents, all 256 joined with 0.0% broken audio (`3` dropouts across `2371` replies) and router CPU reached `3.32` of `3.92` allocatable. At 512 agents, `233/512` conversations failed `session.create` as the router pod saturated (`3.40` CPU, `1326 Mi` RAM).

## Ramp 2: held 128 (post-overload residual load)

From [`run2.md`](run2.md) and [`run2.report.json`](run2.report.json), started `2026-12-17T17:49:57Z` (60 s after Ramp 1 ended, same router pod):

| agents | joined | answered | reply p50 | reply p95 | reply p99 | gap p95 | audio snr p50/min | audio broken | session p95 | router cpu | router mem | host cpu |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1/1 | 10/10 | 1500ms | 1599ms | 1599ms | 60ms | 36/36 dB | 0.0% | 354ms | 3.70 | 991Mi | 1% |
| 2 | 2/2 | 20/20 | 1480ms | 1499ms | 1500ms | 41ms | 36/36 dB | 0.0% | 577ms | 0.66 | 845Mi | 1% |
| 16 | 16/16 | 160/160 | 1480ms | 1500ms | 1501ms | 41ms | 36/36 dB | 0.0% | 594ms | 0.84 | 838Mi | 5% |
| 32 | 32/32 | 320/320 | 1480ms | 1519ms | 1521ms | 61ms | 36/36 dB | 0.0% | 420ms | 1.28 | 840Mi | 9% |
| 64 | 64/64 | 632/632 | 1620ms | 2400ms | 3318ms | 141ms | 36/36 dB | 0.0% | 2940ms | 3.58 | 854Mi | 18% |
| **128** | **128/128** | **1204/1204** | **1680ms** | **2740ms** | **3500ms** | **420ms** | **36/35 dB** | **0.0%** | **6543ms** | **3.55** | **910Mi** | **36%** |
| 256 | 256/256 | 4926/5503 | 500ms | 4600ms | 5720ms | 661ms | 36/34 dB | 0.0% | 24709ms | 3.48 | 1120Mi | 65% |

**Post-overload recovery observation:** After Ramp 1's 512-agent saturation and a 60 s cooldown, the router pod did not return to its clean idle footprint — at `2–16` agents it held `0.59–0.84` CPU and `~835–845 Mi` RAM (vs `0.10–0.38` CPU and `277–334 Mi` RAM in Ramp 1), hitting CPU saturation (`3.58`) by 64 agents and dropping `577/5503` turns at 256 agents. Under the lower-of-two rule, the validated single-node ceiling is **128 agents** (while a fresh router pod consistently holds **256 agents**).

## Cost

On-demand GCP `us-east1` pricing for the `n4a-standard-4` node is `$0.154/h` (~`$112/month`); shared state (`CloudSQL db-custom-1-3840` at `$0.0908/h` + `Memorystore Valkey SHARED_CORE_NANO` at `$0.0359/h`) adds `$0.1267/h`.

| Scenario | Agents held | Router node only (per 1k voice-min) | Including CloudSQL + Valkey (per 1k voice-min) |
| --- | ---: | ---: | ---: |
| **Validated lower-of-two ceiling** | **128** | **$0.020** | **$0.036** |
| Fresh router pod (Ramp 1) | 256 | $0.010 | $0.018 |

## Afterwards

The `perfbench` namespace was deleted and both `chat-accelerate-benchmark` and `chat-accelerate-benchmark-gateway` deployments in `accelerate-benchmark` were scaled back to `0/0` replicas.
