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

struct ChatErrorState: Equatable {
    let message: String
    let retryPrompt: String
}

struct StarterPrompt: Identifiable {
    let id: String
    let eyebrow: String
    let prompt: String
}

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isThinking: Bool = false
    @Published var errorState: ChatErrorState? = nil

    private var sessionId: String? = nil
    private var requestSeq: Int = 0
    private let backendURL: URL

    static let starters: [StarterPrompt] = [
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

    init() {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let urlString = (raw?.isEmpty == false ? raw! : "http://127.0.0.1:8080")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.backendURL = URL(string: urlString) ?? URL(string: "http://127.0.0.1:8080")!
    }

    var isEmpty: Bool {
        messages.isEmpty && !isThinking && errorState == nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isThinking
    }

    func newChat() {
        guard !isEmpty else { return }
        requestSeq += 1
        messages = []
        draft = ""
        isThinking = false
        errorState = nil
        sessionId = nil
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

    func retryLast() {
        guard let err = errorState, !isThinking else { return }
        send(err.retryPrompt, isRetry: true)
    }

    private func send(_ text: String, isRetry: Bool) {
        requestSeq += 1
        let seq = requestSeq

        errorState = nil
        if !isRetry {
            messages.append(ChatMessage(role: .user, text: text))
        }
        isThinking = true

        let currentSessionId = sessionId
        let endpoint = backendURL.appendingPathComponent("chat")

        Task {
            do {
                var request = URLRequest(url: endpoint)
                request.httpMethod = "POST"
                request.timeoutInterval = 120
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                if let sid = currentSessionId {
                    request.setValue(sid, forHTTPHeaderField: "X-Session-Id")
                }

                struct Payload: Encodable { let message: String }
                request.httpBody = try JSONEncoder().encode(Payload(message: text))

                let (data, response) = try await URLSession.shared.data(for: request)
                guard seq == self.requestSeq else { return }

                guard let http = response as? HTTPURLResponse else {
                    throw URLError(.badServerResponse)
                }

                if !(200...299).contains(http.statusCode) {
                    struct ErrBody: Decodable { let error: String? }
                    let serverErr = (try? JSONDecoder().decode(ErrBody.self, from: data))?.error
                    throw NSError(
                        domain: "KitebaseSupport",
                        code: http.statusCode,
                        userInfo: [
                            NSLocalizedDescriptionKey: serverErr ?? "Could not reach Kitebase Support. Please try again."
                        ]
                    )
                }

                if let nextSid = http.value(forHTTPHeaderField: "X-Session-Id"), !nextSid.isEmpty {
                    self.sessionId = nextSid
                }

                struct ReplyBody: Decodable { let reply: String }
                let decoded = try JSONDecoder().decode(ReplyBody.self, from: data)
                let replyText = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !replyText.isEmpty else {
                    throw NSError(
                        domain: "KitebaseSupport",
                        code: -1,
                        userInfo: [NSLocalizedDescriptionKey: "Empty response from Kitebase Support."]
                    )
                }

                self.messages.append(ChatMessage(role: .assistant, text: replyText))
                self.isThinking = false
            } catch {
                guard seq == self.requestSeq else { return }
                self.isThinking = false
                self.errorState = ChatErrorState(
                    message: error.localizedDescription,
                    retryPrompt: text
                )
            }
        }
    }
}
