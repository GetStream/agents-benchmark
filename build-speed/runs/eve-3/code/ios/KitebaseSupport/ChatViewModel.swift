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
    let id = UUID()
    let category: String
    let prompt: String

    static let defaults: [StarterPrompt] = [
        StarterPrompt(
            category: "PLANS & BILLING",
            prompt: "Compare Kitebase Free, Team, and Business plans"
        ),
        StarterPrompt(
            category: "KITEBASE SCRIBE",
            prompt: "What comes in the box with the Kitebase Scribe?"
        ),
        StarterPrompt(
            category: "ORDER TRACKING",
            prompt: "How do I track my Scribe order?"
        ),
    ]
}

private struct ChatRequestPayload: Encodable {
    let message: String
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

    private var sessionId: String? = nil
    private var lastPrompt: String? = nil
    private var requestToken: Int = 0

    private let backendBaseURL: String

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let envURL, !envURL.isEmpty {
            self.backendBaseURL = envURL.hasSuffix("/") ? String(envURL.dropLast()) : envURL
        } else {
            self.backendBaseURL = "http://127.0.0.1:8080"
        }
    }

    var isEmpty: Bool {
        messages.isEmpty && !isThinking && errorMessage == nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isThinking
    }

    func sendDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        draft = ""
        Task {
            await dispatch(text, appendUserBubble: true)
        }
    }

    func sendStarter(_ prompt: String) {
        guard !isThinking else { return }
        draft = ""
        Task {
            await dispatch(prompt, appendUserBubble: true)
        }
    }

    func retry() {
        guard let lastPrompt, !isThinking else { return }
        Task {
            await dispatch(lastPrompt, appendUserBubble: false)
        }
    }

    func newChat() {
        guard !isEmpty else { return }
        requestToken += 1
        sessionId = nil
        lastPrompt = nil
        messages = []
        draft = ""
        isThinking = false
        errorMessage = nil
    }

    private func dispatch(_ text: String, appendUserBubble: Bool) async {
        requestToken += 1
        let currentToken = requestToken

        errorMessage = nil
        lastPrompt = text
        isThinking = true

        if appendUserBubble {
            messages.append(ChatMessage(role: .user, content: text))
        }

        do {
            guard let url = URL(string: "\(backendBaseURL)/chat") else {
                throw URLError(.badURL)
            }

            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 120
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("1", forHTTPHeaderField: "X-Keep-Session")
            if let sessionId {
                request.setValue(sessionId, forHTTPHeaderField: "X-Session-Id")
            }
            request.httpBody = try JSONEncoder().encode(ChatRequestPayload(message: text))

            let (data, response) = try await URLSession.shared.data(for: request)
            guard currentToken == requestToken else { return }

            guard let httpResponse = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }

            if let returnedSessionId = httpResponse.value(forHTTPHeaderField: "X-Session-Id"),
               !returnedSessionId.isEmpty {
                sessionId = returnedSessionId
            }

            guard (200...299).contains(httpResponse.statusCode) else {
                throw URLError(.badServerResponse)
            }

            let decoded = try JSONDecoder().decode(ChatResponsePayload.self, from: data)
            let reply = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !reply.isEmpty else {
                throw URLError(.cannotParseResponse)
            }

            messages.append(ChatMessage(role: .assistant, content: reply))
            isThinking = false
        } catch {
            guard currentToken == requestToken else { return }
            isThinking = false
            errorMessage = "We couldn't reach Kitebase Support. Please try again."
        }
    }
}
