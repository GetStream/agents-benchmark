import Foundation
import StreamVideo

@MainActor
enum VoiceClient {
    static func describe() -> String { "stream-video" }

    static func startVoice(url: String, token: String) async throws {
        let video = StreamVideo(
            apiKey: url,
            user: User(id: "bench-user"),
            token: UserToken(rawValue: token)
        )
        let call = video.call(callType: "default", callId: "bench-call")
        try await call.join(create: true)
        try await call.microphone.enable()
        call.leave()
    }
}
