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
    let id = UUID()
    let eyebrow: String
    let prompt: String
}

struct ChatErrorState: Equatable {
    let message: String
    let retryPrompt: String
}

@MainActor
final class ChatViewModel: ObservableObject {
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

    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isThinking: Bool = false
    @Published var errorState: ChatErrorState?

    private var sessionId: String = UUID().uuidString
    private var currentTask: Task<Void, Never>?

    private let backendBaseURL: String

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !envURL.isEmpty {
            self.backendBaseURL = envURL.hasSuffix("/") ? String(envURL.dropLast()) : envURL
        } else {
            self.backendBaseURL = "http://localhost:8080"
        }
    }

    var isEmpty: Bool {
        messages.isEmpty && !isThinking && errorState == nil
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

    func sendStarter(_ prompt: String) {
        guard !isThinking else { return }
        draft = ""
        send(prompt, isRetry: false)
    }

    func retryLastError() {
        guard let prompt = errorState?.retryPrompt, !isThinking else { return }
        send(prompt, isRetry: true)
    }

    func startNewChat() {
        currentTask?.cancel()
        currentTask = nil
        sessionId = UUID().uuidString
        messages = []
        draft = ""
        isThinking = false
        errorState = nil
    }

    private func send(_ text: String, isRetry: Bool) {
        let activeSession = sessionId
        errorState = nil

        if !isRetry {
            messages.append(ChatMessage(role: .user, content: text))
        }

        isThinking = true
        currentTask?.cancel()
        currentTask = Task { [weak self] in
            guard let self else { return }
            do {
                let reply = try await self.postChat(message: text, sessionId: activeSession)
                guard !Task.isCancelled, self.sessionId == activeSession else { return }
                self.messages.append(ChatMessage(role: .assistant, content: reply))
                self.isThinking = false
            } catch {
                guard !Task.isCancelled, self.sessionId == activeSession else { return }
                self.isThinking = false
                self.errorState = ChatErrorState(
                    message: "Could not reach Kitebase Support. Please try again.",
                    retryPrompt: text
                )
            }
        }
    }

    private func postChat(message: String, sessionId: String) async throws -> String {
        guard let url = URL(string: "\(backendBaseURL)/chat") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: String] = [
            "message": message,
            "session_id": sessionId,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResp = response as? HTTPURLResponse, httpResp.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }

        struct ChatAPIResponse: Decodable {
            let reply: String
        }
        let decoded = try JSONDecoder().decode(ChatAPIResponse.self, from: data)
        let trimmed = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw URLError(.cannotParseResponse)
        }
        return trimmed
    }
}
