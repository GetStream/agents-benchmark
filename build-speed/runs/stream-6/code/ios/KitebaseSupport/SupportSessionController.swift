import Foundation
import StreamAgentsCore
import StreamAgentsUI
import StreamChat
import SwiftUI

struct AgentTokenPayload: Decodable {
    let apiKey: String
    let agentName: String
    let userId: String
    let token: String
}

enum BackendError: LocalizedError {
    case invalidURL
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid support backend URL."
        case .httpStatus(let code):
            return "Support service returned HTTP \(code)."
        }
    }
}

@MainActor
final class SupportSessionController: ObservableObject {
    @Published var sessionState: AgentSessionState?
    @Published var bootstrapError: String?
    @Published var queuedPrompt: String?

    private var agents: StreamAgents?
    private var agentName: String = "kitebase-support"
    private var isBootstrapping = false

    let backendURLString: String

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let envURL, !envURL.isEmpty {
            self.backendURLString = envURL.hasSuffix("/") ? String(envURL.dropLast()) : envURL
        } else {
            self.backendURLString = "http://localhost:8080"
        }
        Task { await bootstrap() }
    }

    func bootstrap() async {
        guard !isBootstrapping else { return }
        isBootstrapping = true
        bootstrapError = nil
        defer { isBootstrapping = false }

        do {
            let auth = try await fetchTokenPayload(userID: nil)
            self.agentName = auth.agentName
            let client = StreamAgents(apiKey: auth.apiKey)

            var cachedInitialToken: String? = auth.token
            let userID = auth.userId
            let backend = self.backendURLString

            client.setUser(User(id: userID)) { completion in
                if let first = cachedInitialToken {
                    cachedInitialToken = nil
                    do {
                        completion(.success(try Token(rawValue: first)))
                    } catch {
                        completion(.failure(error))
                    }
                    return
                }
                Task {
                    do {
                        let jwt = try await Self.fetchRefreshedToken(backendURL: backend, userID: userID)
                        completion(.success(try Token(rawValue: jwt)))
                    } catch {
                        completion(.failure(error))
                    }
                }
            }

            self.agents = client
            openFreshSession()

            if let pending = queuedPrompt {
                queuedPrompt = nil
                sessionState?.createResponse(pending)
            }
        } catch {
            self.bootstrapError = error.localizedDescription
        }
    }

    func startNewChat() {
        queuedPrompt = nil
        if let existing = sessionState {
            Task { await existing.close() }
        }
        if agents != nil {
            openFreshSession()
        } else {
            Task { await bootstrap() }
        }
    }

    func queueOrSend(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let state = sessionState {
            state.createResponse(trimmed)
        } else {
            queuedPrompt = trimmed
            if bootstrapError != nil {
                Task { await bootstrap() }
            }
        }
    }

    func closeCurrent() {
        if let existing = sessionState {
            Task { await existing.close() }
        }
    }

    private func openFreshSession() {
        guard let agents else { return }
        let name = self.agentName
        let state = AgentSessionState.create(closeOnDispose: true) {
            var options = SessionOptions()
            options.incognito = true
            return try await agents.agent(name).sessions.create(options)
        }
        self.sessionState = state
    }

    private func fetchTokenPayload(userID: String?) async throws -> AgentTokenPayload {
        var urlString = "\(backendURLString)/api/agent-token"
        if let userID, let encoded = userID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlString += "?user_id=\(encoded)"
        }
        guard let url = URL(string: urlString) else {
            throw BackendError.invalidURL
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw BackendError.httpStatus(http.statusCode)
        }
        return try JSONDecoder().decode(AgentTokenPayload.self, from: data)
    }

    private static func fetchRefreshedToken(backendURL: String, userID: String) async throws -> String {
        let encoded = userID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? userID
        guard let url = URL(string: "\(backendURL)/api/agent-token?user_id=\(encoded)&format=text") else {
            throw BackendError.invalidURL
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw BackendError.httpStatus(http.statusCode)
        }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
