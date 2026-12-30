import Foundation
import StreamAgentsCore
import StreamAgentsPiccolo

@MainActor
enum VoiceClient {
    static func describe() -> String { "stream-agents-piccolo" }

    static func startVoice(url: String, token: String) async throws {
        // Core looks up StreamAgentsPiccoloRegister with dlsym, so retain VoiceCall or
        // dead-code stripping can drop the Piccolo transport.
        _ = VoiceCall.self
        let agents = StreamAgents(apiKey: url)
        agents.setUser(User(id: "bench-user"), token: token)
        let voice = try await agents.voice(agent: "support")
        await voice.join()
        await voice.setMuted(false)
        await voice.leave()
    }
}
