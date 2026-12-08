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
    let id: String
    let category: String
    let prompt: String
}

private struct ChatAPIRequest: Encodable {
    let message: String
}

private struct ChatAPIResponse: Decodable {
    let reply: String
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isThinking: Bool = false
    @Published var errorMessage: String? = nil

    private var lastPrompt: String? = nil
    private var activeTask: Task<Void, Never>? = nil
    private let session: URLSession

    let starterPrompts: [StarterPromptItem] = [
        StarterPromptItem(
            id: "plans",
            category: "PLANS & BILLING",
            prompt: "Compare Kitebase Free, Team, and Business plans"
        ),
        StarterPromptItem(
            id: "scribe",
            category: "KITEBASE SCRIBE",
            prompt: "What comes in the box with the Kitebase Scribe?"
        ),
        StarterPromptItem(
            id: "orders",
            category: "ORDER TRACKING",
            prompt: "How do I track my Scribe order?"
        ),
    ]

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)
    }

    var isEmpty: Bool {
        messages.isEmpty && !isThinking && errorMessage == nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isThinking
    }

    private var backendBaseURL: String {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        return raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    func sendCurrentDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        draft = ""
        send(text, appendUserMessage: true)
    }

    func sendStarter(_ prompt: String) {
        guard !isThinking else { return }
        draft = ""
        send(prompt, appendUserMessage: true)
    }

    func retry() {
        guard let prompt = lastPrompt, !isThinking else { return }
        send(prompt, appendUserMessage: false)
    }

    func newChat() {
        activeTask?.cancel()
        activeTask = nil
        messages = []
        draft = ""
        isThinking = false
        errorMessage = nil
        lastPrompt = nil
    }

    private func send(_ text: String, appendUserMessage: Bool) {
        if appendUserMessage {
            messages.append(ChatMessage(role: .user, content: text))
        }
        errorMessage = nil
        lastPrompt = text
        isThinking = true

        activeTask?.cancel()
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let reply = try await self.postChat(message: text)
                guard !Task.isCancelled else { return }
                self.messages.append(ChatMessage(role: .assistant, content: reply))
                self.isThinking = false
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = "Could not reach Kitebase Support. Please try again."
                self.isThinking = false
            }
        }
    }

    private func postChat(message: String) async throws -> String {
        guard let url = URL(string: "\(backendBaseURL)/chat") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(ChatAPIRequest(message: message))

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let decoded = try JSONDecoder().decode(ChatAPIResponse.self, from: data)
        return decoded.reply
    }
}
