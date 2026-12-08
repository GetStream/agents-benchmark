import { StreamVideoClient } from "@stream-io/video-react-native-sdk";

export async function startVoice(url: string, token: string): Promise<string> {
  const client = StreamVideoClient.getOrCreateInstance({
    apiKey: url,
    user: { id: "bench-user" },
    token,
  });
  const call = client.call("default", "bench-call");
  await call.join({ create: true });
  await call.microphone.enable();
  await call.leave();
  return "stream-video";
}
