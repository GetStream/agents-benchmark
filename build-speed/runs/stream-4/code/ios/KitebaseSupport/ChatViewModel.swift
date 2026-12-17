import Foundation

struct ChatMessage: Identifiable, Equatable {
    let id: UUID
    let role: Role
    let text: String

    enum Role: Equatable {
        case user
        case assistant
    }

    init(id: UUID = UUID(), role: Role, text: String) {
        self.id = id
        self.role = role
        self.text = text
    }
}

struct StarterPrompt: Identifiable {
    let id = UUID()
    let category: String
    let prompt: String

    static let all: [StarterPrompt] = [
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

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil

    private var lastFailedPrompt: String? = nil
    private var conversationId: String = UUID().uuidString
    private let backendBaseURL: String
    private let session: URLSession

    init() {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        self.backendBaseURL = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)
    }

    var isEmpty: Bool {
        messages.isEmpty && !isLoading && errorMessage == nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoading
    }

    func startNewChat() {
        guard !isEmpty else { return }
        conversationId = UUID().uuidString
        messages = []
        draft = ""
        isLoading = false
        errorMessage = nil
        lastFailedPrompt = nil
    }

    func sendDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }
        draft = ""
        Task {
            await sendPrompt(text, isRetry: false)
        }
    }

    func sendStarter(_ prompt: String) {
        guard !isLoading else { return }
        Task {
            await sendPrompt(prompt, isRetry: false)
        }
    }

    func retryLastPrompt() {
        guard let prompt = lastFailedPrompt, !isLoading else { return }
        Task {
            await sendPrompt(prompt, isRetry: true)
        }
    }

    private func sendPrompt(_ text: String, isRetry: Bool) async {
        let activeConv = conversationId
        errorMessage = nil
        lastFailedPrompt = text

        if !isRetry {
            messages.append(ChatMessage(role: .user, text: text))
        }
        isLoading = true

        defer {
            if conversationId == activeConv {
                isLoading = false
            }
        }

        guard let url = URL(string: "\(backendBaseURL)/chat") else {
            if conversationId == activeConv {
                errorMessage = "Invalid backend URL configuration."
            }
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: String] = [
            "message": text,
            "conversation_id": activeConv,
        ]

        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, response) = try await session.data(for: request)
            guard conversationId == activeConv else { return }

            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                errorMessage = "We couldn't reach Kitebase Support right now. Please try again."
                return
            }

            struct ReplyPayload: Decodable {
                let reply: String
            }
            let decoded = try JSONDecoder().decode(ReplyPayload.self, from: data)
            let replyText = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !replyText.isEmpty else {
                errorMessage = "We received an empty reply. Please try again."
                return
            }

            messages.append(ChatMessage(role: .assistant, text: replyText))
            lastFailedPrompt = nil
        } catch {
            if conversationId == activeConv {
                errorMessage = "We couldn't reach Kitebase Support right now. Please try again."
            }
        }
    }
}
