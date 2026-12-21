| Region | Framework | Measured | Errors | Answer check passed | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Session setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| europe-west4 | eve | 45 | 0 | 45/45 | 1860 ms | 4262 ms | 2031 ms | 4757 ms | 184 ms |
| europe-west4 | langchain | 45 | 0 | 44/45 | 1087 ms | 1896 ms | 1345 ms | 2370 ms | 97 ms |
| europe-west4 | stream | 45 | 0 | 45/45 | 880 ms | 1812 ms | 1151 ms | 2171 ms | 268 ms |
| gcp-us-east4 | model-direct | 45 | 0 | 0/45 | 399 ms | 545 ms | 624 ms | 894 ms | 0 ms |
| us-west2 | eve | 45 | 0 | 44/45 | 2249 ms | 5467 ms | 2546 ms | 5933 ms | 131 ms |
| us-west2 | langchain | 45 | 0 | 44/45 | 1188 ms | 2054 ms | 1448 ms | 2277 ms | 71 ms |
| us-west2 | stream | 45 | 0 | 43/45 | 857 ms | 2553 ms | 1128 ms | 2982 ms | 190 ms |

| Region | Port | TCP connect p50 | TCP connect p95 | HTTP GET p50 | Probes |
| --- | --- | ---: | ---: | ---: | ---: |
| europe-west4 | eve | 88.3 ms | 89.2 ms | 88.4 ms | 30 |
| europe-west4 | langchain | 88.3 ms | 89.3 ms | 89.7 ms | 30 |
| europe-west4 | stream | 88.4 ms | 89.2 ms | 88.7 ms | 30 |
| europe-west4 | eve | 88.3 ms | 89.3 ms | 88.8 ms | 30 |
| europe-west4 | langchain | 88.2 ms | 89.3 ms | 89.0 ms | 30 |
| europe-west4 | stream | 88.4 ms | 89.4 ms | 88.9 ms | 30 |
| us-west2 | eve | 62.1 ms | 63.9 ms | 63.3 ms | 30 |
| us-west2 | langchain | 62.7 ms | 63.4 ms | 61.6 ms | 30 |
| us-west2 | stream | 62.6 ms | 63.9 ms | 61.7 ms | 30 |
| us-west2 | eve | 62.3 ms | 63.6 ms | 61.3 ms | 30 |
| us-west2 | langchain | 62.0 ms | 64.2 ms | 62.3 ms | 30 |
| us-west2 | stream | 62.6 ms | 64.2 ms | 62.1 ms | 30 |
