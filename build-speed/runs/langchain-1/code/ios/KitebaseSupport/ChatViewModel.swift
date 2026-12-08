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
    let id = UUID()
    let eyebrow: String
    let prompt: String
}

private struct ChatAPIRequest: Encodable {
    let message: String
    let conversation_id: String
}

private struct ChatAPIResponse: Decodable {
    let reply: String
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil

    private var failedPrompt: String? = nil
    private var conversationId: String = UUID().uuidString
    private let backendURLString: String

    static let starterPrompts: [StarterPrompt] = [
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

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let envURL, !envURL.isEmpty {
            self.backendURLString = envURL.hasSuffix("/") ? String(envURL.dropLast()) : envURL
        } else {
            self.backendURLString = "http://localhost:8080"
        }
    }

    var isEmpty: Bool {
        messages.isEmpty && !isLoading && errorMessage == nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoading
    }

    func sendDraft() {
        let text = draft
        draft = ""
        send(text: text, isRetry: false)
    }

    func sendStarter(_ prompt: String) {
        send(text: prompt, isRetry: false)
    }

    func retryLast() {
        guard let prompt = failedPrompt else { return }
        send(text: prompt, isRetry: true)
    }

    func newChat() {
        conversationId = UUID().uuidString
        messages = []
        draft = ""
        isLoading = false
        errorMessage = nil
        failedPrompt = nil
    }

    private func send(text: String, isRetry: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isLoading else { return }

        let activeConvId = conversationId
        errorMessage = nil
        failedPrompt = nil

        if !isRetry {
            messages.append(ChatMessage(role: .user, content: trimmed))
        }
        isLoading = true

        Task {
            do {
                let reply = try await performChatRequest(message: trimmed, conversationId: activeConvId)
                guard self.conversationId == activeConvId else { return }
                self.messages.append(ChatMessage(role: .assistant, content: reply))
                self.isLoading = false
            } catch {
                guard self.conversationId == activeConvId else { return }
                self.errorMessage = "Something went wrong while contacting Kitebase Support. Please try again."
                self.failedPrompt = trimmed
                self.isLoading = false
            }
        }
    }

    private func performChatRequest(message: String, conversationId: String) async throws -> String {
        guard let url = URL(string: "\(backendURLString)/chat") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 120
        request.httpBody = try JSONEncoder().encode(
            ChatAPIRequest(message: message, conversation_id: conversationId)
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResp = response as? HTTPURLResponse, (200...299).contains(httpResp.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let decoded = try JSONDecoder().decode(ChatAPIResponse.self, from: data)
        let reply = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else {
            throw URLError(.cannotParseResponse)
        }
        return reply
    }
}
