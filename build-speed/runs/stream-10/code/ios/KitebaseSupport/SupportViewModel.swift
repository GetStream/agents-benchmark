import Combine
import Foundation
import StreamAgentsCore
import StreamAgentsUI

struct TokenPayload: Decodable {
    let apiKey: String
    let userId: String
    let token: String
    let agentName: String
}

struct StarterPrompt: Identifiable {
    let id: String
    let eyebrow: String
    let prompt: String
}

private struct OrderStatusArgs: Decodable {
    let order_id: String
}

private struct OrderToolError: LocalizedError {
    let errorDescription: String?
}

@MainActor
final class SupportViewModel: ObservableObject {
    @Published var sessionState: AgentSessionState?
    @Published var initError: String?
    @Published var queuedPrompt: String?
    @Published var lastSentPrompt: String?

    private var agents: StreamAgents?
    private var agentName: String = "kitebase-support-s10"
    private var stateCancellable: AnyCancellable?
    private let backendURL: String

    static let starters: [StarterPrompt] = [
        StarterPrompt(
            id: "plans",
            eyebrow: "PLANS & BILLING",
            prompt: "Compare Kitebase Free, Team, and Business plans"
        ),
        StarterPrompt(
            id: "scribe",
            eyebrow: "KITEBASE SCRIBE",
            prompt: "What comes in the box with the Kitebase Scribe?"
        ),
        StarterPrompt(
            id: "orders",
            eyebrow: "ORDER TRACKING",
            prompt: "How do I track my Scribe order?"
        ),
    ]

    init() {
        let rawURL = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://127.0.0.1:8080"
        self.backendURL = rawURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        Task {
            await connect()
        }
    }

    func connect() async {
        initError = nil
        do {
            let payload = try await fetchToken(userID: nil)
            self.agentName = payload.agentName.isEmpty ? "kitebase-support" : payload.agentName

            let client = StreamAgents(apiKey: payload.apiKey)
            let userID = payload.userId
            let initialToken = payload.token
            let backend = self.backendURL
            var usedInitial = false

            client.setUser(User(id: userID)) { completion in
                Task {
                    do {
                        let rawJWT: String
                        if !usedInitial {
                            usedInitial = true
                            rawJWT = initialToken
                        } else {
                            let refreshed = try await Self.fetchToken(from: backend, userID: userID)
                            rawJWT = refreshed.token
                        }
                        completion(.success(UserToken(rawValue: rawJWT)))
                    } catch {
                        completion(.failure(error))
                    }
                }
            }

            self.agents = client
            createFreshSession()
        } catch {
            self.initError = error.localizedDescription
        }
    }

    func createFreshSession() {
        guard let agents else { return }
        let oldState = sessionState
        stateCancellable = nil
        sessionState = nil

        if let oldState {
            Task {
                await oldState.close()
            }
        }

        let name = self.agentName
        let backend = self.backendURL
        let orderTool = AgentTool(
            name: "get_order_status",
            description: "Look up the current status, items, carrier, tracking number, and estimated delivery date of a specific Kitebase Scribe store order by order_id (e.g. ORD-1001). Use only for questions about a specific order.",
            parameters: .strings(
                ["order_id": "The order ID to look up, for example ORD-1001"],
                required: ["order_id"]
            ),
            displayTitle: "Looking up order status"
        ) { (args: OrderStatusArgs) in
            let orderID = args.order_id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !orderID.isEmpty else {
                return #"{"error":"missing_order_id","message":"Please provide an order ID such as ORD-1001."}"#
            }
            let encoded = orderID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? orderID
            guard let url = URL(string: "\(backend)/api/orders/\(encoded)") else {
                throw OrderToolError(errorDescription: "Invalid orders endpoint URL.")
            }
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode), http.statusCode != 404 {
                throw OrderToolError(errorDescription: "Orders service returned status \(http.statusCode).")
            }
            return String(data: data, encoding: .utf8) ?? "{}"
        }

        let state = AgentSessionState.create(closeOnDispose: true) {
            try await agents.agent(name).sessions.create(SessionOptions(tools: [orderTool]))
        }

        stateCancellable = state.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        self.sessionState = state

        if let pending = queuedPrompt {
            queuedPrompt = nil
            state.createResponse(pending)
        }
    }

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !isBusy else { return }

        lastSentPrompt = trimmed
        if let state = sessionState {
            state.createResponse(trimmed)
        } else {
            queuedPrompt = trimmed
            if initError != nil {
                Task { await connect() }
            }
        }
    }

    func retry() {
        if initError != nil {
            Task { await connect() }
            return
        }
        guard let state = sessionState else { return }
        if case .failed = state.connection {
            state.retry()
            return
        }
        if case .error(_, _, let canRetry) = state.status {
            if canRetry {
                state.retry()
            } else {
                state.clearError()
                if let last = lastSentPrompt {
                    state.createResponse(last)
                }
            }
        }
    }

    func startNewChat() {
        queuedPrompt = nil
        lastSentPrompt = nil
        createFreshSession()
    }

    func close() async {
        stateCancellable = nil
        if let state = sessionState {
            await state.close()
        }
    }

    var messages: [AIMessage] {
        (sessionState?.messages ?? []).filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var isBusy: Bool {
        if queuedPrompt != nil { return true }
        return sessionState?.status.isBusy ?? false
    }

    var showThinking: Bool {
        let lastVisible = messages.last
        let hasVisibleStreamingAssistant =
            lastVisible?.role == .assistant && (lastVisible?.isGenerating == true)

        if hasVisibleStreamingAssistant {
            return false
        }
        if queuedPrompt != nil {
            return true
        }
        guard let status = sessionState?.status else {
            return false
        }
        switch status {
        case .thinking, .streaming:
            return true
        case .idle, .error:
            return false
        }
    }

    var showQueuedUserBubble: Bool {
        guard let pending = queuedPrompt else { return false }
        return !messages.contains(where: { $0.role == .user && $0.text == pending })
    }

    var hasConversation: Bool {
        !messages.isEmpty || showQueuedUserBubble || showThinking
    }

    var errorMessage: String? {
        if let initError { return initError }
        if let state = sessionState {
            if case .failed(let message, _, _) = state.connection {
                return message.isEmpty ? "Unable to connect to Kitebase Support." : message
            }
            if case .error(let message, _, _) = state.status {
                return message.isEmpty ? "Something went wrong. Please try again." : message
            }
        }
        return nil
    }

    private func fetchToken(userID: String?) async throws -> TokenPayload {
        try await Self.fetchToken(from: backendURL, userID: userID)
    }

    private static func fetchToken(from backendURL: String, userID: String?) async throws -> TokenPayload {
        var urlString = "\(backendURL)/api/agent-token"
        if let userID, let encoded = userID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlString += "?user_id=\(encoded)"
        }
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(TokenPayload.self, from: data)
    }
}
