### Voice Agent Time to First Audio (TTFA)

| Region | Vendor | Measured | Errors | Answer check | TTFA p50 | TTFA avg | TTFA p95 | Total p50 | Setup p50 | Max gap p95 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | livekit | 16 | 0 | 16/16 | 2077 ms | 2113 ms | 2616 ms | 7417 ms | 722 ms | 600 ms |
| us-east4 | stream | 16 | 0 | 16/16 | 1778 ms | 2053 ms | 4559 ms | 6619 ms | 1175 ms | 800 ms |
| us-west2 | livekit | 16 | 0 | 16/16 | 1919 ms | 2060 ms | 2861 ms | 7439 ms | 1067 ms | 659 ms |
| us-west2 | stream | 16 | 0 | 16/16 | 1638 ms | 1770 ms | 2838 ms | 6380 ms | 1639 ms | 720 ms |
| europe-west4 | livekit | 16 | 0 | 16/16 | 2139 ms | 2134 ms | 2496 ms | 6837 ms | 1197 ms | 743 ms |
| europe-west4 | stream | 16 | 0 | 16/16 | 1658 ms | 1830 ms | 2899 ms | 6598 ms | 1667 ms | 781 ms |

### RTC Media Latency (Sender -> Cloud SFU -> Receiver, same region)

| Region | Media | Vendor | Probes | Errors | RTT avg | RTT p50 | RTT p95 | Est. 1-way avg | Join | Subscribe | ICE RTT |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| us-east4 | audio | livekit | 35 | 0 | 5.2 ms | 5.2 ms | 6.4 ms | 2.6 ms | 760 ms | 167 ms | n/a |
| us-east4 | audio | stream | 35 | 0 | 3.4 ms | 3.3 ms | 3.9 ms | 1.7 ms | 347 ms | 456 ms | 2.7 ms |
| us-east4 | video | livekit | 35 | 0 | 9.7 ms | 9.1 ms | 12.9 ms | 4.9 ms | 760 ms | 167 ms | n/a |
| us-east4 | video | stream | 35 | 0 | 10.5 ms | 10.7 ms | 12.2 ms | 5.2 ms | 347 ms | 456 ms | 2.7 ms |
| us-west2 | audio | livekit | 35 | 0 | 10.8 ms | 10.8 ms | 12.2 ms | 5.4 ms | 1195 ms | 133 ms | n/a |
| us-west2 | audio | stream | 35 | 0 | 8.8 ms | 8.8 ms | 9.0 ms | 4.4 ms | 1067 ms | 423 ms | 8.5 ms |
| us-west2 | video | livekit | 35 | 0 | 15.7 ms | 15.6 ms | 17.1 ms | 7.9 ms | 1195 ms | 133 ms | n/a |
| us-west2 | video | stream | 35 | 0 | 13.7 ms | 13.9 ms | 14.8 ms | 6.8 ms | 1067 ms | 423 ms | 8.8 ms |
| europe-west4 | audio | livekit | 35 | 0 | 11.7 ms | 11.9 ms | 13.0 ms | 5.9 ms | 953 ms | 126 ms | n/a |
| europe-west4 | audio | stream | 35 | 0 | 10.4 ms | 10.3 ms | 10.7 ms | 5.2 ms | 1663 ms | 414 ms | 10.1 ms |
| europe-west4 | video | livekit | 35 | 0 | 16.9 ms | 17.1 ms | 18.3 ms | 8.4 ms | 953 ms | 126 ms | n/a |
| europe-west4 | video | stream | 35 | 0 | 16.9 ms | 16.9 ms | 17.9 ms | 8.5 ms | 1663 ms | 414 ms | 10.1 ms |
