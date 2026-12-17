### Voice Agent Time to First Audio (TTFA)

| Region | Vendor | Measured | Errors | Answer check | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 | Max gap p95 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | livekit | 16 | 0 | 16/16 | 2079 ms | 2114 ms | 3140 ms | 7499 ms | 712 ms | 600 ms |
| us-east4 | stream | 16 | 0 | 16/16 | 2358 ms | 3206 ms | 7400 ms | 7798 ms | 566 ms | 680 ms |
| us-west2 | livekit | 16 | 0 | 16/16 | 1922 ms | 2012 ms | 2702 ms | 6601 ms | 1171 ms | 582 ms |
| us-west2 | stream | 16 | 0 | 16/16 | 3919 ms | 5020 ms | 11219 ms | 10639 ms | 1034 ms | 780 ms |
| europe-west4 | livekit | 16 | 0 | 16/16 | 1938 ms | 2096 ms | 2757 ms | 6895 ms | 1159 ms | 639 ms |
| europe-west4 | stream | 16 | 0 | 16/16 | 2059 ms | 2234 ms | 3158 ms | 6559 ms | 1059 ms | 760 ms |

### RTC Media Latency (Sender -> Cloud SFU -> Receiver, same region)

| Region | Media | Vendor | Probes | Errors | RTT avg | RTT p50 | RTT p95 | Est. 1-way avg | Join | Subscribe | ICE RTT |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | audio | livekit | 35 | 0 | 5.7 ms | 5.9 ms | 7.1 ms | 2.9 ms | 617 ms | 204 ms | n/a |
| us-east4 | audio | stream | 35 | 0 | 2.5 ms | 2.3 ms | 3.4 ms | 1.3 ms | 297 ms | 57 ms | 1.3 ms |
| us-east4 | video | livekit | 35 | 0 | 10.7 ms | 10.6 ms | 13.3 ms | 5.3 ms | 617 ms | 204 ms | n/a |
| us-east4 | video | stream | 35 | 0 | 8.6 ms | 8.7 ms | 10.8 ms | 4.3 ms | 297 ms | 57 ms | 1.5 ms |
| us-west2 | audio | livekit | 35 | 0 | 11.5 ms | 11.8 ms | 13.0 ms | 5.8 ms | 950 ms | 290 ms | n/a |
| us-west2 | audio | stream | 35 | 0 | 9.4 ms | 9.4 ms | 9.8 ms | 4.7 ms | 888 ms | 44 ms | 8.6 ms |
| us-west2 | video | livekit | 35 | 0 | 16.6 ms | 16.9 ms | 18.0 ms | 8.3 ms | 950 ms | 290 ms | n/a |
| us-west2 | video | stream | 35 | 0 | 14.6 ms | 14.6 ms | 15.5 ms | 7.3 ms | 888 ms | 44 ms | 8.6 ms |
| europe-west4 | audio | livekit | 35 | 0 | 12.0 ms | 11.9 ms | 13.3 ms | 6.0 ms | 1128 ms | 216 ms | n/a |
| europe-west4 | audio | stream | 35 | 0 | 11.3 ms | 11.3 ms | 11.6 ms | 5.6 ms | 598 ms | 44 ms | 10.9 ms |
| europe-west4 | video | livekit | 35 | 0 | 17.3 ms | 17.2 ms | 19.4 ms | 8.7 ms | 1128 ms | 216 ms | n/a |
| europe-west4 | video | stream | 35 | 0 | 17.9 ms | 17.9 ms | 18.6 ms | 8.9 ms | 598 ms | 44 ms | 11.0 ms |
