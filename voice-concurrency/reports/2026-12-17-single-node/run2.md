# Voice agent load: 2026-12-17-single-node-r2

Target https://accelerate-benchmark.gcp.stream-io-api.com, mock/mock-stt / mock/mock-tts / mock/mock-llm, 120s a step, 2026-12-17T17:49:57Z.

**Held 128 agents.** At the step above, 577 of 5503 turns went unanswered.

| agents | joined | answered | reply p50 | reply p95 | reply p99 | gap p95 | audio snr p50/min | audio broken | session p95 | router cpu | router mem | host cpu |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1/1 | 10/10 | 1500ms | 1599ms | 1599ms | 60ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 354ms | 3.70 | 991Mi | 1% |
| 2 | 2/2 | 20/20 | 1480ms | 1499ms | 1500ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 577ms | 0.66 | 845Mi | 1% |
| 4 | 4/4 | 40/40 | 1480ms | 1500ms | 1500ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 399ms | 0.59 | 836Mi | 2% |
| 8 | 8/8 | 80/80 | 1480ms | 1500ms | 1501ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 447ms | 0.65 | 835Mi | 3% |
| 16 | 16/16 | 160/160 | 1480ms | 1500ms | 1501ms | 41ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 594ms | 0.84 | 838Mi | 5% |
| 32 | 32/32 | 320/320 | 1480ms | 1519ms | 1521ms | 61ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 420ms | 1.28 | 840Mi | 9% |
| 64 | 64/64 | 632/632 | 1620ms | 2400ms | 3318ms | 141ms | 36/36 dB | 0.0% (0 glitches, 0 dropouts) | 2940ms | 3.58 | 854Mi | 18% |
| 128 | 128/128 | 1204/1204 | 1680ms | 2740ms | 3500ms | 420ms | 36/35 dB | 0.0% (0 glitches, 0 dropouts) | 6543ms | 3.55 | 910Mi | 36% |
| 256 | 256/256 | 4926/5503 | 500ms | 4600ms | 5720ms | 661ms | 36/34 dB | 0.0% (0 glitches, 1 dropouts) | 24709ms | 3.48 | 1120Mi | 65% |

## 256 agents

- broke: 577 of 5503 turns went unanswered
