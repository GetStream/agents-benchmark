import Foundation
import StreamAgentsCore
import StreamAgentsVoice

@MainActor
enum VoiceClient {
    static func describe() -> String { "stream-agents" }

    static func startVoice(url: String, token: String) async throws {
        // Core looks up StreamAgentsVoiceRegister with dlsym, so retain VoiceCall or
        // dead-code stripping can drop the WebRTC transport.
        _ = VoiceCall.self
        let agents = StreamAgents(apiKey: url)
        agents.setUser(User(id: "bench-user"), token: token)
        let voice = try await agents.voice(agent: "support")
        await voice.join()
        await voice.setMuted(false)
        await voice.leave()
    }
}
