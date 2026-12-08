import Foundation

@MainActor
enum VoiceClient {
    static func describe() -> String { "baseline" }

    static func startVoice(url: String, token: String) async throws {
        _ = (url, token)
    }
}
