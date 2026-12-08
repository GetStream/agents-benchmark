import Foundation
import SwiftUI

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

    static let defaults: [StarterPrompt] = [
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
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isThinking: Bool = false
    @Published var errorPrompt: String? = nil
    @Published var errorMessage: String? = nil

    private var conversationID: String = UUID().uuidString
    private var activeTask: Task<Void, Never>?
    private let session: URLSession
    private let backendBaseURL: String

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)

        let rawURL = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        self.backendBaseURL = rawURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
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
        send(text, isRetry: false)
    }

    func sendStarter(_ prompt: StarterPrompt) {
        guard !isThinking else { return }
        send(prompt.prompt, isRetry: false)
    }

    func retryLastPrompt() {
        guard let prompt = errorPrompt, !isThinking else { return }
        send(prompt, isRetry: true)
    }

    func startNewChat() {
        guard !isEmpty else { return }
        activeTask?.cancel()
        activeTask = nil
        messages = []
        draft = ""
        isThinking = false
        errorPrompt = nil
        errorMessage = nil
        conversationID = UUID().uuidString
    }

    private func send(_ text: String, isRetry: Bool) {
        errorPrompt = nil
        errorMessage = nil
        if !isRetry {
            messages.append(ChatMessage(role: .user, content: text))
        }
        isThinking = true

        let convID = conversationID
        let endpoint = "\(backendBaseURL)/chat"

        activeTask?.cancel()
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let reply = try await self.performChatRequest(
                    endpoint: endpoint,
                    message: text,
                    conversationID: convID
                )
                guard !Task.isCancelled else { return }
                self.messages.append(ChatMessage(role: .assistant, content: reply))
                self.isThinking = false
            } catch {
                guard !Task.isCancelled else { return }
                self.isThinking = false
                self.errorPrompt = text
                self.errorMessage = "Could not reach Kitebase Support. Please try again."
            }
        }
    }

    private nonisolated func performChatRequest(
        endpoint: String,
        message: String,
        conversationID: String
    ) async throws -> String {
        guard let url = URL(string: endpoint) else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        struct RequestPayload: Encodable {
            let message: String
            let conversation_id: String
        }
        struct ResponsePayload: Decodable {
            let reply: String
        }

        request.httpBody = try JSONEncoder().encode(
            RequestPayload(message: message, conversation_id: conversationID)
        )

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let decoded = try JSONDecoder().decode(ResponsePayload.self, from: data)
        return decoded.reply
    }
}
