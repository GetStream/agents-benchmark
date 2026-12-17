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

struct ChatErrorState: Equatable {
    let message: String
    let lastPrompt: String
}

private struct ChatRequestBody: Encodable {
    let message: String
    let session_id: String
}

private struct ChatResponseBody: Decodable {
    let reply: String
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isLoading: Bool = false
    @Published var errorState: ChatErrorState? = nil

    private var sessionId: String = UUID().uuidString
    private var requestGeneration: Int = 0
    private let backendBaseURL: String
    private let urlSession: URLSession

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cleaned = envURL.isEmpty ? "http://localhost:8080" : envURL
        self.backendBaseURL = cleaned.hasSuffix("/") ? String(cleaned.dropLast()) : cleaned

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 150
        config.timeoutIntervalForResource = 150
        self.urlSession = URLSession(configuration: config)
    }

    var isThreadEmpty: Bool {
        messages.isEmpty && !isLoading && errorState == nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoading
    }

    func sendCurrentDraft() {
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
        guard let failed = errorState, !isLoading else { return }
        Task {
            await sendPrompt(failed.lastPrompt, isRetry: true)
        }
    }

    func startNewChat() {
        guard !isThreadEmpty else { return }
        requestGeneration += 1
        messages = []
        draft = ""
        isLoading = false
        errorState = nil
        sessionId = UUID().uuidString
    }

    private func sendPrompt(_ prompt: String, isRetry: Bool) async {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        requestGeneration += 1
        let gen = requestGeneration
        errorState = nil

        if !isRetry {
            messages.append(ChatMessage(role: .user, content: trimmed))
        }
        isLoading = true

        do {
            guard let url = URL(string: "\(backendBaseURL)/chat") else {
                throw URLError(.badURL)
            }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(
                ChatRequestBody(message: trimmed, session_id: sessionId)
            )

            let (data, response) = try await urlSession.data(for: request)
            guard gen == requestGeneration else { return }

            guard let httpResp = response as? HTTPURLResponse, (200...299).contains(httpResp.statusCode) else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                errorState = ChatErrorState(
                    message: "Support service returned HTTP \(code). Please try again.",
                    lastPrompt: trimmed
                )
                isLoading = false
                return
            }

            let decoded = try JSONDecoder().decode(ChatResponseBody.self, from: data)
            let reply = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !reply.isEmpty else {
                errorState = ChatErrorState(
                    message: "Received an empty response. Please try again.",
                    lastPrompt: trimmed
                )
                isLoading = false
                return
            }

            messages.append(ChatMessage(role: .assistant, content: reply))
            isLoading = false
        } catch {
            guard gen == requestGeneration else { return }
            errorState = ChatErrorState(
                message: "Unable to reach Kitebase Support. Please try again.",
                lastPrompt: trimmed
            )
            isLoading = false
        }
    }
}
