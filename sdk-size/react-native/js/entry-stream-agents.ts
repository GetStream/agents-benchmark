import { StreamAgents } from "@stream-io/stream-agents";
import { VoiceSession } from "@stream-io/stream-agents/video";
import { StreamVideoClient } from "@stream-io/video-react-native-sdk";

export async function startVoice(url: string, token: string): Promise<string> {
  const video = StreamVideoClient.getOrCreateInstance({
    apiKey: url,
    user: { id: "bench-user" },
    token,
  });
  const agents = new StreamAgents({ apiKey: url });
  agents.setUser({ id: "bench-user" }, token);
  agents.use({ video: video as unknown as never });
  const voice = await VoiceSession.start(agents.agent("support"));
  await voice.join();
  await voice.setMuted(false);
  await voice.leave();
  return "stream-agents";
}
