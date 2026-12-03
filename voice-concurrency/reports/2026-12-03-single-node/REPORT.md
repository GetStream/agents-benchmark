# Voice concurrency on one node, 2026-12-03

How many mocked voice agents one router pod holds on one n4a-standard-4 node.

**There is no valid ceiling yet.** Ramp 1 held 256 agents. Ramp 2 held 0, because of a
router defect: after a dropped reply, one agent stayed "speaking" forever. The lower of the two
ramps is 0, and that number measures the defect, not capacity. A ceiling needs that defect fixed
and two new ramps.

## What ran

- Vision-Agents `f1bfd34baaee35736abb9b8575000fe6239e80b9` (main, 2026-12-03, includes
  #2981 `4e5af879` and #2990 `6a719f14`). The router binary is sha `bdd52b3eb116`, deployed with
  `rocky fastdeploy --service accelerate-benchmark --router-source <worktree at f1bfd34>`.
- Target `https://accelerate-benchmark.gcp.stream-io-api.com`, cluster `us-east1-acceleration`,
  Helm release `chat-accelerate-benchmark` (rev 18 for the runs).
- Models are `mock/mock-stt`, `mock/mock-tts` and `mock/mock-llm`. The router log shows
  `llm=mock/mock-llm tts=mock/mock-tts sts=""` for every session, so none of them used the
  `sts-fast` default from #2216.
- Stream app `1736514`, key `zzap9jd2u798`, read from this repository's `.env`. The
  benchmark's `STREAM_API_KEY`/`STREAM_API_SECRET` bundle secrets point at it.

### Setup

Changes to `chat/infra/shards/us-east1-acceleration/accelerate-benchmark.yaml` for the runs:

| value | normally | for the runs |
|---|---|---|
| `autoscaling` min/max | 2/2 | 1/1 |
| router `resources.requests.cpu` | `500m` | `"3"`, so nothing else fits on the node |
| `stream.appID` | `1728173` | `1736514` |

- **Router:** one pod, alone on the n4a-standard-4 node `gke-…-d559ff64-flwx` (3.92 CPU
  allocatable) with only daemonsets beside it. It has no CPU limit, and a 3Gi memory limit.
- **Callers:** the perfbench pod from `performance_benchmark/cluster/perfbench.yaml` (14 CPU
  request) on its own e2-standard-16 node, which isn't counted in the cost.
- **Gateways:** the two `chat-accelerate-benchmark-gateway` pods (100m request) ran on other
  n4a nodes and are not counted either. One sample during the 512 step read 70m and 1m.

### Commands

These two ramps ran by hand, in a worktree of Vision-Agents at f1bfd34 after `cluster/setup.sh`:

```bash
performance_benchmark/cluster/run.sh single-node-r1 1 512 120s
performance_benchmark/cluster/run.sh single-node-r2 1 512 120s
```

`voice-concurrency/run.sh 2026-12-03-single-node 2 1 512 120s` does the same thing, in this
order, and copies the reports here.

`cluster/run.sh` runs `perfbench -target benchmark -factor 2 -join-rate 20` and holds each
step for 120s. The join rate stayed at the default 20/s: the Chat limits that were hit are on
messages, not on joins (see below), so a lower join rate would not have changed them.

## Ramp 1: held 256

From [`run1.md`](run1.md) and [`run1.report.json`](run1.report.json), started 21:53:41Z:

| agents | joined | answered | reply p50 | reply p95 | reply p99 | gap p95 | broken audio | session p95 | router CPU | router mem | host CPU |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1/1 | 10/10 | 1759ms | 1760ms | 1760ms | 41ms | 0.0% | 511ms | 0.05 | 112Mi | 0% |
| 16 | 16/16 | 160/160 | 1740ms | 1760ms | 1760ms | 41ms | 0.0% | 671ms | 0.32 | 191Mi | 4% |
| 64 | 64/64 | 640/640 | 1739ms | 1741ms | 1760ms | 41ms | 0.0% | 411ms | 0.84 | 402Mi | 12% |
| 128 | 128/128 | 1280/1280 | 1740ms | 1740ms | 1760ms | 43ms | 0.0% | 399ms | 1.46 | 636Mi | 23% |
| **256** | 256/256 | 2553/2553 | **1760ms** | **1860ms** | 1920ms | **220ms** | 0.0% | 573ms | **2.61** | 829Mi | 44% |
| 512 | 377/512 | 5556/7857 | 1060ms | 4420ms | 5600ms | 620ms | 0.0% | 23012ms | 3.46 | 993Mi | 57% |

The steps at 2, 4, 8 and 32 agents look like their neighbours (see `run1.md`). Audio SNR was
36 dB at the median in every step.

The mock's reply time is mostly the mock pipeline itself: STT cadence, a 250ms mock LLM, and the
TTS time to first byte. Up to 128 agents it stays flat at 1740ms. At 256, p95 rises by 100ms and
the gap p95 by 180ms, the first sign of strain.

**What broke first, at 512:** 135 of 512 conversations never got the agent onto the call. 122
of them failed at `session.create`, where the gateway answered 500 "the acceleration router is
unavailable" after `dial tcp …: i/o timeout` and `context canceled` reaching the router. The
other 13 got no agent audio track. Two resources were saturated:

- the router pod at 3.46 CPU, 88% of the node's 3.92 allocatable;
- the CloudSQL instance (1 vCPU) at 100% CPU. It had reached 94% by the end of the 256 step.
  The router logged `store: record call events: context deadline exceeded` (67 times) and LLM
  `hedged` deadlines (38 times).

The caller host peaked at 57%, well below saturation, so these numbers are not limited by the
harness. No pod restarted.

| CloudSQL CPU | 1–32 agents | 64 | 128 | 256 | 512 |
|---|---|---|---|---|---|
| per-minute samples | 13–23% | 25–37% | 40–56% | 56–94% | 100% |

## Ramp 2: held 0, a router defect

From [`run2.md`](run2.md) and [`run2.report.json`](run2.report.json), started 22:20:31Z, about
four minutes after ramp 1 (`run.sh` drains and waits 60s first). With 1 agent, 1 of 14 turns
was answered, so the ramp stopped there.

This was not infra noise. The router log for that one session shows:

1. 22:20:44: the first reply plays in full.
2. 22:20:48.176: the caller speaks again over the next reply, before any of it is heard.
   `dropUnheard` drops it: `dropped a reply the caller said more over before hearing any of
   it … sent_to_voice=true`, with `text_to_tts_ms=183` and no audio.
3. That synthesis (`turn-1796336447585160826`) is never completed. Its only
   `speech synthesis timing` line comes at 22:22:36, when the session closes, with
   `success=false error_code=closed`.
4. Meanwhile, the agent counts that synthesis as speech in flight, so it thinks it is still
   talking. Every later caller turn is ruled `queue` ("a brief acknowledgement or unrelated
   speech, so the agent finishes what it was saying"), and nothing more is said.

This is the class of bug #2981 fixed: the mock TTS's `Interrupt` dropped utterances still
waiting for their final piece without reporting them finished. Here the reply had already
reached the voice when the router dropped it, and nothing completed it. Ramp 1 never hit
this, so it depends on timing. It needs a fix in the router or the mock TTS before
a rerun. It could also affect a real streaming voice that never completes an abandoned
utterance, but these runs don't show that.

## Stream Chat limits

App 1736514 has the default limits: 1000/min each for `SendMessage`, `UpdateMessage` and
`UpdateMessagePartial` (also `GetOrCreateChannel` and `Connect` 10000/min, `QueryUsers` 1000/min,
`UpdateUsers` 300/min). The CLI cannot raise them, which takes Stream support.

Router log lines with "Too many requests" during ramp 1, from Cloud Logging:

| step | 429s | `SendMessage` | `UpdateMessagePartial` |
|---|---|---|---|
| 1–32 | 0 | 0 | 0 |
| 64 | 326 | 280 | 46 |
| 128 | 2499 | 2421 | 78 |
| 256 | 7032 | 6708 | 324 |
| 512 | 3334 | 3193 | 141 |

**They did not cap the voice ceiling.** The voice path doesn't wait on Chat, and every turn up
to 256 was answered. The break at 512 came from router and database saturation, not from 429s.
**They did cap the chat side, though.** From 64 agents on, the router could not store some
transcript messages (`could not store a message`) or show replies being written
(`could not show a message being written`). So above 32 agents, the agents held do not come
with their full chat history. With the limits raised, the router and CloudSQL would also do
that Chat work, so a ceiling with full persistence could be lower than 256.

## Cost

The n4a-standard-4 node is $0.154/h on demand in us-east1: 4 vCPU × $0.02646 + 16 GiB ×
$0.00301, from the Cloud Billing catalog. That is about $112 a month.

- **Router node, at ramp 1's 256:** $0.154 ÷ 256 ÷ 60 = **$0.0000100 per voice-minute** (about
  $0.010 per 1000 voice-minutes). This comes from one clean ramp only; it is not the agreed
  lower-of-two ceiling.
- **Separate cost line, shared state** (at the same 256 it adds $0.0000082 per voice-minute):

| what | tier | $/h | $/month |
|---|---|---|---|
| CloudSQL `…-accelerate-benchmark-pg` | db-custom-1-3840, ZONAL, Enterprise, 100 GB PD_SSD | 0.0908 (0.0413 vCPU + 3.75 GiB × 0.007 + 100 GB × 0.17/730) | ~66 |
| Memorystore Valkey `…-accelerate-benchmark-valkey` | SHARED_CORE_NANO, 1 shard, no replica | 0.0359 | ~26 |

At 512 the 1-vCPU database saturated alongside the router. A ceiling above 256 on this node
needs a bigger database too.

## How we got here

- **v0.6.277 failure.** The first try ran the benchmark's deployed v0.6.277 as is. It answered
  0 turns with 1 agent (0/2 at 20s, 0/7 at 60s). The same happened on main before #2981. The
  root cause was the mock TTS's `Interrupt`, which dropped pending non-final utterances without
  `SynthesisComplete`, so the agent stayed "speaking". #2981 (`4e5af879`) fixed it.
- **KMS.** Main refuses a plain KEK. The benchmark's KEK is now wrapped with a KMS key, mirroring
  staging ([GetStream/chat#22559](https://github.com/GetStream/chat/pull/22559), draft; the
  Terraform for it is applied). It wraps the same KEK, and the plain bundle secret is deleted.
- **Database migrations.** The benchmark database predated the migration squash. It went through
  v0.6.370 (before the split), then v0.6.377 (before the squash), then main.
- **Stream app.** The new app's key and secret are bundle secret version 2
  (`bundle_accelerate_us-east1-acceleration-benchmark_STREAM_API_KEY/SECRET`), with no secret in
  this repository.
- **Another user of the release.** Someone else on the same account deployed Helm rev 14 at 11:35
  PST, which put the original values back, and deleted the perfbench pod. That cut off an earlier
  smoke run. Before these ramps, no other perfbench run or deploy was in progress: rev 18 was
  mine and no later revision existed.
- **Smoke run** before the ramps, with 1 agent for 20s: 2/2 answered, reply p50 1719ms, p95 1740ms.

## Afterwards

The release is back as it was: rev 19 with the original values file (HPA 2/2, CPU 500m, appID
1728173), router and gateway at 0 replicas with no pods left, and the perfbench namespace
deleted.

To get a ceiling:

1. Fix the stuck-speaking case in ramp 2.
2. Pin `run.sh` to that commit and fastdeploy it.
3. Run both ramps again. The ramp doubles, so a separate ramp from 384 (`run.sh <name> 2 384 384`)
   would narrow the ceiling between 256 and 512.
4. Consider raising the app's Chat limits, so that persistence is part of what is measured.
