import Foundation
import StreamAgentsCore

struct AgentTokenPayload: Decodable, Sendable {
    let apiKey: String
    let agentName: String
    let userId: String
    let token: String

    enum CodingKeys: String, CodingKey {
        case apiKey = "api_key"
        case agentName = "agent_name"
        case userId = "user_id"
        case token
    }
}

enum BackendConfigError: LocalizedError {
    case invalidURL(String)
    case httpError(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "Invalid backend URL: \(raw)"
        case .httpError(let code):
            return "Support backend returned HTTP \(code)."
        }
    }
}

actor KitebaseAgentClientProvider {
    private let backendBaseURL: String
    private var agents: StreamAgents?
    private var agentName: String?

    init(backendBaseURL: String) {
        self.backendBaseURL = backendBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    func fetchToken(userId: String? = nil) async throws -> AgentTokenPayload {
        var urlString = "\(backendBaseURL)/api/agent-token"
        if let userId, let encoded = userId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlString += "?user_id=\(encoded)"
        }
        guard let url = URL(string: urlString) else {
            throw BackendConfigError.invalidURL(urlString)
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw BackendConfigError.httpError(http.statusCode)
        }
        return try JSONDecoder().decode(AgentTokenPayload.self, from: data)
    }

    func createIncognitoSession() async throws -> AgentSession {
        let client: StreamAgents
        let resolvedAgentName: String

        if let existing = agents, let name = agentName {
            client = existing
            resolvedAgentName = name
        } else {
            let payload = try await fetchToken()
            let newClient = StreamAgents(apiKey: payload.apiKey)
            let userId = payload.userId
            let initialToken = payload.token
            let baseURL = backendBaseURL

            let tokenBox = InitialTokenBox(token: initialToken)
            newClient.setUser(User(id: userId)) { completion in
                Task {
                    if let first = await tokenBox.consume() {
                        completion(.success(UserToken(rawValue: first)))
                        return
                    }
                    do {
                        let refreshed = try await Self.fetchRefreshedToken(baseURL: baseURL, userId: userId)
                        completion(.success(UserToken(rawValue: refreshed)))
                    } catch {
                        completion(.failure(error))
                    }
                }
            }
            agents = newClient
            agentName = payload.agentName
            client = newClient
            resolvedAgentName = payload.agentName
        }

        var options = SessionOptions()
        options.incognito = true
        return try await client.agent(resolvedAgentName).sessions.create(options)
    }

    private static func fetchRefreshedToken(baseURL: String, userId: String) async throws -> String {
        let encoded = userId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? userId
        guard let url = URL(string: "\(baseURL)/api/agent-token?user_id=\(encoded)") else {
            throw BackendConfigError.invalidURL(baseURL)
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw BackendConfigError.httpError(http.statusCode)
        }
        return try JSONDecoder().decode(AgentTokenPayload.self, from: data).token
    }
}

private actor InitialTokenBox {
    private var token: String?

    init(token: String) {
        self.token = token
    }

    func consume() -> String? {
        defer { token = nil }
        return token
    }
}

@MainActor
final class SupportSessionController: ObservableObject {
    @Published private(set) var sessionState: AgentSessionState
    @Published private(set) var conversationID = UUID()

    private let provider: KitebaseAgentClientProvider

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseURL = (envURL?.isEmpty == false ? envURL! : "http://127.0.0.1:21143")
        let provider = KitebaseAgentClientProvider(backendBaseURL: baseURL)
        self.provider = provider
        self.sessionState = Self.makeSessionState(provider: provider)
    }

    func resetConversation() {
        let oldState = sessionState
        Task { await oldState.close() }
        conversationID = UUID()
        sessionState = Self.makeSessionState(provider: provider)
    }

    private static func makeSessionState(provider: KitebaseAgentClientProvider) -> AgentSessionState {
        AgentSessionState.create(closeOnDispose: true, startsImmediately: true) {
            try await provider.createIncognitoSession()
        }
    }
}
