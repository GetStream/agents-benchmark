import Foundation

struct ChatMessage: Identifiable, Equatable {
    enum Role { case user, assistant, error }

    let id = UUID()
    let role: Role
    let text: String
}

/// Talks to the Go backend, which holds the Stream Agents session. Each launch is a new conversation.
@MainActor
final class ChatModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var pending = 0

    private let backendURL: URL
    private let session: URLSession

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let raw = environment["BACKEND_URL"].flatMap { $0.isEmpty ? nil : $0 } ?? "http://localhost:8080"
        backendURL = URL(string: raw) ?? URL(string: "http://localhost:8080")!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 180
        configuration.timeoutIntervalForResource = 200
        session = URLSession(configuration: configuration)
    }

    func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        messages.append(ChatMessage(role: .user, text: text))
        pending += 1
        Task {
            defer { pending -= 1 }
            do {
                let reply = try await ask(text)
                messages.append(ChatMessage(role: .assistant, text: reply))
            } catch {
                messages.append(ChatMessage(role: .error, text: "Sorry, something went wrong: \(error.localizedDescription)"))
            }
        }
    }

    private struct ChatRequest: Encodable { let message: String }
    private struct ChatResponse: Decodable { let reply: String?; let error: String? }

    private func ask(_ message: String) async throws -> String {
        var request = URLRequest(url: backendURL.appendingPathComponent("chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(ChatRequest(message: message))
        let (data, response) = try await session.data(for: request)
        let decoded = try? JSONDecoder().decode(ChatResponse.self, from: data)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 200, let reply = decoded?.reply {
            return reply
        }
        throw NSError(domain: "KitebaseSupport", code: status, userInfo: [
            NSLocalizedDescriptionKey: decoded?.error ?? "the support agent answered \(status)",
        ])
    }
}
