import Combine
import Foundation
import StreamAgentsCore
import StreamChat

struct AgentTokenPayload: Decodable {
    let apiKey: String
    let userId: String
    let token: String
    let agentName: String
}

private actor InitialTokenBox {
    private var token: String?

    init(token: String) {
        self.token = token
    }

    func take() -> String? {
        defer { token = nil }
        return token
    }
}

@MainActor
final class AgentBootstrap: ObservableObject {
    @Published private(set) var messages: [AIMessage] = []
    @Published private(set) var status: ThinkingStatus = .idle
    @Published private(set) var connection: SessionConnectionState = .idle
    @Published private(set) var initError: String?
    @Published private(set) var queuedPrompt: String?

    private var agents: StreamAgents?
    private var sessionState: AgentSessionState?
    private var cancellables: Set<AnyCancellable> = []
    private var agentName: String = "kitebase-support"
    private var backendURL: String
    private var lastPrompt: String?

    init() {
        let envURL = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        self.backendURL = envURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        Task {
            await connect()
        }
    }

    var isBusy: Bool {
        if status.isBusy { return true }
        if queuedPrompt != nil && initError == nil { return true }
        return false
    }

    var visibleMessages: [AIMessage] {
        messages.filter {
            $0.role == .user || !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var showThinking: Bool {
        if case .thinking = status { return true }
        let lastMsg = visibleMessages.last
        let hasVisibleStreamingAssistant =
            lastMsg?.role == .assistant &&
            !(lastMsg?.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        if status.isBusy && !hasVisibleStreamingAssistant { return true }
        if queuedPrompt != nil && initError == nil && visibleMessages.isEmpty { return true }
        return false
    }

    var activeErrorMessage: String? {
        if let initError {
            return initError
        }
        if case .failed(let message, _, _) = connection {
            return message.isEmpty ? "Could not connect to Kitebase Support." : message
        }
        if case .error(let message, _, _) = status {
            return message.isEmpty ? "Something went wrong. Please try again." : message
        }
        return nil
    }

    var canRetryError: Bool {
        activeErrorMessage != nil
    }

    func send(_ rawText: String) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isBusy else { return }
        lastPrompt = text

        if let sessionState {
            sessionState.createResponse(text)
        } else {
            queuedPrompt = text
            if initError != nil {
                Task { await connect() }
            }
        }
    }

    func retry() {
        if initError != nil || sessionState == nil {
            Task { await connect() }
            return
        }
        guard let sessionState else { return }
        if case .failed = connection {
            sessionState.retry()
        } else if case .error(_, _, let canRetry) = status, canRetry {
            sessionState.retry()
        } else if let prompt = lastPrompt {
            sessionState.clearError()
            sessionState.createResponse(prompt)
        } else {
            sessionState.clearError()
        }
    }

    func startNewChat() {
        let oldState = sessionState
        cancellables.removeAll()
        messages = []
        status = .idle
        connection = .idle
        queuedPrompt = nil
        lastPrompt = nil

        if let agents {
            let name = agentName
            let fresh = AgentSessionState.create(closeOnDispose: true, startsImmediately: true) {
                try await agents.agent(name).sessions.create()
            }
            bind(state: fresh)
        } else {
            sessionState = nil
            Task { await connect() }
        }

        if let oldState {
            Task { await oldState.close() }
        }
    }

    func shutdown() async {
        cancellables.removeAll()
        if let state = sessionState {
            await state.close()
        }
    }

    private func bind(state: AgentSessionState) {
        cancellables.removeAll()
        self.sessionState = state
        self.messages = state.messages
        self.status = state.status
        self.connection = state.connection

        state.$messages
            .receive(on: RunLoop.main)
            .sink { [weak self] newMessages in
                self?.messages = newMessages
                if !newMessages.isEmpty {
                    self?.queuedPrompt = nil
                }
            }
            .store(in: &cancellables)

        state.$status
            .receive(on: RunLoop.main)
            .sink { [weak self] newStatus in
                self?.status = newStatus
            }
            .store(in: &cancellables)

        state.$connection
            .receive(on: RunLoop.main)
            .sink { [weak self] newConnection in
                self?.connection = newConnection
            }
            .store(in: &cancellables)

        if let pending = queuedPrompt {
            lastPrompt = pending
            state.createResponse(pending)
        }
    }

    private func connect() async {
        initError = nil
        do {
            let payload = try await Self.fetchTokenStatic(backendURL: backendURL, userId: nil)
            let client = StreamAgents(apiKey: payload.apiKey)
            let base = backendURL
            let uid = payload.userId
            let tokenBox = InitialTokenBox(token: payload.token)

            client.setUser(User(id: uid)) { completion in
                Task {
                    do {
                        if let first = await tokenBox.take() {
                            completion(.success(try Token(rawValue: first)))
                            return
                        }
                        let refreshed = try await Self.fetchTokenStatic(backendURL: base, userId: uid)
                        completion(.success(try Token(rawValue: refreshed.token)))
                    } catch {
                        completion(.failure(error))
                    }
                }
            }

            self.agents = client
            self.agentName = payload.agentName
            let name = payload.agentName
            let newState = AgentSessionState.create(closeOnDispose: true, startsImmediately: true) {
                try await client.agent(name).sessions.create()
            }
            bind(state: newState)
        } catch {
            self.initError = error.localizedDescription
        }
    }

    private static func fetchTokenStatic(backendURL: String, userId: String?) async throws -> AgentTokenPayload {
        var urlString = "\(backendURL)/api/agent-token"
        if let userId, let encoded = userId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlString += "?user_id=\(encoded)"
        }
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(AgentTokenPayload.self, from: data)
    }
}
