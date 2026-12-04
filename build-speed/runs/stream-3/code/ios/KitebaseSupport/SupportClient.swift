import Foundation

/// Talks to the Kitebase support backend, whose URL comes from the BACKEND_URL launch
/// environment variable.
struct SupportClient {
    let baseURL: URL

    static func fromEnvironment() -> SupportClient {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n"))
        return SupportClient(baseURL: URL(string: trimmed) ?? URL(string: "http://localhost:8080")!)
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config)
    }()

    struct ChatError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    func ask(_ message: String) async throws -> String {
        var request = URLRequest(url: baseURL.appendingPathComponent("chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["message": message])

        let (data, response) = try await Self.session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let body = (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
        guard status == 200, let reply = body["reply"] else {
            throw ChatError(message: body["error"] ?? "The support service answered \(status).")
        }
        return reply
    }
}
