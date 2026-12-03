| Region | Framework | Measured | Errors | Answer check passed | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Session setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| europe-west4 | eve | 45 | 0 | 39/45 | 1779 ms | 2581 ms | 2245 ms | 3340 ms | 72 ms |
| europe-west4 | langchain | 45 | 0 | 42/45 | 1580 ms | 2363 ms | 2106 ms | 3401 ms | 42 ms |
| europe-west4 | stream | 45 | 0 | 31/45 | 1315 ms | 1693 ms | 1769 ms | 2395 ms | 119 ms |
| nebius-vm | model-direct | 45 | 0 | 0/45 | 482 ms | 666 ms | 958 ms | 1285 ms | 0 ms |
| us-west2 | eve | 45 | 0 | 36/45 | 1912 ms | 2519 ms | 2548 ms | 3729 ms | 314 ms |
| us-west2 | langchain | 45 | 0 | 42/45 | 1788 ms | 2550 ms | 2234 ms | 3437 ms | 163 ms |
| us-west2 | stream | 45 | 0 | 30/45 | 1456 ms | 2011 ms | 1848 ms | 2624 ms | 482 ms |

| Region | Port | TCP connect p50 | TCP connect p95 | HTTP GET p50 | Probes |
| --- | --- | ---: | ---: | ---: | ---: |
| europe-west4 | eve | 32.7 ms | 34.7 ms | 33.4 ms | 30 |
| europe-west4 | langchain | 32.4 ms | 33.0 ms | 33.6 ms | 30 |
| europe-west4 | stream | 32.6 ms | 33.4 ms | 33.5 ms | 30 |
| europe-west4 | eve | 32.5 ms | 34.9 ms | 33.1 ms | 30 |
| europe-west4 | langchain | 32.6 ms | 35.6 ms | 34.1 ms | 30 |
| europe-west4 | stream | 32.4 ms | 34.5 ms | 33.7 ms | 30 |
| us-west2 | eve | 153.7 ms | 155.1 ms | 153.8 ms | 30 |
| us-west2 | langchain | 153.8 ms | 154.9 ms | 154.9 ms | 30 |
| us-west2 | stream | 153.7 ms | 154.8 ms | 155.2 ms | 30 |
| us-west2 | eve | 153.8 ms | 154.7 ms | 153.6 ms | 30 |
| us-west2 | langchain | 153.8 ms | 155.0 ms | 154.2 ms | 30 |
| us-west2 | stream | 154.1 ms | 154.9 ms | 155.7 ms | 30 |
