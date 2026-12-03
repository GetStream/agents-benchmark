import SwiftUI

struct ChatMessage: Identifiable {
    enum Role { case user, assistant }

    let id = UUID()
    let role: Role
    let text: String
    var failed = false
}

@MainActor
final class ChatModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft = ""
    @Published var sending = false

    private let client = ChatClient()

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        let history = messages
            .filter { !$0.failed }
            .map { ChatTurn(role: $0.role == .user ? "user" : "assistant", text: $0.text) }
        messages.append(ChatMessage(role: .user, text: text))
        draft = ""
        sending = true

        Task {
            do {
                let reply = try await client.send(text, history: history)
                messages.append(ChatMessage(role: .assistant, text: reply))
            } catch {
                messages.append(ChatMessage(role: .assistant, text: "Sorry, something went wrong. Please try again.", failed: true))
            }
            sending = false
        }
    }
}

struct ChatView: View {
    @StateObject private var model = ChatModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if model.messages.isEmpty {
                                Text("Hi! Ask about plans, billing, the Scribe tablet or your order.")
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 40)
                            }
                            ForEach(model.messages) { message in
                                MessageRow(message: message)
                                    .id(message.id)
                            }
                            if model.sending {
                                Text("Typing…")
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
                    TextField("Type your question…", text: $model.draft)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.send)
                        .onSubmit { model.send() }
                        .accessibilityIdentifier("chatInput")

                    Button("Send") { model.send() }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.sending || model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("sendButton")
                }
                .padding()
            }
            .navigationTitle("Kitebase Support")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct MessageRow: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }
            bubble
            if message.role == .assistant { Spacer(minLength: 40) }
        }
    }

    @ViewBuilder
    private var bubble: some View {
        if message.role == .assistant {
            Text(message.text)
                .padding(10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("assistantMessage")
        } else {
            Text(message.text)
                .padding(10)
                .foregroundStyle(.white)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("userMessage")
        }
    }
}
