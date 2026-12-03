import SwiftUI

@main
struct KitebaseSupportApp: App {
    var body: some Scene {
        WindowGroup {
            ChatView()
        }
    }
}

struct ChatMessage: Identifiable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    let text: String
}

@MainActor
final class ChatModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var pending = false

    private let backendURL: URL = {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        return URL(string: raw) ?? URL(string: "http://localhost:8080")!
    }()

    func send(_ text: String) async {
        messages.append(ChatMessage(role: .user, text: text))
        pending = true
        defer { pending = false }

        var request = URLRequest(url: backendURL.appendingPathComponent("chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 300
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["message": text])

        let reply: String
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            if (response as? HTTPURLResponse)?.statusCode == 200, let r = json?["reply"] as? String {
                reply = r
            } else {
                reply = "Sorry, something went wrong. Please try again."
            }
        } catch {
            reply = "Sorry, I could not reach the support service."
        }
        messages.append(ChatMessage(role: .assistant, text: reply))
    }
}

struct ChatView: View {
    @StateObject private var model = ChatModel()
    @State private var input = ""

    var body: some View {
        VStack(spacing: 0) {
            Text("Kitebase Support")
                .font(.headline)
                .padding()
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(model.messages) { message in
                            bubble(for: message).id(message.id)
                        }
                        if model.pending {
                            Text("Thinking...").foregroundStyle(.secondary)
                        }
                    }
                    .padding()
                }
                .onChange(of: model.messages.count) {
                    if let last = model.messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            Divider()
            HStack {
                TextField("Ask a question...", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("chatInput")
                    .onSubmit(send)
                Button("Send", action: send)
                    .accessibilityIdentifier("sendButton")
                    .disabled(model.pending)
            }
            .padding()
        }
    }

    @ViewBuilder
    private func bubble(for message: ChatMessage) -> some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .padding(10)
                    .background(Color.blue)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("userMessage")
            }
        case .assistant:
            HStack {
                Text(message.text)
                    .padding(10)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .textSelection(.enabled)
                    .accessibilityIdentifier("assistantMessage")
                Spacer(minLength: 40)
            }
        }
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !model.pending else { return }
        input = ""
        Task { await model.send(text) }
    }
}
