import { registerGlobals } from "@livekit/react-native";
import { Room } from "livekit-client";

export async function startVoice(url: string, token: string): Promise<string> {
  registerGlobals();
  const room = new Room();
  await room.connect(url, token);
  await room.localParticipant.setMicrophoneEnabled(true);
  await room.disconnect();
  return "livekit";
}
