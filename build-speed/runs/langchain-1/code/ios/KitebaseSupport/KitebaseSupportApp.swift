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
    enum Role { case user, assistant, error }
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
        return URL(string: raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))) ?? URL(string: "http://localhost:8080")!
    }()

    private struct ChatRequest: Encodable { let message: String }
    private struct ChatResponse: Decodable { let reply: String }

    func send(_ text: String) async {
        messages.append(ChatMessage(role: .user, text: text))
        pending = true
        defer { pending = false }
        do {
            var request = URLRequest(url: backendURL.appendingPathComponent("chat"))
            request.httpMethod = "POST"
            request.timeoutInterval = 180
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(ChatRequest(message: text))
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                messages.append(ChatMessage(role: .error, text: "Sorry, something went wrong. Please try again."))
                return
            }
            let reply = try JSONDecoder().decode(ChatResponse.self, from: data).reply
            messages.append(ChatMessage(role: .assistant, text: reply))
        } catch {
            messages.append(ChatMessage(role: .error, text: "Could not reach Kitebase Support."))
        }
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
                            Text("Thinking…")
                                .foregroundColor(.secondary)
                                .italic()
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
                TextField("Ask a question…", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("chatInput")
                    .onSubmit(send)
                Button("Send", action: send)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.pending)
                    .accessibilityIdentifier("sendButton")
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
                    .foregroundColor(.white)
                    .cornerRadius(12)
                    .accessibilityIdentifier("userMessage")
            }
        case .assistant:
            HStack {
                Text(message.text)
                    .padding(10)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("assistantMessage")
                Spacer(minLength: 40)
            }
        case .error:
            Text(message.text)
                .padding(10)
                .background(Color.red.opacity(0.15))
                .cornerRadius(12)
                .accessibilityIdentifier("errorMessage")
        }
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !model.pending else { return }
        input = ""
        Task { await model.send(text) }
    }
}
