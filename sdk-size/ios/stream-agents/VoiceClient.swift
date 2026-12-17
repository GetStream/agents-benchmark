import Foundation
import StreamAgentsCore
import StreamAgentsVoice

@MainActor
enum VoiceClient {
    static func describe() -> String { "stream-agents" }

    static func startVoice(url: String, token: String) async throws {
        let agents = StreamAgents(apiKey: url)
        agents.setUser(User(id: "bench-user"), token: token)
        let voice = try await agents.voice(agent: "support")
        await voice.join()
        await voice.setMuted(false)
        await voice.leave()
    }
}
