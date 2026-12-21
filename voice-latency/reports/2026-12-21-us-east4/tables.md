### Voice Agent Time to First Audio (TTFA)

| Region | Vendor | Measured | Errors | Answer check | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 | Max gap p95 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | livekit | 16 | 0 | 16/16 | 1739 ms | 1800 ms | 2339 ms | 6595 ms | 627 ms | 639 ms |
| us-east4 | stream | 16 | 0 | 16/16 | 1538 ms | 1661 ms | 3138 ms | 6118 ms | 568 ms | 800 ms |
| us-west2 | livekit | 16 | 0 | 16/16 | 1855 ms | 1912 ms | 2395 ms | 6856 ms | 1081 ms | 582 ms |
| us-west2 | stream | 16 | 0 | 16/16 | 1400 ms | 1411 ms | 1819 ms | 6119 ms | 1036 ms | 820 ms |
| europe-west4 | livekit | 16 | 0 | 16/16 | 1838 ms | 1959 ms | 2454 ms | 6619 ms | 1109 ms | 600 ms |
| europe-west4 | stream | 16 | 0 | 16/16 | 1519 ms | 2276 ms | 4598 ms | 6959 ms | 1060 ms | 761 ms |

### RTC Media Latency (Sender -> Cloud SFU -> Receiver, same region)

| Region | Media | Vendor | Probes | Errors | RTT avg | RTT p50 | RTT p95 | Est. 1-way avg | Join | Subscribe | ICE RTT |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | audio | livekit | 35 | 0 | 5.0 ms | 5.0 ms | 6.5 ms | 2.5 ms | 624 ms | 108 ms | n/a |
| us-east4 | audio | stream | 35 | 0 | 2.1 ms | 2.1 ms | 2.3 ms | 1.0 ms | 243 ms | 57 ms | 1.4 ms |
| us-east4 | video | livekit | 35 | 0 | 9.4 ms | 9.4 ms | 12.7 ms | 4.7 ms | 624 ms | 108 ms | n/a |
| us-east4 | video | stream | 35 | 0 | 8.2 ms | 7.3 ms | 11.3 ms | 4.1 ms | 243 ms | 57 ms | 1.4 ms |
| us-west2 | audio | livekit | 35 | 0 | 11.9 ms | 12.0 ms | 13.1 ms | 5.9 ms | 1096 ms | 131 ms | n/a |
| us-west2 | audio | stream | 35 | 0 | 9.6 ms | 9.6 ms | 9.9 ms | 4.8 ms | 498 ms | 71 ms | 8.9 ms |
| us-west2 | video | livekit | 35 | 0 | 17.0 ms | 17.1 ms | 18.4 ms | 8.5 ms | 1096 ms | 131 ms | n/a |
| us-west2 | video | stream | 35 | 0 | 15.7 ms | 16.1 ms | 16.4 ms | 7.9 ms | 498 ms | 71 ms | 8.9 ms |
| europe-west4 | audio | livekit | 35 | 0 | 11.3 ms | 11.3 ms | 12.6 ms | 5.7 ms | 911 ms | 133 ms | n/a |
| europe-west4 | audio | stream | 35 | 0 | 10.3 ms | 10.2 ms | 10.7 ms | 5.1 ms | 880 ms | 69 ms | 10.1 ms |
| europe-west4 | video | livekit | 35 | 0 | 17.2 ms | 17.1 ms | 19.9 ms | 8.6 ms | 911 ms | 133 ms | n/a |
| europe-west4 | video | stream | 35 | 0 | 17.7 ms | 17.4 ms | 20.0 ms | 8.8 ms | 880 ms | 69 ms | 10.0 ms |
