import Foundation
import LiveKit

@MainActor
enum VoiceClient {
    static func describe() -> String { "livekit" }

    static func startVoice(url: String, token: String) async throws {
        let room = Room()
        try await room.connect(url: url, token: token)
        try await room.localParticipant.setMicrophone(enabled: true)
        await room.disconnect()
    }
}
