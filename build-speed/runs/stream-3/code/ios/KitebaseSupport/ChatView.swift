import SwiftUI

struct ChatMessage: Identifiable, Equatable {
    enum Role { case user, assistant, error }
    let id = UUID()
    let role: Role
    let text: String
}

@MainActor
final class ChatModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var input = ""
    @Published var pending = 0

    private let client = SupportClient.fromEnvironment()

    func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        input = ""
        messages.append(ChatMessage(role: .user, text: text))
        pending += 1
        Task {
            defer { pending -= 1 }
            do {
                let reply = try await client.ask(text)
                messages.append(ChatMessage(role: .assistant, text: reply))
            } catch {
                messages.append(ChatMessage(role: .error, text: "Sorry, something went wrong: \(error.localizedDescription)"))
            }
        }
    }
}

struct ChatView: View {
    @StateObject private var model = ChatModel()
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if model.messages.isEmpty {
                            Text("Hi! How can we help you today?")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 40)
                        }
                        ForEach(model.messages) { message in
                            MessageRow(message: message).id(message.id)
                        }
                        if model.pending > 0 {
                            HStack {
                                ProgressView()
                                Text("Kitebase is typing…").foregroundStyle(.secondary)
                            }
                            .id("typing")
                        }
                    }
                    .padding()
                }
                .onChange(of: model.messages) { _, messages in
                    if let last = messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            Divider()
            composer
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Kitebase Support").font(.headline)
            Text("Plans, billing, accounts, the Scribe and orders")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("Type your question…", text: $model.input)
                .textFieldStyle(.roundedBorder)
                .focused($inputFocused)
                .submitLabel(.send)
                .onSubmit { model.send() }
                .accessibilityIdentifier("chatInput")
            Button("Send") { model.send() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("sendButton")
        }
        .padding()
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
                .padding(12)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("assistantMessage")
        case .user:
            Text(message.text)
                .padding(12)
                .foregroundStyle(.white)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("userMessage")
        case .error:
            Text(message.text)
                .padding(12)
                .foregroundStyle(.red)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("errorMessage")
        }
    }
}
