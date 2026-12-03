import SwiftUI

struct ChatMessage: Identifiable {
    enum Role { case user, assistant, error }

    let id = UUID()
    let role: Role
    let text: String
}

@MainActor
final class ChatModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var input = ""
    @Published var isSending = false

    private let client = ChatClient.fromEnvironment()

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        input = ""
        messages.append(ChatMessage(role: .user, text: text))
        isSending = true
        Task {
            do {
                let reply = try await client.send(text)
                messages.append(ChatMessage(role: .assistant, text: reply))
            } catch {
                messages.append(ChatMessage(role: .error, text: "Sorry, something went wrong (\(error.localizedDescription))."))
            }
            isSending = false
        }
    }
}

struct ChatView: View {
    @StateObject private var model = ChatModel()

    var body: some View {
        VStack(spacing: 0) {
            Text("Kitebase Support")
                .font(.headline)
                .padding(.vertical, 12)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(model.messages) { message in
                            MessageRow(message: message)
                                .id(message.id)
                        }
                        if model.isSending {
                            Text("Thinking…")
                                .italic()
                                .foregroundStyle(.secondary)
                                .id("typing")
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
                    .submitLabel(.send)
                    .onSubmit { model.send() }
                    .accessibilityIdentifier("chatInput")
                Button("Send") { model.send() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isSending)
                    .accessibilityIdentifier("sendButton")
            }
            .padding()
        }
    }
}

struct MessageRow: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            bubble
            if message.role != .user { Spacer(minLength: 40) }
        }
    }

    @ViewBuilder
    private var bubble: some View {
        switch message.role {
        case .assistant:
            Text(message.text)
                .padding(10)
                .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("assistantMessage")
        case .user:
            Text(message.text)
                .padding(10)
                .foregroundStyle(.white)
                .background(Color.blue, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("userMessage")
        case .error:
            Text(message.text)
                .padding(10)
                .foregroundStyle(.red)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("errorMessage")
        }
    }
}
