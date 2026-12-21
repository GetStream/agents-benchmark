# Voice agent load: 2026-12-21-single-node-r1

Target https://accelerate-benchmark.gcp.stream-io-api.com, mock/mock-stt / mock/mock-tts / mock/mock-llm, 120s a step, 2026-12-21T22:33:08Z.

**Held 256 agents.** At the step above, 169 of 512 conversations never got the agent onto the call.

| agents | joined | answered | reply p50 | reply p95 | reply p99 | gap p95 | audio snr p50/min | audio broken | session p95 | router cpu | router mem | host cpu |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1/1 | 10/10 | 1500ms | 1501ms | 1501ms | 40ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 380ms | 0.03 | 87Mi | 0% |
| 2 | 2/2 | 20/20 | 1480ms | 1500ms | 1500ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 559ms | 0.05 | 95Mi | 1% |
| 4 | 4/4 | 40/40 | 1499ms | 1501ms | 1501ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 494ms | 0.08 | 109Mi | 1% |
| 8 | 8/8 | 80/80 | 1480ms | 1500ms | 1501ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 355ms | 0.12 | 135Mi | 2% |
| 16 | 16/16 | 160/160 | 1480ms | 1500ms | 1501ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 506ms | 0.23 | 178Mi | 4% |
| 32 | 32/32 | 320/320 | 1480ms | 1500ms | 1500ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 388ms | 0.38 | 266Mi | 7% |
| 64 | 64/64 | 640/640 | 1480ms | 1500ms | 1500ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 291ms | 0.67 | 431Mi | 12% |
| 128 | 128/128 | 1280/1280 | 1520ms | 1540ms | 1560ms | 52ms | 36/34 dB | 0.0% (0 glitches, 0 dropouts) | 297ms | 1.30 | 755Mi | 22% |
| 256 | 256/256 | 2432/2432 | 1600ms | 2080ms | 2720ms | 380ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 7497ms | 3.15 | 852Mi | 41% |
| 512 | 343/512 | 5232/7216 | 940ms | 4900ms | 5820ms | 660ms | 36/34 dB | 0.0% (0 glitches, 0 dropouts) | 27134ms | 3.45 | 1286Mi | 46% |

## 512 agents

- broke: 169 of 512 conversations never got the agent onto the call
- agent.track: 5
- session.create: 164
