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
    @Published var pending = false

    private let backendURL: URL = {
        let raw = ProcessInfo.processInfo.environment["BACKEND_URL"] ?? "http://localhost:8080"
        return URL(string: raw) ?? URL(string: "http://localhost:8080")!
    }()

    func send(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !pending else { return }
        messages.append(ChatMessage(role: .user, text: trimmed))
        pending = true
        defer { pending = false }

        var request = URLRequest(url: backendURL.appendingPathComponent("chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 200
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["message": trimmed])

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200, let reply = json?["reply"] as? String {
                messages.append(ChatMessage(role: .assistant, text: reply))
            } else {
                let error = json?["error"] as? String ?? "HTTP \(status)"
                messages.append(ChatMessage(role: .assistant, text: "Sorry, something went wrong: \(error)"))
            }
        } catch {
            messages.append(ChatMessage(role: .assistant, text: "Sorry, I couldn't reach support: \(error.localizedDescription)"))
        }
    }
}

struct ChatView: View {
    @StateObject private var model = ChatModel()
    @State private var input = ""

    var body: some View {
        VStack(spacing: 0) {
            Text("Kitebase Support")
                .font(.headline)
                .padding()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(model.messages) { message in
                            bubble(for: message)
                                .id(message.id)
                        }
                        if model.pending {
                            ProgressView()
                                .padding(.horizontal)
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

            HStack {
                TextField("Ask Kitebase support…", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("chatInput")
                    .onSubmit(send)
                Button("Send", action: send)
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
                    .foregroundColor(.white)
                    .cornerRadius(12)
                    .accessibilityIdentifier("userMessage")
            }
        case .assistant:
            HStack {
                Text(message.text)
                    .padding(10)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)
                    .accessibilityIdentifier("assistantMessage")
                Spacer(minLength: 40)
            }
        }
    }

    private func send() {
        let text = input
        input = ""
        Task { await model.send(text) }
    }
}
