| Region | Framework | Measured | Errors | Answer check passed | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Session setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| europe-west4 | eve | 45 | 0 | 45/45 | 2725 ms | 6257 ms | 3004 ms | 6781 ms | 271 ms |
| europe-west4 | langchain | 45 | 0 | 43/45 | 3783 ms | 8533 ms | 4033 ms | 8830 ms | 182 ms |
| europe-west4 | stream | 45 | 0 | 44/45 | 2204 ms | 7413 ms | 2476 ms | 7983 ms | 268 ms |
| gcp-us-east4 | model-direct | 45 | 0 | 0/45 | 646 ms | 947 ms | 933 ms | 1440 ms | 0 ms |
| us-west2 | eve | 45 | 4 | 40/41 | 27750 ms | 47209 ms | 28049 ms | 47814 ms | 188 ms |
| us-west2 | langchain | 45 | 0 | 45/45 | 2032 ms | 5427 ms | 2479 ms | 5724 ms | 130 ms |
| us-west2 | stream | 45 | 0 | 43/45 | 1855 ms | 6410 ms | 2253 ms | 6634 ms | 189 ms |

| Region | Port | TCP connect p50 | TCP connect p95 | HTTP GET p50 | Probes |
| --- | --- | ---: | ---: | ---: | ---: |
| europe-west4 | eve | 88.5 ms | 89.1 ms | 88.9 ms | 30 |
| europe-west4 | langchain | 88.7 ms | 89.5 ms | 89.6 ms | 30 |
| europe-west4 | stream | 88.7 ms | 89.4 ms | 88.4 ms | 30 |
| europe-west4 | eve | 88.4 ms | 88.9 ms | 88.4 ms | 30 |
| europe-west4 | langchain | 88.7 ms | 89.3 ms | 89.2 ms | 30 |
| europe-west4 | stream | 88.5 ms | 89.6 ms | 89.0 ms | 30 |
| us-west2 | eve | 62.9 ms | 64.7 ms | 64.2 ms | 30 |
| us-west2 | langchain | 62.3 ms | 64.4 ms | 64.7 ms | 30 |
| us-west2 | stream | 62.0 ms | 63.9 ms | 62.8 ms | 30 |
| us-west2 | eve | 62.4 ms | 64.0 ms | 64.5 ms | 30 |
| us-west2 | langchain | 62.1 ms | 63.5 ms | 65.1 ms | 30 |
| us-west2 | stream | 62.4 ms | 64.5 ms | 63.5 ms | 30 |
