import Foundation

struct ChatMessage: Identifiable, Equatable {
    enum Role: Equatable {
        case user
        case assistant
        case error(retryPrompt: String)
    }

    let id: UUID
    let role: Role
    let text: String

    init(id: UUID = UUID(), role: Role, text: String) {
        self.id = id
        self.role = role
        self.text = text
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

private struct ErrorResponsePayload: Decodable {
    let error: String?
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isSending: Bool = false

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
            id: "orders",
            category: "ORDER TRACKING",
            prompt: "How do I track my Scribe order?"
        ),
    ]

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 180
        config.timeoutIntervalForResource = 180
        self.session = URLSession(configuration: config)
    }

    var backendBaseURL: String {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        return raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending
    }

    func startNewChat() {
        guard !messages.isEmpty else { return }
        conversationId = UUID().uuidString
        messages = []
        draft = ""
        isSending = false
    }

    func sendCurrentDraft() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }
        draft = ""
        sendPrompt(trimmed, isRetry: false)
    }

    func sendPrompt(_ rawText: String, isRetry: Bool = false) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }

        if isRetry {
            messages.removeAll {
                if case .error = $0.role { return true }
                return false
            }
        } else {
            messages.append(ChatMessage(role: .user, text: text))
        }

        let currentConv = conversationId
        isSending = true

        Task {
            do {
                let reply = try await performChatRequest(message: text, conversationId: currentConv)
                guard self.conversationId == currentConv else { return }
                self.messages.append(ChatMessage(role: .assistant, text: reply))
                self.isSending = false
            } catch {
                guard self.conversationId == currentConv else { return }
                let detail = error.localizedDescription.isEmpty
                    ? "Please try again."
                    : error.localizedDescription
                self.messages.append(
                    ChatMessage(
                        role: .error(retryPrompt: text),
                        text: "Couldn't reach Kitebase Support. \(detail)"
                    )
                )
                self.isSending = false
            }
        }
    }

    private func performChatRequest(message: String, conversationId: String) async throws -> String {
        guard let url = URL(string: "\(backendBaseURL)/chat") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            ChatRequestPayload(message: message, conversation_id: conversationId)
        )

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard (200..<300).contains(http.statusCode) else {
            if let errPayload = try? JSONDecoder().decode(ErrorResponsePayload.self, from: data),
               let msg = errPayload.error, !msg.isEmpty {
                throw NSError(domain: "KitebaseSupport", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
            }
            throw NSError(
                domain: "KitebaseSupport",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Server returned HTTP \(http.statusCode)"]
            )
        }

        let decoded = try JSONDecoder().decode(ChatResponsePayload.self, from: data)
        return decoded.reply
    }
}
