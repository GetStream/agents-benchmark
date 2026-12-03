import Foundation

struct ChatClient {
    enum ChatError: LocalizedError {
        case badStatus(Int, String?)
        case invalidResponse

        var errorDescription: String? {
            switch self {
            case let .badStatus(code, message):
                return message ?? "HTTP \(code)"
            case .invalidResponse:
                return "Invalid response from the server"
            }
        }
    }

    let baseURL: URL

    static func fromEnvironment() -> ChatClient {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        let trimmed = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        return ChatClient(baseURL: URL(string: trimmed) ?? URL(string: "http://localhost:8080")!)
    }

    func send(_ message: String) async throws -> String {
        var request = URLRequest(url: baseURL.appendingPathComponent("chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 180
        request.httpBody = try JSONEncoder().encode(["message": message])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ChatError.invalidResponse }
        let body = try? JSONDecoder().decode([String: String].self, from: data)
        guard http.statusCode == 200 else { throw ChatError.badStatus(http.statusCode, body?["error"]) }
        guard let reply = body?["reply"] else { throw ChatError.invalidResponse }
        return reply
    }
}
