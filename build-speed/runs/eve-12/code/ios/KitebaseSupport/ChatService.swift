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

struct ChatErrorState: Equatable {
    let message: String
    let failedPrompt: String
}

enum ChatServiceError: LocalizedError {
    case invalidURL
    case httpStatus(Int)
    case emptyReply

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid backend URL"
        case .httpStatus(let code):
            return "Request failed (HTTP \(code))"
        case .emptyReply:
            return "Empty response from Kitebase Support"
        }
    }
}

final class ChatService {
    private let baseURLString: String
    private let session: URLSession

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = (envURL?.isEmpty == false) ? envURL! : "http://localhost:8080"
        self.baseURLString = resolved.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)
    }

    func send(message: String, sessionId: String) async throws -> (reply: String, nextSessionId: String?) {
        guard let url = URL(string: "\(baseURLString)/chat") else {
            throw ChatServiceError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(sessionId, forHTTPHeaderField: "X-Session-Id")
        request.httpBody = try JSONEncoder().encode(["message": message])

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ChatServiceError.httpStatus(0)
        }
        guard (200...299).contains(http.statusCode) else {
            throw ChatServiceError.httpStatus(http.statusCode)
        }

        struct ReplyPayload: Decodable {
            let reply: String
        }
        let decoded = try JSONDecoder().decode(ReplyPayload.self, from: data)
        let trimmed = decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ChatServiceError.emptyReply
        }

        let nextSessionId = http.value(forHTTPHeaderField: "X-Session-Id")
        return (trimmed, nextSessionId)
    }
}
