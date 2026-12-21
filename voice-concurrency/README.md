# Voice concurrency

How many mocked voice agents Stream Agents holds on one n4a-standard-4 GKE node, measured with Vision-Agents' `performance_benchmark/` at a pinned commit. `run.sh` runs the ramps; reports are in `reports/`.

- [2026-12-21, single node](reports/2026-12-21-single-node/REPORT.md): validated lower-of-two ceiling of **128 agents** (`$0.020` / 1k voice-min router node) on `accelerate:v0.1.47`. Ramp 1 held **256** cleanly on a fresh pod (`2432/2432` answered, `1600/2080 ms` p50/p95, `$0.010` / 1k voice-min); Ramp 2 held **128** at flat `1480/1520 ms` (`1.69` CPU).
- [2026-12-17, single node](reports/2026-12-17-single-node/REPORT.md): validated lower-of-two ceiling of **128 agents** (`$0.020` / 1k voice-min router node). Ramp 1 held **256** cleanly on a fresh pod (`$0.010` / 1k voice-min); Ramp 2 held **128** due to elevated residual router CPU/RAM after Ramp 1's 512-agent overload.
- [2026-12-03, single node](reports/2026-12-03-single-node/REPORT.md): no valid ceiling yet. Ramp 1 held 256; ramp 2 held 0 because of a stuck-speaking router defect.
