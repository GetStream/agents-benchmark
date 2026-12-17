import Combine
import Foundation
import StreamAgentsCore
import StreamAgentsUI
import StreamChat

struct TokenPayload: Decodable, Sendable {
    let apiKey: String
    let userId: String
    let token: String
    let agentName: String
}

struct StarterPrompt: Identifiable, Sendable {
    let id = UUID()
    let eyebrow: String
    let prompt: String

    static let defaults: [StarterPrompt] = [
        StarterPrompt(
            eyebrow: "PLANS & BILLING",
            prompt: "Compare Kitebase Free, Team, and Business plans"
        ),
        StarterPrompt(
            eyebrow: "KITEBASE SCRIBE",
            prompt: "What comes in the box with the Kitebase Scribe?"
        ),
        StarterPrompt(
            eyebrow: "ORDER TRACKING",
            prompt: "How do I track my Scribe order?"
        ),
    ]
}

@MainActor
final class SupportViewModel: ObservableObject {
    @Published var sessionState: AgentSessionState?
    @Published var bootstrapError: String?
    @Published var queuedPrompt: String?

    private var agents: StreamAgents?
    private var agentName: String = "kitebase-support"
    private let backendURL: String
    private var bootstrapTask: Task<Void, Never>?

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://127.0.0.1:8080"
        self.backendURL = envURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        startBootstrap()
    }

    func startBootstrap() {
        bootstrapTask?.cancel()
        bootstrapError = nil
        bootstrapTask = Task { [weak self] in
            guard let self else { return }
            do {
                let payload = try await self.fetchToken(userID: nil)
                if Task.isCancelled { return }
                self.agentName = payload.agentName.isEmpty ? "kitebase-support" : payload.agentName

                let client = StreamAgents(apiKey: payload.apiKey)
                let baseURL = self.backendURL
                let userID = payload.userId
                var initialToken: String? = payload.token

                client.setUser(User(id: userID)) { completion in
                    let cached = initialToken
                    initialToken = nil
                    if let cached {
                        do {
                            completion(.success(try Token(rawValue: cached)))
                        } catch {
                            completion(.failure(error))
                        }
                        return
                    }
                    Task {
                        do {
                            let refreshed = try await Self.requestToken(baseURL: baseURL, userID: userID)
                            completion(.success(try Token(rawValue: refreshed.token)))
                        } catch {
                            completion(.failure(error))
                        }
                    }
                }

                self.agents = client
                self.openFreshSession()
            } catch {
                if !Task.isCancelled {
                    self.bootstrapError = error.localizedDescription
                }
            }
        }
    }

    private func openFreshSession() {
        guard let agents else { return }
        let targetAgent = agentName
        let state = AgentSessionState.create(closeOnDispose: true) {
            var options = SessionOptions()
            options.incognito = true
            return try await agents.agent(targetAgent).sessions.create(options)
        }
        self.sessionState = state

        if let pending = queuedPrompt {
            queuedPrompt = nil
            state.createResponse(pending)
        }
    }

    func enqueuePromptBeforeReady(_ prompt: String) {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let sessionState {
            sessionState.createResponse(trimmed)
        } else {
            queuedPrompt = trimmed
            if bootstrapError != nil {
                startBootstrap()
            }
        }
    }

    func startNewChat() {
        queuedPrompt = nil
        let previous = sessionState
        sessionState = nil
        if let previous {
            Task { await previous.close() }
        }
        if agents != nil {
            openFreshSession()
        } else {
            startBootstrap()
        }
    }

    func shutdown() async {
        bootstrapTask?.cancel()
        if let sessionState {
            await sessionState.close()
        }
    }

    private func fetchToken(userID: String?) async throws -> TokenPayload {
        try await Self.requestToken(baseURL: backendURL, userID: userID)
    }

    private nonisolated static func requestToken(baseURL: String, userID: String?) async throws -> TokenPayload {
        var urlString = "\(baseURL)/api/token"
        if let userID, let encoded = userID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlString += "?user_id=\(encoded)"
        }
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(TokenPayload.self, from: data)
    }
}
