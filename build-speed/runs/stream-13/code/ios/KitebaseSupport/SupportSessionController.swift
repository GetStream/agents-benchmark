import Foundation
import StreamAgentsCore

struct TokenPayload: Decodable, Sendable {
    let apiKey: String
    let userId: String
    let token: String
    let agentName: String

    enum CodingKeys: String, CodingKey {
        case apiKey = "api_key"
        case userId = "user_id"
        case token
        case agentName = "agent_name"
    }
}

@MainActor
final class SupportSessionController: ObservableObject {
    @Published var sessionState: AgentSessionState?
    @Published var bootError: String?
    @Published var sessionKey: UUID = UUID()

    private var client: StreamAgents?
    private var agentName: String = "kitebase-support-s13"
    private let backendURL: String
    private var didStart = false

    init() {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.backendURL = (raw.isEmpty ? "http://localhost:21133" : raw)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    func startIfNeeded() {
        guard !didStart else { return }
        didStart = true
        Task {
            await bootstrap()
        }
    }

    func retryBootstrap() {
        bootError = nil
        Task {
            await bootstrap()
        }
    }

    func startNewChat() {
        let previous = sessionState
        sessionState = nil
        sessionKey = UUID()

        Task {
            if let previous {
                await previous.close()
            }
            if let client {
                self.sessionState = makeSessionState(client: client, agentName: agentName)
            } else {
                await bootstrap()
            }
        }
    }

    func closeCurrent() async {
        if let state = sessionState {
            await state.close()
        }
    }

    private func bootstrap() async {
        do {
            let payload = try await fetchToken(userId: nil)
            let agents = StreamAgents(apiKey: payload.apiKey)
            let backend = self.backendURL
            let userId = payload.userId
            let initialToken = payload.token

            final class TokenBox: @unchecked Sendable {
                private let lock = NSLock()
                private var value: String?
                init(_ value: String) { self.value = value }
                func take() -> String? {
                    lock.lock()
                    defer { lock.unlock() }
                    let v = value
                    value = nil
                    return v
                }
            }
            let box = TokenBox(initialToken)

            agents.setUser(User(id: userId)) { completion in
                if let cached = box.take() {
                    completion(.success(UserToken(rawValue: cached)))
                    return
                }
                Task {
                    do {
                        let refreshed = try await Self.requestToken(backendURL: backend, userId: userId)
                        completion(.success(UserToken(rawValue: refreshed.token)))
                    } catch {
                        completion(.failure(error))
                    }
                }
            }

            self.client = agents
            self.agentName = payload.agentName
            self.bootError = nil
            self.sessionKey = UUID()
            self.sessionState = makeSessionState(client: agents, agentName: payload.agentName)
        } catch {
            self.bootError = error.localizedDescription
        }
    }

    private func makeSessionState(client: StreamAgents, agentName: String) -> AgentSessionState {
        AgentSessionState.create {
            try await client.agent(agentName).sessions.create()
        }
    }

    private func fetchToken(userId: String?) async throws -> TokenPayload {
        try await Self.requestToken(backendURL: backendURL, userId: userId)
    }

    private static func requestToken(backendURL: String, userId: String?) async throws -> TokenPayload {
        var components = URLComponents(string: "\(backendURL)/api/token")
        if let userId, !userId.isEmpty {
            components?.queryItems = [URLQueryItem(name: "user_id", value: userId)]
        }
        guard let url = components?.url else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(TokenPayload.self, from: data)
    }
}
