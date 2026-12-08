import Foundation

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
    let category: String
    let prompt: String
}

struct ChatErrorState: Equatable {
    let message: String
    let lastPrompt: String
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
    @Published var isThinking: Bool = false
    @Published var errorState: ChatErrorState? = nil

    static let starterPrompts: [StarterPrompt] = [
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

    private var sessionID: String = UUID().uuidString
    private var requestCounter: Int = 0
    private let backendBaseURL: String
    private let urlSession: URLSession

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        self.backendBaseURL = envURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 120
        self.urlSession = URLSession(configuration: config)
    }

    var isEmpty: Bool {
        messages.isEmpty && !isThinking && errorState == nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isThinking
    }

    func sendCurrentDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking else { return }
        draft = ""
        send(text, isRetry: false)
    }

    func sendStarter(_ prompt: String) {
        guard !isThinking else { return }
        send(prompt, isRetry: false)
    }

    func retryLastError() {
        guard let lastPrompt = errorState?.lastPrompt, !isThinking else { return }
        send(lastPrompt, isRetry: true)
    }

    func startNewChat() {
        let previousSession = sessionID
        requestCounter += 1
        messages = []
        draft = ""
        isThinking = false
        errorState = nil
        sessionID = UUID().uuidString

        guard let url = URL(string: "\(backendBaseURL)/chat/\(previousSession)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        Task.detached { [urlSession] in
            _ = try? await urlSession.data(for: req)
        }
    }

    private func send(_ text: String, isRetry: Bool) {
        requestCounter += 1
        let currentRequest = requestCounter
        let currentSession = sessionID

        errorState = nil
        if !isRetry {
            messages.append(ChatMessage(role: .user, text: text))
        }
        isThinking = true

        Task {
            do {
                let reply = try await performChatRequest(message: text, sessionID: currentSession)
                guard requestCounter == currentRequest else { return }
                messages.append(ChatMessage(role: .assistant, text: reply))
                isThinking = false
            } catch {
                guard requestCounter == currentRequest else { return }
                errorState = ChatErrorState(
                    message: error.localizedDescription,
                    lastPrompt: text
                )
                isThinking = false
            }
        }
    }

    private func performChatRequest(message: String, sessionID: String) async throws -> String {
        guard let url = URL(string: "\(backendBaseURL)/chat") else {
            throw NSError(domain: "KitebaseSupport", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Invalid backend URL"
            ])
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            ChatRequestPayload(message: message, session_id: sessionID)
        )

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "KitebaseSupport", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "Invalid server response"
            ])
        }

        let decoded = try? JSONDecoder().decode(ChatResponsePayload.self, from: data)
        if !(200...299).contains(http.statusCode) {
            let detail = decoded?.error ?? "Server returned status \(http.statusCode)"
            throw NSError(domain: "KitebaseSupport", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: detail
            ])
        }

        let reply = (decoded?.reply ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else {
            throw NSError(domain: "KitebaseSupport", code: -3, userInfo: [
                NSLocalizedDescriptionKey: "Empty response from Kitebase Support"
            ])
        }
        return reply
    }
}
