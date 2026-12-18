// Voice on `/voice`: the SDK's own audio-only call client on @stream-io/react-native-webrtc-audio-only,
// without the Stream Video SDK. Importing the React Native `/voice` entry registers the media platform
// and resolves WebRTC, as an app must.
import "@stream-io/stream-agents-react-native/voice";
import { StreamAgents } from "@stream-io/stream-agents";
import { VoiceSession } from "@stream-io/stream-agents/voice";

export async function startVoice(url: string, token: string): Promise<string> {
  const agents = new StreamAgents({ apiKey: url });
  agents.setUser({ id: "bench-user" }, token);
  const voice = await VoiceSession.start(agents.agent("support"));
  await voice.join();
  await voice.setMuted(false);
  await voice.leave();
  return "stream-agents-voice";
}
