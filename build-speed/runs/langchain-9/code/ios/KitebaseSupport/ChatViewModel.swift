import Foundation

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil
    @Published var lastFailedPrompt: String? = nil

    private var activeTask: Task<Void, Never>? = nil
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)
    }

    var backendURLString: String {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
    }

    var isEmpty: Bool {
        messages.isEmpty && !isLoading && errorMessage == nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoading
    }

    func sendCurrentDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }
        draft = ""
        send(text: text, appendUser: true)
    }

    func sendStarter(_ prompt: String) {
        send(text: prompt, appendUser: true)
    }

    func retryLast() {
        guard let prompt = lastFailedPrompt else { return }
        send(text: prompt, appendUser: false)
    }

    func resetConversation() {
        activeTask?.cancel()
        activeTask = nil
        messages = []
        draft = ""
        isLoading = false
        errorMessage = nil
        lastFailedPrompt = nil
    }

    private func send(text: String, appendUser: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isLoading else { return }

        errorMessage = nil
        lastFailedPrompt = nil

        if appendUser {
            messages.append(ChatMessage(role: .user, content: trimmed))
        }

        isLoading = true

        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let reply = try await self.fetchReply(for: trimmed)
                if Task.isCancelled { return }
                self.messages.append(ChatMessage(role: .assistant, content: reply))
                self.isLoading = false
            } catch is CancellationError {
                self.isLoading = false
            } catch {
                if Task.isCancelled { return }
                self.errorMessage = "Could not reach Kitebase Support. Please try again."
                self.lastFailedPrompt = trimmed
                self.isLoading = false
            }
        }
    }

    private func fetchReply(for message: String) async throws -> String {
        guard let url = URL(string: "\(backendURLString)/chat") else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["message": message])

        let (data, response) = try await session.data(for: request)
        guard let httpResp = response as? HTTPURLResponse, (200...299).contains(httpResp.statusCode) else {
            throw URLError(.badServerResponse)
        }

        struct ChatReplyPayload: Decodable {
            let reply: String
        }

        let decoded = try JSONDecoder().decode(ChatReplyPayload.self, from: data)
        let reply = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if reply.isEmpty {
            throw URLError(.cannotParseResponse)
        }
        return reply
    }
}
