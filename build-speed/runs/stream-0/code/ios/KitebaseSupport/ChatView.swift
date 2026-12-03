import SwiftUI

struct ChatMessage: Identifiable {
    enum Role { case user, assistant, error }
    let id = UUID()
    let role: Role
    let text: String
}

@MainActor
final class ChatModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var input = ""
    @Published var pending = false

    private let backendURL: URL = {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        return URL(string: raw.hasSuffix("/") ? String(raw.dropLast()) : raw)!
    }()

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 180
        config.timeoutIntervalForResource = 180
        return URLSession(configuration: config)
    }()

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !pending else { return }
        input = ""
        messages.append(ChatMessage(role: .user, text: text))
        pending = true
        Task {
            defer { pending = false }
            do {
                let reply = try await ask(text)
                messages.append(ChatMessage(role: .assistant, text: reply))
            } catch {
                messages.append(ChatMessage(role: .error, text: "Something went wrong: \(error.localizedDescription)"))
            }
        }
    }

    private func ask(_ message: String) async throws -> String {
        var request = URLRequest(url: backendURL.appendingPathComponent("chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["message": message])
        let (data, response) = try await session.data(for: request)
        let body = try JSONDecoder().decode([String: String].self, from: data)
        if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 {
            throw NSError(domain: "Kitebase", code: status,
                          userInfo: [NSLocalizedDescriptionKey: body["error"] ?? "HTTP \(status)"])
        }
        return body["reply"] ?? ""
    }
}

struct ChatView: View {
    @StateObject private var model = ChatModel()

    var body: some View {
        VStack(spacing: 0) {
            Text("Kitebase Support")
                .font(.headline)
                .padding()
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(model.messages) { message in
                            MessageRow(message: message).id(message.id)
                        }
                        if model.pending {
                            Text("Thinking…")
                                .foregroundStyle(.secondary)
                                .italic()
                                .id("thinking")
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
                TextField("Ask about Kitebase or an order…", text: $model.input)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("chatInput")
                    .onSubmit { model.send() }
                Button("Send") { model.send() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.pending || model.input.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("sendButton")
            }
            .padding()
        }
    }
}

struct MessageRow: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            bubble
            if message.role != .user { Spacer(minLength: 40) }
        }
    }

    @ViewBuilder
    private var bubble: some View {
        switch message.role {
        case .user:
            Text(message.text)
                .padding(10)
                .background(Color.blue)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("userMessage")
        case .assistant:
            Text(message.text)
                .textSelection(.enabled)
                .padding(10)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("assistantMessage")
        case .error:
            Text(message.text)
                .padding(10)
                .background(Color.red.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("errorMessage")
        }
    }
}
