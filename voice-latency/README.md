# Voice latency

Measures **time to first audio (TTFA)** and **average RTC (audio & video) latency** for **Stream Agents** and **LiveKit Agents** from three regions: US-East (`us-east4`), US-West (`us-west2`), and EU (`europe-west4`).

## What is measured

1. **Voice Agent TTFA (`voicebench voice`)** — Both voice agents run on the same GCP `c3d-standard-8` VM in `us-east4` (Northern Virginia) with the exact same direct provider keys, models, voice, and system prompt (`agents/instructions.md`):
   - **STT**: Deepgram Flux (`deepgram/flux-general-en`, built-in end-of-turn)
   - **LLM**: OpenAI `gpt-6-luna` (temperature 0, max 256 tokens, reasoning effort none)
   - **TTS**: Inworld `inworld/inworld-tts-2-flash` (voice `Ashley`)
   - **Caller audio**: pre-synthesized 48 kHz mono WAVs for the 8 Kitebase knowledge questions in `shared/questions.yaml`, trimmed to exact speech end so every vendor and region hears bit-for-bit identical audio.
   - **TTFA** is measured purely on the client's monotonic clock over WebRTC: from the last spoken frame sent to the first audible agent speech frame decoded (`2` consecutive 20 ms frames above RMS threshold). Session setup and total reply duration are recorded separately, and every recorded agent reply is transcribed offline with Deepgram Nova-3 to run the `shared/questions.yaml` answer check.
   - Calls alternate between Stream and LiveKit so both share any provider latency drift.

2. **RTC Audio & Video Latency (`voicebench rtc`)** — On each regional client VM (`us-east4`, `us-west2`, `europe-west4`), two WebRTC peers (`sender` and `receiver`) on the same host (zero clock skew) join the same call/room on each vendor's global Cloud SFU (Stream Video vs LiveKit Cloud):
   - **Audio**: 40 ms 1000 Hz Opus pulses injected into continuous 48 kHz silence; measures full `sender → SFU → receiver` round trip (including Opus encode, RTP/UDP, SFU forwarding, jitter buffer, and Opus decode) and estimated one-way latency (`RTT / 2`).
   - **Video**: 640×360 VP8 @ 30 fps toggling dark/bright keyframes; measures full `sender → SFU → receiver` round trip (including RTP packetization, SFU forwarding, reassembly, and VP8 decode) and estimated one-way latency (`RTT / 2`).

## Running it

```bash
chmod +x infra/*.sh agents/prepare.sh
infra/gcp-server-create.sh        # server VM in GCP us-east4
infra/setup-server.sh             # build and start Stream router + LiveKit worker
infra/gcp-clients-create.sh       # 3 e2-small clients: us-east4, us-west2, europe-west4
infra/run-bench.sh                # runs RTC + Voice TTFA across all 3 regions -> reports/<date>/
infra/gcp-delete.sh
infra/gcp-server-delete.sh
```
