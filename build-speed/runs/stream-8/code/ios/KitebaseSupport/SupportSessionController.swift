import Combine
import Foundation
import StreamAgentsCore
import StreamAgentsUI

struct AgentTokenResponse: Decodable, Sendable {
    let apiKey: String
    let userID: String
    let token: String
    let agentName: String

    enum CodingKeys: String, CodingKey {
        case apiKey = "api_key"
        case userID = "user_id"
        case token
        case agentName = "agent_name"
    }
}

enum BackendConfig {
    static var backendURL: String {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        return raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    static func fetchAgentToken(userID: String? = nil) async throws -> AgentTokenResponse {
        var urlString = "\(backendURL)/api/agent-token"
        if let userID,
           let encoded = userID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlString += "?user_id=\(encoded)"
        }
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(AgentTokenResponse.self, from: data)
    }
}

@MainActor
final class SupportSessionController: ObservableObject {
    @Published private(set) var sessionState: AgentSessionState?
    @Published private(set) var authError: String?
    @Published private(set) var queuedPrompt: String?

    private var agents: StreamAgents?
    private var agentName: String = "kitebase-support"
    private var lastSentPrompt: String?
    private var sessionCancellable: AnyCancellable?

    init() {
        Task { await connectAndStartSession() }
    }

    func connectAndStartSession() async {
        authError = nil
        do {
            let info = try await BackendConfig.fetchAgentToken()
            agentName = info.agentName.isEmpty ? "kitebase-support" : info.agentName

            let client = StreamAgents(apiKey: info.apiKey)
            client.setUser(User(id: info.userID), token: info.token)
            agents = client

            startFreshSession(on: client)
        } catch {
            authError = "Could not connect to Kitebase Support. Please try again."
        }
    }

    private func startFreshSession(on client: StreamAgents) {
        let name = agentName
        let state = AgentSessionState.create {
            var options = SessionOptions()
            options.incognito = true
            return try await client.agent(name).sessions.create(options)
        }
        bind(state)

        if let pending = queuedPrompt {
            queuedPrompt = nil
            state.createResponse(pending)
        }
    }

    private func bind(_ state: AgentSessionState) {
        sessionCancellable = state.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        sessionState = state
    }

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lastSentPrompt = trimmed

        if let state = sessionState {
            guard !state.status.isBusy else { return }
            state.createResponse(trimmed)
        } else {
            queuedPrompt = trimmed
            if authError != nil {
                Task { await connectAndStartSession() }
            }
        }
    }

    func newChat() {
        let oldState = sessionState
        sessionState = nil
        sessionCancellable = nil
        queuedPrompt = nil
        lastSentPrompt = nil

        if let oldState {
            Task { await oldState.close() }
        }

        if let client = agents {
            startFreshSession(on: client)
        } else {
            Task { await connectAndStartSession() }
        }
    }

    func retry() {
        if authError != nil || sessionState == nil {
            Task { await connectAndStartSession() }
            return
        }
        guard let state = sessionState else { return }
        if case .failed = state.connection {
            state.retry()
            return
        }
        if case let .error(_, _, canRetry) = state.status {
            if canRetry {
                state.retry()
            } else if let lastSentPrompt {
                state.clearError()
                state.createResponse(lastSentPrompt)
            } else {
                state.clearError()
            }
        }
    }

    func close() async {
        if let state = sessionState {
            await state.close()
        }
    }
}
