import SwiftUI

struct ChatView: View {
    @StateObject private var model = ChatModel()
    @State private var draft = ""

    var body: some View {
        VStack(spacing: 0) {
            Text("Kitebase Support")
                .font(.headline)
                .padding()
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(model.messages) { message in
                            bubble(for: message)
                                .id(message.id)
                        }
                        if model.pending > 0 {
                            Text("Thinking…")
                                .foregroundStyle(.secondary)
                                .italic()
                        }
                    }
                    .padding()
                }
                .onChange(of: model.messages) {
                    if let last = model.messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            Divider()
            HStack {
                TextField("Type your question…", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("chatInput")
                    .onSubmit(send)
                    .submitLabel(.send)
                Button("Send", action: send)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("sendButton")
            }
            .padding()
        }
    }

    private func send() {
        let text = draft
        draft = ""
        model.send(text)
    }

    @ViewBuilder
    private func bubble(for message: ChatMessage) -> some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .padding(10)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("userMessage")
            }
        case .assistant:
            HStack {
                Text(message.text)
                    .padding(10)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                    .textSelection(.enabled)
                    .accessibilityIdentifier("assistantMessage")
                Spacer(minLength: 40)
            }
        case .error:
            HStack {
                Text(message.text)
                    .padding(10)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("errorMessage")
                Spacer(minLength: 40)
            }
        }
    }
}
