import Foundation
import StreamAgentsCore

struct BackendTokenPayload: Decodable, Sendable {
    let apiKey: String
    let agentName: String
    let userId: String
    let token: String
}

enum BackendError: LocalizedError {
    case invalidURL(String)
    case badStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return "Invalid backend URL: \(url)"
        case .badStatus(let code):
            return "Support service returned status \(code)."
        }
    }
}

private final class TokenCache: @unchecked Sendable {
    private let lock = NSLock()
    private var initialToken: String?

    init(_ token: String) {
        self.initialToken = token
    }

    func takeInitial() -> String? {
        lock.lock()
        defer { lock.unlock() }
        let token = initialToken
        initialToken = nil
        return token
    }
}

@MainActor
final class SupportChatStore: ObservableObject {
    @Published var sessionState: AgentSessionState
    @Published var lastPrompt: String?

    private let backendBaseURL: String
    private var agentsClient: StreamAgents?
    private var activeAgentName: String = "kitebase-support-s15"
    private var activeUserID: String?

    init(backendURL: String? = nil) {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"]
        let resolved = (backendURL ?? envURL ?? "http://localhost:21153")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.backendBaseURL = resolved.isEmpty ? "http://localhost:21153" : resolved

        // Temporary placeholder replaced immediately with the lazy session state bound to self.
        self.sessionState = AgentSessionState.preview(status: .idle)
        self.sessionState = makeSessionState()
    }

    func send(_ rawText: String) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !sessionState.status.isBusy else { return }
        lastPrompt = trimmed
        sessionState.createResponse(trimmed)
    }

    func resetConversation() {
        let previous = sessionState
        lastPrompt = nil
        sessionState = makeSessionState()
        Task {
            await previous.close()
        }
    }

    func retry() {
        switch sessionState.status {
        case .error(_, _, let canRetry) where canRetry:
            sessionState.retry()
            return
        default:
            break
        }
        if case .failed = sessionState.connection {
            sessionState.retry()
            return
        }
        if let lastPrompt {
            sessionState.createResponse(lastPrompt)
        }
    }

    func shutdown() async {
        await sessionState.close()
    }

    private func makeSessionState() -> AgentSessionState {
        AgentSessionState.create(closeOnDispose: true, startsImmediately: false) { [weak self] in
            guard let self else {
                throw CancellationError()
            }
            return try await self.openIncognitoSession()
        }
    }

    private func openIncognitoSession() async throws -> AgentSession {
        let (client, agentName) = try await ensureClient()
        var options = SessionOptions()
        options.incognito = true
        return try await client.agent(agentName).sessions.create(options)
    }

    private func ensureClient() async throws -> (StreamAgents, String) {
        if let agentsClient {
            return (agentsClient, activeAgentName)
        }

        let payload = try await Self.fetchToken(baseURL: backendBaseURL, userID: activeUserID)
        let client = StreamAgents(apiKey: payload.apiKey)
        let cache = TokenCache(payload.token)
        let baseURL = backendBaseURL
        let userID = payload.userId

        client.setUser(User(id: userID)) { completion in
            if let initial = cache.takeInitial() {
                completion(.success(UserToken(rawValue: initial)))
                return
            }
            Task {
                do {
                    let refreshed = try await Self.fetchToken(baseURL: baseURL, userID: userID)
                    completion(.success(UserToken(rawValue: refreshed.token)))
                } catch {
                    completion(.failure(error))
                }
            }
        }

        self.agentsClient = client
        self.activeAgentName = payload.agentName
        self.activeUserID = userID
        return (client, payload.agentName)
    }

    private static func fetchToken(baseURL: String, userID: String?) async throws -> BackendTokenPayload {
        var urlString = "\(baseURL)/api/token"
        if let userID,
           let encoded = userID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlString += "?user_id=\(encoded)"
        }
        guard let url = URL(string: urlString) else {
            throw BackendError.invalidURL(urlString)
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw BackendError.badStatus(http.statusCode)
        }
        return try JSONDecoder().decode(BackendTokenPayload.self, from: data)
    }
}
