import Foundation
import SwiftUI

struct ChatMessage: Identifiable, Equatable {
    enum Role: Equatable {
        case user
        case assistant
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
    let id = UUID()
    let eyebrow: String
    let prompt: String
}

private struct ChatRequestPayload: Encodable {
    let message: String
    let session_id: String
}

private struct ChatResponsePayload: Decodable {
    let reply: String?
    let error: String?
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var lastFailedPrompt: String?

    private var sessionID: String = UUID().uuidString
    private var currentTask: Task<Void, Never>?

    let starterPrompts: [StarterPrompt] = [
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

    var hasConversation: Bool {
        !messages.isEmpty || isLoading || errorMessage != nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoading
    }

    private var backendBaseURL: String {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://127.0.0.1:21023"
        return raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    func sendCurrentDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }
        draft = ""
        send(text, appendUserMessage: true)
    }

    func sendStarter(_ prompt: String) {
        guard !isLoading else { return }
        draft = ""
        send(prompt, appendUserMessage: true)
    }

    func retryLast() {
        guard let prompt = lastFailedPrompt, !isLoading else { return }
        send(prompt, appendUserMessage: false)
    }

    func newChat() {
        guard hasConversation else { return }
        currentTask?.cancel()
        currentTask = nil
        sessionID = UUID().uuidString
        messages = []
        draft = ""
        isLoading = false
        errorMessage = nil
        lastFailedPrompt = nil
    }

    private func send(_ text: String, appendUserMessage: Bool) {
        errorMessage = nil
        lastFailedPrompt = nil

        if appendUserMessage {
            messages.append(ChatMessage(role: .user, text: text))
        }

        isLoading = true
        let activeSessionID = sessionID
        let endpointString = "\(backendBaseURL)/chat"

        currentTask?.cancel()
        currentTask = Task { [weak self] in
            guard let self else { return }
            do {
                guard let url = URL(string: endpointString) else {
                    throw URLError(.badURL)
                }

                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.timeoutInterval = 120
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(
                    ChatRequestPayload(message: text, session_id: activeSessionID)
                )

                let (data, response) = try await URLSession.shared.data(for: request)
                try Task.checkCancellation()

                guard let httpResponse = response as? HTTPURLResponse,
                      (200..<300).contains(httpResponse.statusCode) else {
                    throw URLError(.badServerResponse)
                }

                let decoded = try JSONDecoder().decode(ChatResponsePayload.self, from: data)
                let reply = (decoded.reply ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !reply.isEmpty else {
                    throw URLError(.cannotDecodeContentData)
                }

                if self.sessionID == activeSessionID {
                    self.messages.append(ChatMessage(role: .assistant, text: reply))
                    self.isLoading = false
                }
            } catch is CancellationError {
                return
            } catch {
                if self.sessionID == activeSessionID {
                    self.errorMessage = "Could not reach Kitebase Support. Please try again."
                    self.lastFailedPrompt = text
                    self.isLoading = false
                }
            }
        }
    }
}
