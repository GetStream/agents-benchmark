# Voice agent load: 2026-12-17-single-node-r1

Target https://accelerate-benchmark.gcp.stream-io-api.com, mock/mock-stt / mock/mock-tts / mock/mock-llm, 120s a step, 2026-12-17T17:26:27Z.

**Held 256 agents.** At the step above, 233 of 512 conversations never got the agent onto the call.

| agents | joined | answered | reply p50 | reply p95 | reply p99 | gap p95 | audio snr p50/min | audio broken | session p95 | router cpu | router mem | host cpu |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1/1 | 10/10 | 1500ms | 1500ms | 1500ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 389ms | 0.07 | 277Mi | 1% |
| 2 | 2/2 | 20/20 | 1481ms | 1501ms | 1519ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 513ms | 0.10 | 277Mi | 1% |
| 4 | 4/4 | 40/40 | 1520ms | 1540ms | 1540ms | 41ms | 36/35 dB | 0.0% (0 glitches, 0 dropouts) | 354ms | 0.16 | 281Mi | 2% |
| 8 | 8/8 | 80/80 | 1480ms | 1500ms | 1501ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 562ms | 0.25 | 299Mi | 3% |
| 16 | 16/16 | 160/160 | 1480ms | 1500ms | 1500ms | 41ms | 36/35 dB | 0.0% (0 glitches, 0 dropouts) | 490ms | 0.38 | 334Mi | 5% |
| 32 | 32/32 | 320/320 | 1480ms | 1500ms | 1501ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 364ms | 0.60 | 393Mi | 9% |
| 64 | 64/64 | 640/640 | 1480ms | 1500ms | 1500ms | 40ms | 36/35 dB | 0.0% (0 glitches, 0 dropouts) | 319ms | 0.96 | 540Mi | 18% |
| 128 | 128/128 | 1280/1280 | 1480ms | 1500ms | 1520ms | 46ms | 36/35 dB | 0.0% (0 glitches, 0 dropouts) | 315ms | 1.55 | 833Mi | 37% |
| 256 | 256/256 | 2371/2382 | 1660ms | 2380ms | 3020ms | 400ms | 36/35 dB | 0.0% (0 glitches, 3 dropouts) | 1670ms | 3.32 | 880Mi | 73% |
| 512 | 279/512 | 5034/6289 | 880ms | 4820ms | 5780ms | 660ms | 36/34 dB | 0.1% (0 glitches, 4 dropouts) | 18818ms | 3.40 | 1326Mi | 72% |

## 512 agents

- broke: 233 of 512 conversations never got the agent onto the call
- session.create: 233
