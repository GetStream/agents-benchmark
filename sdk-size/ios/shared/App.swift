import SwiftUI

@main
struct SDKSizeBenchApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var status = VoiceClient.describe()

    var body: some View {
        VStack(spacing: 12) {
            Text(status)
            Button("Start Voice") {
                Task {
                    do {
                        try await VoiceClient.startVoice(
                            url: ProcessInfo.processInfo.environment["BENCH_URL"] ?? "",
                            token: ProcessInfo.processInfo.environment["BENCH_TOKEN"] ?? ""
                        )
                        status = "started"
                    } catch {
                        status = "error: \(error)"
                    }
                }
            }
        }
        .padding()
    }
}
