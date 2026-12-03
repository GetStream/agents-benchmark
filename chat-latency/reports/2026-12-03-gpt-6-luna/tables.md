| Region | Framework | Measured | Errors | Answer check passed | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Session setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| europe-west4 | eve | 45 | 0 | 43/45 | 2041 ms | 4637 ms | 2361 ms | 5178 ms | 77 ms |
| europe-west4 | langchain | 45 | 0 | 44/45 | 1496 ms | 2901 ms | 1796 ms | 3343 ms | 45 ms |
| europe-west4 | stream | 45 | 0 | 42/45 | 1189 ms | 2872 ms | 1419 ms | 3258 ms | 126 ms |
| nebius-vm | model-direct | 45 | 0 | 0/45 | 637 ms | 910 ms | 884 ms | 1457 ms | 0 ms |
| us-west2 | eve | 45 | 0 | 43/45 | 2146 ms | 5325 ms | 2412 ms | 5696 ms | 315 ms |
| us-west2 | langchain | 45 | 0 | 45/45 | 1510 ms | 2555 ms | 1788 ms | 2849 ms | 213 ms |
| us-west2 | stream | 45 | 0 | 43/45 | 1387 ms | 2270 ms | 1607 ms | 2527 ms | 484 ms |

| Region | Port | TCP connect p50 | TCP connect p95 | HTTP GET p50 | Probes |
| --- | --- | ---: | ---: | ---: | ---: |
| europe-west4 | eve | 34.9 ms | 35.5 ms | 35.4 ms | 30 |
| europe-west4 | langchain | 35.0 ms | 35.7 ms | 36.5 ms | 30 |
| europe-west4 | stream | 35.1 ms | 36.9 ms | 36.8 ms | 30 |
| europe-west4 | eve | 35.3 ms | 38.4 ms | 35.8 ms | 30 |
| europe-west4 | langchain | 35.0 ms | 36.4 ms | 36.1 ms | 30 |
| europe-west4 | stream | 35.2 ms | 36.7 ms | 35.9 ms | 30 |
| us-west2 | eve | 153.9 ms | 163.9 ms | 154.7 ms | 30 |
| us-west2 | langchain | 153.7 ms | 163.5 ms | 155.2 ms | 30 |
| us-west2 | stream | 154.0 ms | 165.3 ms | 152.2 ms | 30 |
| us-west2 | eve | 154.1 ms | 228.1 ms | 153.7 ms | 30 |
| us-west2 | langchain | 153.6 ms | 234.6 ms | 192.6 ms | 30 |
| us-west2 | stream | 154.4 ms | 208.8 ms | 154.0 ms | 30 |
