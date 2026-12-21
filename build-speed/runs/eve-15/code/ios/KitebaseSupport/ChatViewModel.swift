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
}

struct ChatErrorInfo: Equatable {
    let message: String
    let lastPrompt: String
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isLoading: Bool = false
    @Published var errorInfo: ChatErrorInfo? = nil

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

    private var requestSeq: Int = 0
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)
    }

    var isEmpty: Bool {
        messages.isEmpty && !isLoading && errorInfo == nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoading
    }

    private var backendURLString: String {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        return raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(
            of: "/+$",
            with: "",
            options: .regularExpression
        )
    }

    func sendDraft() {
        let text = draft
        sendMessage(text, appendUserMessage: true)
    }

    func sendStarter(_ prompt: String) {
        sendMessage(prompt, appendUserMessage: true)
    }

    func retryLast() {
        guard let err = errorInfo else { return }
        sendMessage(err.lastPrompt, appendUserMessage: false)
    }

    func startNewChat() {
        requestSeq += 1
        messages = []
        draft = ""
        isLoading = false
        errorInfo = nil
    }

    private func sendMessage(_ rawText: String, appendUserMessage: Bool) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }

        requestSeq += 1
        let seq = requestSeq
        errorInfo = nil

        if appendUserMessage {
            messages.append(ChatMessage(role: .user, content: text))
        }
        draft = ""
        isLoading = true

        Task {
            await performRequest(text: text, seq: seq)
        }
    }

    private func performRequest(text: String, seq: Int) async {
        guard let url = URL(string: "\(backendURLString)/chat") else {
            if requestSeq == seq {
                isLoading = false
                errorInfo = ChatErrorInfo(message: "Invalid backend URL.", lastPrompt: text)
            }
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let body = try JSONEncoder().encode(["message": text])
            request.httpBody = body

            let (data, response) = try await session.data(for: request)
            guard requestSeq == seq else { return }

            guard let httpResponse = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }

            if !(200...299).contains(httpResponse.statusCode) {
                var errMsg = "Request failed (\(httpResponse.statusCode))"
                if let parsed = try? JSONDecoder().decode([String: String].self, from: data),
                   let detail = parsed["error"], !detail.isEmpty {
                    errMsg = detail
                }
                throw NSError(
                    domain: "KitebaseSupport",
                    code: httpResponse.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: errMsg]
                )
            }

            let decoded = try JSONDecoder().decode(ChatReplyPayload.self, from: data)
            let replyText = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
            messages.append(
                ChatMessage(
                    role: .assistant,
                    content: replyText.isEmpty ? "Sorry, I did not receive a response." : replyText
                )
            )
            isLoading = false
        } catch {
            guard requestSeq == seq else { return }
            isLoading = false
            errorInfo = ChatErrorInfo(
                message: error.localizedDescription,
                lastPrompt: text
            )
        }
    }
}

private struct ChatReplyPayload: Decodable {
    let reply: String
}
