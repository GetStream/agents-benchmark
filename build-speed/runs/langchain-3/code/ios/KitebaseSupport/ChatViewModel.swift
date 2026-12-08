import Foundation

struct ChatMessage: Identifiable, Equatable {
    enum Role: String, Codable {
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
    let eyebrow: String
    let prompt: String

    static let defaults: [StarterPrompt] = [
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

private struct ChatAPIHistoryItem: Codable {
    let role: String
    let content: String
}

private struct ChatAPIRequest: Codable {
    let message: String
    let history: [ChatAPIHistoryItem]?
}

private struct ChatAPIResponse: Codable {
    let reply: String
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isSending: Bool = false
    @Published var errorMessage: String?
    @Published var lastFailedPrompt: String?

    private var currentTask: Task<Void, Never>?

    var isEmpty: Bool {
        messages.isEmpty && !isSending && errorMessage == nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending
    }

    private var backendBaseURL: String {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let raw = envURL.isEmpty ? "http://127.0.0.1:8080" : envURL
        return raw.hasSuffix("/") ? String(raw.dropLast()) : raw
    }

    func sendCurrentDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        draft = ""
        send(text: text, isRetry: false)
    }

    func sendStarter(_ prompt: StarterPrompt) {
        guard !isSending else { return }
        send(text: prompt.prompt, isRetry: false)
    }

    func retryLast() {
        guard let prompt = lastFailedPrompt, !isSending else { return }
        send(text: prompt, isRetry: true)
    }

    func resetConversation() {
        currentTask?.cancel()
        currentTask = nil
        messages = []
        draft = ""
        isSending = false
        errorMessage = nil
        lastFailedPrompt = nil
    }

    private func send(text: String, isRetry: Bool) {
        let priorMessages = messages
        if !isRetry {
            messages.append(ChatMessage(role: .user, content: text))
        }

        errorMessage = nil
        lastFailedPrompt = nil
        isSending = true

        let historyItems: [ChatAPIHistoryItem]
        if isRetry {
            let sliced = priorMessages.dropLast()
            historyItems = sliced.map { ChatAPIHistoryItem(role: $0.role.rawValue, content: $0.content) }
        } else {
            historyItems = priorMessages.map { ChatAPIHistoryItem(role: $0.role.rawValue, content: $0.content) }
        }

        let endpointString = "\(backendBaseURL)/chat"

        currentTask = Task { [weak self] in
            guard let self else { return }
            do {
                guard let url = URL(string: endpointString) else {
                    throw URLError(.badURL)
                }

                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.timeoutInterval = 115

                let payload = ChatAPIRequest(
                    message: text,
                    history: historyItems.isEmpty ? nil : historyItems
                )
                request.httpBody = try JSONEncoder().encode(payload)

                let (data, response) = try await URLSession.shared.data(for: request)
                if Task.isCancelled { return }

                guard let httpResponse = response as? HTTPURLResponse,
                      (200..<300).contains(httpResponse.statusCode) else {
                    throw URLError(.badServerResponse)
                }

                let decoded = try JSONDecoder().decode(ChatAPIResponse.self, from: data)
                let reply = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !reply.isEmpty else {
                    throw URLError(.cannotParseResponse)
                }

                self.messages.append(ChatMessage(role: .assistant, content: reply))
                self.isSending = false
            } catch {
                if Task.isCancelled { return }
                self.errorMessage = "We couldn't reach Kitebase Support right now. Please try again."
                self.lastFailedPrompt = text
                self.isSending = false
            }
        }
    }
}
