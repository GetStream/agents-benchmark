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
    let id: String
    let eyebrow: String
    let prompt: String

    static let all: [StarterPrompt] = [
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
            id: "tracking",
            eyebrow: "ORDER TRACKING",
            prompt: "How do I track my Scribe order?"
        ),
    ]
}

private struct ChatRequestBody: Encodable {
    let message: String
}

private struct ChatResponseBody: Decodable {
    let reply: String
}

private struct ErrorResponseBody: Decodable {
    let error: String?
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil

    private var sessionId: String = UUID().uuidString
    private var lastPrompt: String? = nil
    private var requestToken: Int = 0
    private let backendBaseURL: String

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = (envURL?.isEmpty == false) ? envURL! : "http://localhost:8080"
        self.backendBaseURL = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
    }

    var isThreadEmpty: Bool {
        messages.isEmpty && !isLoading && errorMessage == nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoading
    }

    func sendCurrentDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }
        draft = ""
        Task {
            await performSend(text, isRetry: false)
        }
    }

    func sendPrompt(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isLoading else { return }
        Task {
            await performSend(trimmed, isRetry: false)
        }
    }

    func retryLastPrompt() {
        guard let prompt = lastPrompt, !isLoading else { return }
        Task {
            await performSend(prompt, isRetry: true)
        }
    }

    func resetChat() {
        requestToken += 1
        sessionId = UUID().uuidString
        messages = []
        draft = ""
        isLoading = false
        errorMessage = nil
        lastPrompt = nil
    }

    private func performSend(_ text: String, isRetry: Bool) async {
        requestToken += 1
        let currentToken = requestToken
        let currentSessionId = sessionId

        errorMessage = nil
        lastPrompt = text
        isLoading = true

        if !isRetry {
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
            request.setValue(currentSessionId, forHTTPHeaderField: "X-Session-Id")
            request.httpBody = try JSONEncoder().encode(ChatRequestBody(message: text))

            let (data, response) = try await URLSession.shared.data(for: request)

            guard currentToken == requestToken else { return }

            if let httpResp = response as? HTTPURLResponse, !(200...299).contains(httpResp.statusCode) {
                let serverMsg = (try? JSONDecoder().decode(ErrorResponseBody.self, from: data))?.error
                let detail = serverMsg?.isEmpty == false ? serverMsg! : "Request failed (HTTP \(httpResp.statusCode))"
                errorMessage = detail
                isLoading = false
                return
            }

            let decoded = try JSONDecoder().decode(ChatResponseBody.self, from: data)
            messages.append(ChatMessage(role: .assistant, content: decoded.reply))
            isLoading = false
        } catch {
            guard currentToken == requestToken else { return }
            errorMessage = error.localizedDescription.isEmpty
                ? "Unable to reach Kitebase Support right now."
                : error.localizedDescription
            isLoading = false
        }
    }
}
