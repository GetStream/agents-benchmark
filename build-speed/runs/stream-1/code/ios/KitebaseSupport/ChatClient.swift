import Foundation

struct ChatTurn: Codable {
    let role: String
    let text: String
}

/// Talks to the Go backend, whose URL comes from the BACKEND_URL launch environment variable.
struct ChatClient {
    let baseURL: URL

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let configured = environment["BACKEND_URL"] ?? "http://localhost:8080"
        baseURL = URL(string: configured) ?? URL(string: "http://localhost:8080")!
    }

    private struct Request: Encodable {
        let message: String
        let history: [ChatTurn]
    }

    private struct Response: Decodable {
        let reply: String?
        let error: String?
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 400
        configuration.timeoutIntervalForResource = 400
        return URLSession(configuration: configuration)
    }()

    func send(_ message: String, history: [ChatTurn]) async throws -> String {
        var request = URLRequest(url: baseURL.appendingPathComponent("chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Request(message: message, history: history))

        let (data, response) = try await Self.session.data(for: request)
        let decoded = try? JSONDecoder().decode(Response.self, from: data)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, let reply = decoded?.reply else {
            throw URLError(.badServerResponse)
        }
        return reply
    }
}
