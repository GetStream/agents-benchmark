### Voice Agent Time to First Audio (TTFA)

| Region | Vendor | Measured | Errors | Answer check | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 | Max gap p95 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | stream | 16 | 0 | 16/16 | 1378 ms | 1393 ms | 1978 ms | 6239 ms | 1163 ms | 699 ms |
| us-west2 | stream | 16 | 0 | 16/16 | 1598 ms | 1604 ms | 2198 ms | 6018 ms | 1627 ms | 700 ms |
| europe-west4 | stream | 16 | 0 | 16/16 | 1500 ms | 1594 ms | 2919 ms | 5879 ms | 1644 ms | 680 ms |

### RTC Media Latency (Sender -> Cloud SFU -> Receiver, same region)

| Region | Media | Vendor | Probes | Errors | RTT avg | RTT p50 | RTT p95 | Est. 1-way avg | Join | Subscribe | ICE RTT |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | audio | stream | 35 | 0 | 3.2 ms | 3.1 ms | 4.1 ms | 1.6 ms | 367 ms | 462 ms | 2.7 ms |
| us-east4 | video | stream | 35 | 0 | 9.0 ms | 8.0 ms | 11.4 ms | 4.5 ms | 367 ms | 462 ms | 2.7 ms |
| us-west2 | audio | stream | 35 | 0 | 9.5 ms | 9.5 ms | 10.2 ms | 4.8 ms | 1619 ms | 414 ms | 9.4 ms |
| us-west2 | video | stream | 35 | 0 | 14.6 ms | 14.6 ms | 15.5 ms | 7.3 ms | 1619 ms | 414 ms | 9.4 ms |
| europe-west4 | audio | stream | 35 | 0 | 11.0 ms | 11.0 ms | 11.1 ms | 5.5 ms | 1300 ms | 426 ms | 11.2 ms |
| europe-west4 | video | stream | 35 | 0 | 16.0 ms | 16.0 ms | 16.4 ms | 8.0 ms | 1300 ms | 426 ms | 11.3 ms |
