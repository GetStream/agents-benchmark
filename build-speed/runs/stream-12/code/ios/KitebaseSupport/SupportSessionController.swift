import Foundation
import StreamAgentsCore
import StreamAgentsUI
import SwiftUI

struct BackendTokenResponse: Decodable {
    let api_key: String
    let user_id: String
    let token: String
    let agent_name: String
}

struct OrderToolError: LocalizedError {
    let errorDescription: String?
}

private struct OrderStatusArgs: Decodable {
    let order_id: String
}

@MainActor
final class SupportSessionController: ObservableObject {
    @Published private(set) var sessionState: AgentSessionState?
    @Published private(set) var bootError: String?
    @Published private(set) var queuedPrompt: String?

    let backendURL: String
    private var agents: StreamAgents?
    private var agentName: String = "kitebase-support-s12"
    private var userID: String?
    private var isBooting = false

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let raw = (envURL?.isEmpty == false ? envURL! : "http://localhost:8080")
        self.backendURL = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
    }

    func start() {
        guard !isBooting else { return }
        isBooting = true
        bootError = nil

        Task {
            defer { isBooting = false }
            do {
                let tokenData = try await fetchToken(userID: nil)
                self.agentName = tokenData.agent_name
                self.userID = tokenData.user_id

                let client = StreamAgents(apiKey: tokenData.api_key)
                client.setUser(User(id: tokenData.user_id), token: tokenData.token)
                self.agents = client

                openFreshSession(with: client, agentName: tokenData.agent_name)
            } catch {
                self.bootError = "Could not connect to Kitebase Support. Please try again."
            }
        }
    }

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let state = sessionState {
            state.createResponse(trimmed)
        } else {
            queuedPrompt = trimmed
            if !isBooting && bootError != nil {
                start()
            }
        }
    }

    func newChat() {
        let previous = sessionState
        queuedPrompt = nil
        sessionState = nil

        Task {
            await previous?.close()
            if let client = self.agents {
                openFreshSession(with: client, agentName: self.agentName)
            } else {
                start()
            }
        }
    }

    func close() {
        let current = sessionState
        Task {
            await current?.close()
        }
    }

    private func openFreshSession(with client: StreamAgents, agentName: String) {
        let tool = makeOrderStatusTool(backendURL: backendURL)
        let state = AgentSessionState.create(closeOnDispose: true) {
            var options = SessionOptions(tools: [tool])
            options.incognito = true
            return try await client.agent(agentName).sessions.create(options)
        }
        self.sessionState = state

        if let pending = queuedPrompt {
            queuedPrompt = nil
            state.createResponse(pending)
        }
    }

    private func fetchToken(userID: String?) async throws -> BackendTokenResponse {
        var urlString = "\(backendURL)/api/token"
        if let userID, let encoded = userID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlString += "?user_id=\(encoded)"
        }
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(BackendTokenResponse.self, from: data)
    }

    private func makeOrderStatusTool(backendURL: String) -> AgentTool {
        AgentTool(
            name: "get_order_status",
            description: "Look up the live status, items, carrier, tracking number, and ETA of a specific Kitebase store order by order_id (for example ORD-1001). Only call this when the customer asks about a specific order.",
            parameters: .strings(
                ["order_id": "The Kitebase store order number to look up, such as ORD-1001"],
                required: ["order_id"]
            )
        ) { (args: OrderStatusArgs) in
            let normalized = args.order_id.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !normalized.isEmpty,
                  let encoded = normalized.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let url = URL(string: "\(backendURL)/api/orders/\(encoded)")
            else {
                return #"{"error":"order_not_found"}"#
            }

            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw OrderToolError(errorDescription: "Could not reach the orders service right now.")
            }
            if http.statusCode == 404 {
                return #"{"error":"order_not_found"}"#
            }
            guard http.statusCode == 200 else {
                throw OrderToolError(errorDescription: "Could not reach the orders service right now.")
            }
            return String(data: data, encoding: .utf8) ?? #"{"error":"order_not_found"}"#
        }
    }
}
