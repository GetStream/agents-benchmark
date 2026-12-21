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

struct StarterPrompt: Identifiable {
    let id: String
    let category: String
    let prompt: String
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
    @Published var isThinking: Bool = false
    @Published var errorMessage: String? = nil

    private var failedPrompt: String? = nil
    private var conversationId: String = UUID().uuidString
    private let session: URLSession

    let starterPrompts: [StarterPrompt] = [
        StarterPrompt(
            id: "plans",
            category: "PLANS & BILLING",
            prompt: "Compare Kitebase Free, Team, and Business plans"
        ),
        StarterPrompt(
            id: "scribe",
            category: "KITEBASE SCRIBE",
            prompt: "What comes in the box with the Kitebase Scribe?"
        ),
        StarterPrompt(
            id: "tracking",
            category: "ORDER TRACKING",
            prompt: "How do I track my Scribe order?"
        ),
    ]

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 140
        config.timeoutIntervalForResource = 150
        self.session = URLSession(configuration: config)
    }

    private var backendBaseURL: String {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = trimmed.isEmpty ? "http://localhost:8080" : trimmed
        return effective.hasSuffix("/") ? String(effective.dropLast()) : effective
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isThinking
    }

    var canStartNewChat: Bool {
        !messages.isEmpty || isThinking || errorMessage != nil
    }

    func sendDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        draft = ""
        Task {
            await performSend(text: text, appendUserMessage: true)
        }
    }

    func sendStarter(_ prompt: StarterPrompt) {
        guard !isThinking else { return }
        draft = ""
        Task {
            await performSend(text: prompt.prompt, appendUserMessage: true)
        }
    }

    func retryLast() {
        guard let prompt = failedPrompt, !isThinking else { return }
        Task {
            await performSend(text: prompt, appendUserMessage: false)
        }
    }

    func startNewChat() {
        conversationId = UUID().uuidString
        messages = []
        draft = ""
        isThinking = false
        errorMessage = nil
        failedPrompt = nil
    }

    private func performSend(text: String, appendUserMessage: Bool) async {
        let currentConvId = conversationId
        errorMessage = nil
        failedPrompt = nil

        if appendUserMessage {
            messages.append(ChatMessage(role: .user, content: text))
        }

        isThinking = true

        defer {
            if conversationId == currentConvId {
                isThinking = false
            }
        }

        guard let url = URL(string: "\(backendBaseURL)/chat") else {
            if conversationId == currentConvId {
                errorMessage = "Invalid backend URL configuration."
                failedPrompt = text
            }
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        do {
            request.httpBody = try JSONEncoder().encode(
                ChatRequestPayload(message: text, conversation_id: currentConvId)
            )

            let (data, response) = try await session.data(for: request)
            guard let httpResp = response as? HTTPURLResponse, (200...299).contains(httpResp.statusCode) else {
                throw URLError(.badServerResponse)
            }

            let decoded = try JSONDecoder().decode(ChatResponsePayload.self, from: data)
            let reply = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !reply.isEmpty else {
                throw URLError(.cannotParseResponse)
            }

            guard conversationId == currentConvId else { return }
            messages.append(ChatMessage(role: .assistant, content: reply))
        } catch {
            guard conversationId == currentConvId else { return }
            errorMessage = "Couldn't reach Kitebase Support. Please try again."
            failedPrompt = text
        }
    }
}
