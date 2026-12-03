# Voice agent load: single-node-r1

Target https://accelerate-benchmark.gcp.stream-io-api.com, mock/mock-stt / mock/mock-tts / mock/mock-llm, 120s a step, 2026-12-03T21:53:41Z.

**Held 256 agents.** At the step above, 135 of 512 conversations never got the agent onto the call.

| agents | joined | answered | reply p50 | reply p95 | reply p99 | gap p95 | audio snr p50/min | audio broken | session p95 | router cpu | router mem | host cpu |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1/1 | 10/10 | 1759ms | 1760ms | 1760ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 511ms | 0.05 | 112Mi | 0% |
| 2 | 2/2 | 19/19 | 1740ms | 1740ms | 1740ms | 40ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 822ms | 0.08 | 123Mi | 1% |
| 4 | 4/4 | 40/40 | 1740ms | 1741ms | 1760ms | 41ms | 36/34 dB | 0.0% (0 glitches, 0 dropouts) | 596ms | 0.13 | 134Mi | 1% |
| 8 | 8/8 | 80/80 | 1740ms | 1741ms | 1761ms | 41ms | 36/35 dB | 0.0% (0 glitches, 0 dropouts) | 494ms | 0.19 | 151Mi | 2% |
| 16 | 16/16 | 160/160 | 1740ms | 1760ms | 1760ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 671ms | 0.32 | 191Mi | 4% |
| 32 | 32/32 | 320/320 | 1740ms | 1759ms | 1760ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 476ms | 0.52 | 269Mi | 7% |
| 64 | 64/64 | 640/640 | 1739ms | 1741ms | 1760ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 411ms | 0.84 | 402Mi | 12% |
| 128 | 128/128 | 1280/1280 | 1740ms | 1740ms | 1760ms | 43ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 399ms | 1.46 | 636Mi | 23% |
| 256 | 256/256 | 2553/2553 | 1760ms | 1860ms | 1920ms | 220ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 573ms | 2.61 | 829Mi | 44% |
| 512 | 377/512 | 5556/7857 | 1060ms | 4420ms | 5600ms | 620ms | 36/34 dB | 0.0% (0 glitches, 0 dropouts) | 23012ms | 3.46 | 993Mi | 57% |

## 512 agents

- broke: 135 of 512 conversations never got the agent onto the call
- agent.track: 13
- session.create: 122
