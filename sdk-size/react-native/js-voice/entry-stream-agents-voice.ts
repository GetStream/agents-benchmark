// Registers the React Native media platform for `@stream-io/stream-agents/voice` and resolves
// WebRTC from `@stream-io/react-native-webrtc-audio-only`. No Stream Video SDK.
import "@stream-io/stream-agents-react-native/voice";
import { StreamAgents } from "@stream-io/stream-agents";
import { VoiceSession } from "@stream-io/stream-agents/voice";

export async function startVoice(url: string, token: string): Promise<string> {
  const agents = new StreamAgents({ apiKey: url });
  await agents.setUser({ id: "bench-user" }, token);
  const voice = await VoiceSession.start(agents.agent("support"));
  await voice.join();
  await voice.setMuted(false);
  await voice.leave();
  return "stream-agents-voice";
}
