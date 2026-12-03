import SwiftUI

struct ChatMessage: Identifiable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    let text: String
}

@MainActor
final class ChatModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var input = ""
    @Published var pending = false

    private let backendURL: URL = {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        return URL(string: raw) ?? URL(string: "http://localhost:8080")!
    }()

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !pending else { return }
        input = ""
        messages.append(ChatMessage(role: .user, text: text))
        pending = true
        Task {
            let reply = await ask(text)
            messages.append(ChatMessage(role: .assistant, text: reply))
            pending = false
        }
    }

    private func ask(_ message: String) async -> String {
        var request = URLRequest(url: backendURL.appendingPathComponent("chat"))
        request.httpMethod = "POST"
        request.timeoutInterval = 240
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["message": message])
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            if let reply = json?["reply"] as? String,
               (response as? HTTPURLResponse)?.statusCode == 200 {
                return reply
            }
            let error = json?["error"] as? String ?? "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)"
            return "Sorry, something went wrong (\(error))."
        } catch {
            return "Sorry, I couldn't reach support (\(error.localizedDescription))."
        }
    }
}

struct ChatView: View {
    @StateObject private var model = ChatModel()

    var body: some View {
        VStack(spacing: 0) {
            Text("Kitebase Support")
                .font(.headline)
                .padding()
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(model.messages) { message in
                            bubble(for: message).id(message.id)
                        }
                        if model.pending {
                            Text("Kitebase is typing…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding()
                }
                .onChange(of: model.messages.count) {
                    if let last = model.messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            Divider()
            HStack(spacing: 8) {
                TextField("Type your question…", text: $model.input)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("chatInput")
                    .onSubmit { model.send() }
                Button("Send") { model.send() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.pending)
                    .accessibilityIdentifier("sendButton")
            }
            .padding()
        }
    }

    @ViewBuilder
    private func bubble(for message: ChatMessage) -> some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .padding(10)
                    .background(Color.blue)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        case .assistant:
            HStack {
                Text(message.text)
                    .padding(10)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .textSelection(.enabled)
                    .accessibilityIdentifier("assistantMessage")
                Spacer(minLength: 40)
            }
        }
    }
}
