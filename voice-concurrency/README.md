# Voice concurrency

How many mocked voice agents Stream Agents holds on one n4a-standard-4 GKE node, measured with Vision-Agents' `performance_benchmark/` at a pinned commit. `run.sh` runs the ramps; reports are in `reports/`.

- [2026-12-03, single node](reports/2026-12-03-single-node/REPORT.md): no valid ceiling yet. Ramp 1 held 256; ramp 2 held 0 because of a stuck-speaking router defect.
