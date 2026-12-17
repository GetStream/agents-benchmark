import Foundation

struct ChatMessage: Identifiable, Equatable {
    enum Role {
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
    let eyebrow: String
    let prompt: String
}

private struct ChatRequestBody: Encodable {
    let message: String
    let session_id: String
}

private struct ChatResponseBody: Decodable {
    let reply: String?
    let session_id: String?
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isThinking: Bool = false
    @Published var errorMessage: String? = nil

    private var sessionID: String? = nil
    private var lastPrompt: String? = nil
    private var conversationEpoch: Int = 0

    let starterPrompts: [StarterPrompt] = [
        StarterPrompt(
            id: "plans",
            eyebrow: "PLANS & BILLING",
            prompt: "Compare Kitebase Free, Team, and Business plans"
        ),
        StarterPrompt(
            id: "scribe",
            eyebrow: "KITEBASE SCRIBE",
            prompt: "What comes in the box with the Kitebase Scribe?"
        ),
        StarterPrompt(
            id: "orders",
            eyebrow: "ORDER TRACKING",
            prompt: "How do I track my Scribe order?"
        ),
    ]

    var backendBaseURL: String {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        return raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isThinking
    }

    var hasConversation: Bool {
        !messages.isEmpty || isThinking || errorMessage != nil
    }

    func sendDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        draft = ""
        Task {
            await send(text: text, isRetry: false)
        }
    }

    func sendStarter(_ prompt: String) {
        guard !isThinking else { return }
        Task {
            await send(text: prompt, isRetry: false)
        }
    }

    func retryLast() {
        guard let prompt = lastPrompt, !isThinking else { return }
        Task {
            await send(text: prompt, isRetry: true)
        }
    }

    func newChat() {
        let oldSessionID = sessionID
        conversationEpoch += 1
        sessionID = nil
        lastPrompt = nil
        messages = []
        draft = ""
        isThinking = false
        errorMessage = nil

        if let oldSessionID,
           let encoded = oldSessionID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
           let url = URL(string: "\(backendBaseURL)/sessions/\(encoded)") {
            var req = URLRequest(url: url)
            req.httpMethod = "DELETE"
            Task.detached {
                _ = try? await URLSession.shared.data(for: req)
            }
        }
    }

    private func send(text: String, isRetry: Bool) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let epoch = conversationEpoch
        errorMessage = nil
        lastPrompt = trimmed

        if !isRetry {
            messages.append(ChatMessage(role: .user, content: trimmed))
        }
        isThinking = true

        do {
            guard let url = URL(string: "\(backendBaseURL)/chat") else {
                throw URLError(.badURL)
            }

            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.timeoutInterval = 120
            request.httpBody = try JSONEncoder().encode(
                ChatRequestBody(message: trimmed, session_id: sessionID ?? "new")
            )

            let (data, response) = try await URLSession.shared.data(for: request)
            guard epoch == conversationEpoch else { return }

            guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                throw URLError(.badServerResponse)
            }

            let decoded = try JSONDecoder().decode(ChatResponseBody.self, from: data)
            if let returnedSession = decoded.session_id, !returnedSession.isEmpty {
                sessionID = returnedSession
            }

            let reply = (decoded.reply ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !reply.isEmpty else {
                throw URLError(.cannotParseResponse)
            }

            messages.append(ChatMessage(role: .assistant, content: reply))
            lastPrompt = nil
            isThinking = false
        } catch {
            guard epoch == conversationEpoch else { return }
            isThinking = false
            errorMessage = "Something went wrong reaching Kitebase Support. Please try again."
        }
    }
}
