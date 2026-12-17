# Stream RTC audio and FastJoin — 2026-12-15

FastJoin reduced median time until both tracks were available by **36–55% versus forced legacy on the same SDK**, and by **61–65% versus the previous benchmark build**. FastJoin was ready first in all 27 matched trials. Once connected, audio RTT showed no consistent improvement.

## Connection setup

Nine fresh sender/receiver pairs per build per region. All 81 pairs connected. The SDK reported `fast` for all 54 FastJoin peers and `legacy` for all 54 forced-legacy peers. No FastJoin fallbacks.

| Region | Previous build | Current SDK, legacy | Current SDK, fast | Reduction vs legacy | Reduction vs previous |
| --- | ---: | ---: | ---: | ---: | ---: |
| us-east4 | 738 ms | 419 ms | 267 ms | 36.2% | 63.8% |
| us-west2 | 1,564 ms | 1,224 ms | 551 ms | 54.9% | 64.7% |
| europe-west4 | 1,680 ms | 1,376 ms | 648 ms | 52.9% | 61.4% |

These are medians of each pair's `join_ms + subscribe_ms`, computed before rounding. Join covers sequential sender and receiver setup. Subscribe is the remaining wait for **both audio and video**, not an audio-only timer. The benchmark does not measure voice-agent time to first audio here.

| Region | Join p50, legacy → fast | Remaining wait p50, legacy → fast |
| --- | ---: | ---: |
| us-east4 | 251 → 224 ms | 168 → 43 ms |
| us-west2 | 1,050 → 507 ms | 170 → 55 ms |
| europe-west4 | 1,201 → 567 ms | 172 → 58 ms |

The previous build also differs in how it publishes and subscribes to tracks. The forced-legacy control is the closer comparison for the effect of the join flow itself.

## Audio RTT

One full RTC session per build and region: 40 Opus pulses, first five excluded. All 315 measured audio pulses succeeded, including 105 with FastJoin. The standard RTC command also ran video probes.

| Region | Dec 11 avg | Previous build today avg | Current legacy avg | FastJoin avg | FastJoin p50 | FastJoin p95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | 3.2 ms | 3.4 ms | 2.3 ms | 2.9 ms | 2.7 ms | 4.0 ms |
| us-west2 | 9.5 ms | 8.7 ms | 9.2 ms | 9.2 ms | 9.2 ms | 9.7 ms |
| europe-west4 | 11.0 ms | 11.2 ms | 11.2 ms | 10.5 ms | 10.2 ms | 12.8 ms |

Average RTT fell slightly versus [December 11](../2026-12-11-us-east4-stream/tables.md), but the same-day comparisons are mixed. The 35 pulses share one connection, and SFU selection varied in US East and Europe. Small differences cannot be attributed to the join flow.

## Method and data

- GCP `e2-small`, Debian 12, one client per zone (`us-east4-a`, `us-west2-a`, `europe-west4-a`), 15:24–15:27 UTC. Both peers in each pair ran on the same VM against Stream's cloud SFU.
- [FastJoin](tables.md): benchmark `99d8610`, `getstream-go-webrtc` `851412bbb532`. A temporary Go build overlay logged the two `Call.JoinFlow()` values after both setup timers stopped.
- [Forced legacy](controls/legacy/tables.md): same build and logging, changing only `WithJoinFlow(rtc.JoinFlowFast)` to `WithJoinFlow(rtc.JoinFlowLegacy)`.
- [Previous build](controls/baseline/tables.md): benchmark `4d8e57a`, `getstream-go-webrtc` `e1adb0e63b09`, rebuilt and rerun on the same VMs. All three builds used Go 1.27.5, Linux amd64, CGO disabled. Agents `a310684db` was checked out but the peer-to-peer-via-SFU test does not run a router.
- Each region ran `voicebench rtc -config config.yaml -only stream -region <region>` for each build, then eight more rounds with `-probes 1` for setup only. Build order rotated each round: fast/previous/legacy, legacy/fast/previous, previous/legacy/fast.
- [Join records](joins.jsonl) contain one row per independent pair. `baseline` means the previous build. `timestamp` is the first probe timestamp. The `rtc-*.jsonl` files and generated tables contain only trial 0; their Join and Subscribe columns describe that single session, not the nine-trial medians.
