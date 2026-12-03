import SwiftUI

@main
struct KitebaseSupportApp: App {
    var body: some Scene {
        WindowGroup {
            ChatView()
        }
    }
}

struct ChatMessage: Identifiable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    let text: String
}

@MainActor
final class ChatModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var busy = false

    private let backendURL: URL = {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        return URL(string: raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))) ?? URL(string: "http://localhost:8080")!
    }()

    func send(_ text: String) {
        messages.append(ChatMessage(role: .user, text: text))
        busy = true
        Task {
            let reply = await ask(text)
            messages.append(ChatMessage(role: .assistant, text: reply))
            busy = false
        }
    }

    private func ask(_ text: String) async -> String {
        var request = URLRequest(url: backendURL.appendingPathComponent("chat"))
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["message": text])
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return "Sorry, something went wrong. Please try again."
            }
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            return json?["reply"] as? String ?? "Sorry, something went wrong. Please try again."
        } catch {
            return "Sorry, something went wrong (\(error.localizedDescription))."
        }
    }
}

struct ChatView: View {
    @StateObject private var model = ChatModel()
    @State private var input = ""

    var body: some View {
        VStack(spacing: 0) {
            Text("Kitebase Support").font(.headline).padding()
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(model.messages) { message in
                            bubble(message).id(message.id)
                        }
                        if model.busy {
                            Text("Thinking…").foregroundStyle(.secondary)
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
            HStack {
                TextField("Ask a question…", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("chatInput")
                    .onSubmit(send)
                Button("Send", action: send)
                    .accessibilityIdentifier("sendButton")
                    .disabled(model.busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding()
        }
    }

    @ViewBuilder
    private func bubble(_ message: ChatMessage) -> some View {
        switch message.role {
        case .user:
            HStack {
                Spacer()
                Text(message.text)
                    .padding(10)
                    .background(Color.blue)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        case .assistant:
            HStack {
                Text(message.text)
                    .textSelection(.enabled)
                    .padding(10)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("assistantMessage")
                Spacer()
            }
        }
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !model.busy else { return }
        input = ""
        model.send(text)
    }
}
