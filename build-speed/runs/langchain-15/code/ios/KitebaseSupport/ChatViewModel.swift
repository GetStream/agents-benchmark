import Foundation

struct ChatMessage: Identifiable, Equatable {
    enum Role: Equatable {
        case user
        case assistant
    }

    let id: UUID
    let role: Role
    let content: String

    init(id: UUID = UUID(), role: Role, content: String) {
        self.id = id
        self.role = role
        self.content = content
    }
}

struct StarterPromptItem: Identifiable {
    let id = UUID()
    let category: String
    let prompt: String
}

struct ChatErrorState: Equatable {
    let message: String
    let lastPrompt: String
}

private struct ChatRequestPayload: Encodable {
    let message: String
    let conversation_id: String
}

private struct ChatResponsePayload: Decodable {
    let reply: String
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isLoading: Bool = false
    @Published var errorState: ChatErrorState?

    let starterPrompts: [StarterPromptItem] = [
        StarterPromptItem(
            category: "PLANS & BILLING",
            prompt: "Compare Kitebase Free, Team, and Business plans"
        ),
        StarterPromptItem(
            category: "KITEBASE SCRIBE",
            prompt: "What comes in the box with the Kitebase Scribe?"
        ),
        StarterPromptItem(
            category: "ORDER TRACKING",
            prompt: "How do I track my Scribe order?"
        ),
    ]

    private var conversationId: String = UUID().uuidString
    private var inFlightTask: Task<Void, Never>?

    private var backendURLString: String {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolved = raw.isEmpty ? "http://127.0.0.1:8080" : raw
        return resolved.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoading
    }

    var hasConversation: Bool {
        !messages.isEmpty || isLoading || errorState != nil
    }

    func sendDraft() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isLoading else { return }
        draft = ""
        sendMessage(trimmed, isRetry: false)
    }

    func sendStarter(_ prompt: String) {
        guard !isLoading else { return }
        draft = ""
        sendMessage(prompt, isRetry: false)
    }

    func retryLast() {
        guard let lastPrompt = errorState?.lastPrompt, !isLoading else { return }
        sendMessage(lastPrompt, isRetry: true)
    }

    func startNewChat() {
        inFlightTask?.cancel()
        inFlightTask = nil
        messages = []
        draft = ""
        isLoading = false
        errorState = nil
        conversationId = UUID().uuidString
    }

    private func sendMessage(_ text: String, isRetry: Bool) {
        errorState = nil
        if !isRetry {
            messages.append(ChatMessage(role: .user, content: text))
        }
        isLoading = true

        let activeConversationId = conversationId
        let endpoint = "\(backendURLString)/chat"

        inFlightTask = Task { [weak self] in
            guard let self else { return }
            do {
                let reply = try await Self.performRequest(
                    endpoint: endpoint,
                    message: text,
                    conversationId: activeConversationId
                )
                guard !Task.isCancelled else { return }
                self.messages.append(ChatMessage(role: .assistant, content: reply))
                self.isLoading = false
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.errorState = ChatErrorState(
                    message: "Could not reach Kitebase Support. Please try again.",
                    lastPrompt: text
                )
                self.isLoading = false
            }
        }
    }

    private static func performRequest(
        endpoint: String,
        message: String,
        conversationId: String
    ) async throws -> String {
        guard let url = URL(string: endpoint) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            ChatRequestPayload(message: message, conversation_id: conversationId)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoded = try JSONDecoder().decode(ChatResponsePayload.self, from: data)
        let reply = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else {
            throw URLError(.cannotParseResponse)
        }
        return reply
    }
}
