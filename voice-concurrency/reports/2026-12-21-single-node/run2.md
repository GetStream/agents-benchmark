# Voice agent load: 2026-12-21-single-node-r2

Target https://accelerate-benchmark.gcp.stream-io-api.com, mock/mock-stt / mock/mock-tts / mock/mock-llm, 120s a step, 2026-12-21T22:57:44Z.

**Held 128 agents.** At the step above, a reply took 4520ms at p95, past the 3000ms a conversation survives.

| agents | joined | answered | reply p50 | reply p95 | reply p99 | gap p95 | audio snr p50/min | audio broken | session p95 | router cpu | router mem | host cpu |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1/1 | 10/10 | 1480ms | 1500ms | 1500ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 289ms | 0.21 | 795Mi | 0% |
| 2 | 2/2 | 20/20 | 1499ms | 1500ms | 1520ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 608ms | 0.22 | 776Mi | 1% |
| 4 | 4/4 | 40/40 | 1480ms | 1500ms | 1501ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 359ms | 0.24 | 777Mi | 1% |
| 8 | 8/8 | 80/80 | 1480ms | 1500ms | 1519ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 362ms | 0.29 | 764Mi | 2% |
| 16 | 16/16 | 160/160 | 1480ms | 1500ms | 1501ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 635ms | 0.37 | 776Mi | 4% |
| 32 | 32/32 | 320/320 | 1520ms | 1540ms | 1540ms | 60ms | 36/34 dB | 0.0% (0 glitches, 0 dropouts) | 405ms | 0.53 | 802Mi | 6% |
| 64 | 64/64 | 640/640 | 1480ms | 1499ms | 1500ms | 41ms | 36/35 dB | 0.0% (0 glitches, 0 dropouts) | 290ms | 0.86 | 847Mi | 12% |
| 128 | 128/128 | 1280/1280 | 1480ms | 1520ms | 1540ms | 80ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 401ms | 1.69 | 847Mi | 23% |
| 256 | 256/256 | 4899/5018 | 259ms | 4520ms | 5620ms | 680ms | 35/32 dB | 0.0% (0 glitches, 2 dropouts) | 16317ms | 3.44 | 1010Mi | 40% |

## 256 agents

- broke: a reply took 4520ms at p95, past the 3000ms a conversation survives
