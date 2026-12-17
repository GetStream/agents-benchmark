import Foundation

struct ChatMessage: Identifiable, Equatable {
    enum Role {
        case user
        case assistant
    }

    let id = UUID()
    let role: Role
    let content: String
}

struct StarterPrompt: Identifiable {
    let id = UUID()
    let eyebrow: String
    let prompt: String

    static let all: [StarterPrompt] = [
        StarterPrompt(
            eyebrow: "PLANS & BILLING",
            prompt: "Compare Kitebase Free, Team, and Business plans"
        ),
        StarterPrompt(
            eyebrow: "KITEBASE SCRIBE",
            prompt: "What comes in the box with the Kitebase Scribe?"
        ),
        StarterPrompt(
            eyebrow: "ORDER TRACKING",
            prompt: "How do I track my Scribe order?"
        ),
    ]
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var lastFailedPrompt: String?

    private var sessionId: String?
    private var activeRunToken = UUID()
    private let backendBaseURL: String

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://127.0.0.1:21333"
        self.backendBaseURL = envURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoading
    }

    var isThreadEmpty: Bool {
        messages.isEmpty && !isLoading && errorMessage == nil
    }

    func sendDraft() {
        let text = draft
        draft = ""
        sendPrompt(text, appendUserMessage: true)
    }

    func sendStarter(_ starter: StarterPrompt) {
        sendPrompt(starter.prompt, appendUserMessage: true)
    }

    func retryLast() {
        guard let prompt = lastFailedPrompt else { return }
        sendPrompt(prompt, appendUserMessage: false)
    }

    func resetChat() {
        activeRunToken = UUID()
        sessionId = nil
        messages = []
        draft = ""
        isLoading = false
        errorMessage = nil
        lastFailedPrompt = nil
    }

    private func sendPrompt(_ rawText: String, appendUserMessage: Bool) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isLoading else { return }

        let token = UUID()
        activeRunToken = token
        errorMessage = nil
        lastFailedPrompt = nil

        if appendUserMessage {
            messages.append(ChatMessage(role: .user, content: trimmed))
        }
        isLoading = true

        Task {
            do {
                let (reply, newSessionId) = try await performChatRequest(message: trimmed, sessionId: sessionId)
                guard activeRunToken == token else { return }
                if let newSessionId, !newSessionId.isEmpty {
                    self.sessionId = newSessionId
                }
                self.messages.append(ChatMessage(role: .assistant, content: reply))
                self.isLoading = false
            } catch {
                guard activeRunToken == token else { return }
                self.isLoading = false
                self.errorMessage = "We couldn't reach Kitebase Support. Please try again."
                self.lastFailedPrompt = trimmed
            }
        }
    }

    private func performChatRequest(message: String, sessionId: String?) async throws -> (String, String?) {
        guard let url = URL(string: "\(backendBaseURL)/chat") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "X-Keep-Session")
        if let sessionId, !sessionId.isEmpty {
            request.setValue(sessionId, forHTTPHeaderField: "X-Session-Id")
        }

        let body = ["message": message]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResp = response as? HTTPURLResponse, (200..<300).contains(httpResp.statusCode) else {
            throw URLError(.badServerResponse)
        }

        struct ChatReply: Decodable {
            let reply: String
        }

        let decoded = try JSONDecoder().decode(ChatReply.self, from: data)
        let replyText = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !replyText.isEmpty else {
            throw URLError(.cannotParseResponse)
        }

        let returnedSession = httpResp.value(forHTTPHeaderField: "X-Session-Id")
        return (replyText, returnedSession)
    }
}
