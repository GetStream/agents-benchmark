| Region | Framework | Measured | Errors | Answer check passed | TTFT p50 | TTFT p95 | Total p50 | Total p95 | Session setup p50 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| europe-west4 | eve | 45 | 0 | 45/45 | 2384 ms | 4647 ms | 2596 ms | 5228 ms | 271 ms |
| europe-west4 | langchain | 45 | 0 | 44/45 | 1841 ms | 4135 ms | 2174 ms | 4906 ms | 99 ms |
| europe-west4 | stream | 45 | 0 | 43/45 | 2684 ms | 8681 ms | 2902 ms | 8872 ms | 286 ms |
| gcp-us-east4 | model-direct | 45 | 0 | 0/45 | 521 ms | 728 ms | 817 ms | 1278 ms | 0 ms |
| us-west2 | eve | 45 | 0 | 43/45 | 2420 ms | 7005 ms | 2693 ms | 7459 ms | 131 ms |
| us-west2 | langchain | 45 | 0 | 45/45 | 1590 ms | 4005 ms | 2017 ms | 4765 ms | 70 ms |
| us-west2 | stream | 45 | 0 | 43/45 | 1973 ms | 4273 ms | 2240 ms | 4633 ms | 206 ms |

| Region | Port | TCP connect p50 | TCP connect p95 | HTTP GET p50 | Probes |
| --- | --- | ---: | ---: | ---: | ---: |
| europe-west4 | eve | 88.4 ms | 89.1 ms | 88.6 ms | 30 |
| europe-west4 | langchain | 88.7 ms | 89.4 ms | 89.1 ms | 30 |
| europe-west4 | stream | 88.3 ms | 89.3 ms | 90.2 ms | 30 |
| europe-west4 | eve | 88.5 ms | 89.1 ms | 88.6 ms | 30 |
| europe-west4 | langchain | 88.3 ms | 89.2 ms | 89.6 ms | 30 |
| europe-west4 | stream | 88.6 ms | 89.3 ms | 89.1 ms | 30 |
| us-west2 | eve | 60.9 ms | 62.6 ms | 61.4 ms | 30 |
| us-west2 | langchain | 61.3 ms | 62.4 ms | 63.1 ms | 30 |
| us-west2 | stream | 61.3 ms | 62.5 ms | 61.3 ms | 30 |
| us-west2 | eve | 61.0 ms | 62.1 ms | 61.9 ms | 30 |
| us-west2 | langchain | 61.3 ms | 62.9 ms | 62.7 ms | 30 |
| us-west2 | stream | 61.6 ms | 62.4 ms | 62.0 ms | 30 |
