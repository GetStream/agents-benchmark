import Foundation

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isLoading: Bool = false

    private var requestToken: Int = 0
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)
    }

    var backendBaseURL: String {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "http://localhost:8080"
        }
        return trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoading
    }

    func startNewChat() {
        requestToken += 1
        messages = []
        draft = ""
        isLoading = false
    }

    func sendCurrentDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }
        draft = ""
        send(text: text, isRetry: false)
    }

    func sendPrompt(_ prompt: String) {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }
        draft = ""
        send(text: text, isRetry: false)
    }

    func retry(prompt: String) {
        guard !isLoading else { return }
        send(text: prompt, isRetry: true)
    }

    private func send(text: String, isRetry: Bool) {
        requestToken += 1
        let token = requestToken
        isLoading = true

        if isRetry {
            if let last = messages.last, case .error = last.role {
                messages.removeLast()
            }
        } else {
            messages.append(ChatMessage(role: .user, content: text))
        }

        Task {
            do {
                let reply = try await performChatRequest(message: text)
                guard token == self.requestToken else { return }
                self.messages.append(ChatMessage(role: .assistant, content: reply))
                self.isLoading = false
            } catch {
                guard token == self.requestToken else { return }
                self.messages.append(
                    ChatMessage(
                        role: .error(retryPrompt: text),
                        content: "Couldn't reach Kitebase Support right now. Please try again."
                    )
                )
                self.isLoading = false
            }
        }
    }

    private struct ChatRequestBody: Encodable {
        let message: String
    }

    private struct ChatResponseBody: Decodable {
        let reply: String
    }

    private func performChatRequest(message: String) async throws -> String {
        guard let url = URL(string: "\(backendBaseURL)/chat") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(ChatRequestBody(message: message))

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode)
        else {
            throw URLError(.badServerResponse)
        }
        let decoded = try JSONDecoder().decode(ChatResponseBody.self, from: data)
        return decoded.reply
    }
}
