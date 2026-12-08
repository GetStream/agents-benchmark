import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(
                isEmpty: viewModel.isEmpty,
                onNewChat: { viewModel.newChat() }
            )

            ZStack {
                KBTheme.canvas.ignoresSafeArea()

                if viewModel.isEmpty {
                    EmptyStateView { prompt in
                        viewModel.sendStarter(prompt)
                    }
                } else {
                    ConversationView(
                        messages: viewModel.messages,
                        isThinking: viewModel.isThinking,
                        errorMessage: viewModel.errorMessage,
                        onRetry: { viewModel.retry() }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ComposerDock(
                draft: $viewModel.draft,
                canSend: viewModel.canSend,
                isInputFocused: $isInputFocused,
                onSend: { viewModel.sendDraft() }
            )
        }
        .background(KBTheme.surface.ignoresSafeArea())
    }
}

private struct HeaderBar: View {
    let isEmpty: Bool
    let onNewChat: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(KBTheme.accent)
                        .frame(width: 32, height: 32)
                    KiteMarkView(inverted: false, size: 17)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(KBTheme.ink)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(KBTheme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(KBTheme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button(action: onNewChat) {
                    Text("New chat")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(KBTheme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KBTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KBTheme.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(isEmpty)
                .opacity(isEmpty ? 0.45 : 1.0)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(KBTheme.surface)

            Rectangle()
                .fill(KBTheme.border)
                .frame(height: 1)
        }
    }
}

private struct EmptyStateView: View {
    let onSelectStarter: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 36)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KBTheme.accent)
                        .frame(width: 48, height: 48)
                        .shadow(
                            color: Color(hex: 0x1F4E5F, alpha: 0.18),
                            radius: 12,
                            x: 0,
                            y: 6
                        )
                    KiteMarkView(inverted: false, size: 25)
                }
                .padding(.bottom, 16)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(KBTheme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(KBTheme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 24)

                VStack(spacing: 10) {
                    ForEach(StarterPrompt.defaults) { item in
                        Button {
                            onSelectStarter(item.prompt)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.category)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.6)
                                        .foregroundStyle(KBTheme.accent)
                                    Text(item.prompt)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(KBTheme.ink)
                                        .multilineTextAlignment(.leading)
                                }

                                Spacer(minLength: 4)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(KBTheme.inkMuted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(KBTheme.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .stroke(KBTheme.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)

                Spacer(minLength: 24)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct ConversationView: View {
    let messages: [ChatMessage]
    let isThinking: Bool
    let errorMessage: String?
    let onRetry: () -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Use regular VStack (not LazyVStack) so all replies remain accessible
                // in the accessibility tree during multi-turn conversations.
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(messages) { msg in
                        if msg.role == .user {
                            UserMessageRow(text: msg.content)
                                .id(msg.id)
                        } else {
                            AssistantMessageRow(text: msg.content)
                                .id(msg.id)
                        }
                    }

                    if isThinking {
                        ThinkingRow()
                            .id("thinking-row")
                    }

                    if let errorMessage {
                        ErrorRow(message: errorMessage, onRetry: onRetry)
                            .id("error-row")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("thread-bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: messages.count) {
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
            .onChange(of: isThinking) {
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
        }
    }
}

private struct AssistantAvatar: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(KBTheme.accentSoft)
                .frame(width: 26, height: 26)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(KBTheme.accentBorder, lineWidth: 1)
                .frame(width: 26, height: 26)
            KiteMarkView(inverted: true, size: 13)
        }
    }
}

private struct UserMessageRow: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            Text(text)
                .font(.system(size: 14.5, weight: .regular))
                .lineSpacing(3)
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 18,
                        bottomLeadingRadius: 18,
                        bottomTrailingRadius: 4,
                        topTrailingRadius: 18,
                        style: .continuous
                    )
                    .fill(KBTheme.accent)
                )
        }
    }
}

private struct AssistantMessageRow: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            AssistantAvatar()
                .padding(.top, 19)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(KBTheme.inkSecondary)
                    .padding(.leading, 2)

                Text(MarkdownRenderer.render(text))
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 18,
                            bottomLeadingRadius: 4,
                            bottomTrailingRadius: 18,
                            topTrailingRadius: 18,
                            style: .continuous
                        )
                        .fill(KBTheme.surface)
                        .shadow(color: Color(hex: 0x1A1918, alpha: 0.04), radius: 2, x: 0, y: 1)
                    )
                    .overlay(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 18,
                            bottomLeadingRadius: 4,
                            bottomTrailingRadius: 18,
                            topTrailingRadius: 18,
                            style: .continuous
                        )
                        .stroke(KBTheme.border, lineWidth: 1)
                    )
                    .accessibilityIdentifier("assistantMessage")
            }

            Spacer(minLength: 24)
        }
    }
}

private struct ThinkingRow: View {
    @State private var pulse = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            AssistantAvatar()

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(KBTheme.inkSecondary)
                            .frame(width: 5.5, height: 5.5)
                            .opacity(pulse ? 0.95 : 0.3)
                            .animation(
                                .easeInOut(duration: 0.7)
                                    .repeatForever(autoreverses: true)
                                    .delay(Double(index) * 0.18),
                                value: pulse
                            )
                    }
                }
                Text("Thinking…")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(KBTheme.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18,
                    style: .continuous
                )
                .fill(KBTheme.surface)
                .shadow(color: Color(hex: 0x1A1918, alpha: 0.04), radius: 2, x: 0, y: 1)
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18,
                    style: .continuous
                )
                .stroke(KBTheme.border, lineWidth: 1)
            )

            Spacer(minLength: 24)
        }
        .onAppear {
            pulse = true
        }
    }
}

private struct ErrorRow: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            AssistantAvatar()

            HStack(spacing: 10) {
                Text(message)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(KBTheme.errorText)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onRetry) {
                    Text("Retry")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(KBTheme.errorText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KBTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KBTheme.errorBorder, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KBTheme.errorBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KBTheme.errorBorder, lineWidth: 1)
            )

            Spacer(minLength: 24)
        }
    }
}

private struct ComposerDock: View {
    @Binding var draft: String
    let canSend: Bool
    var isInputFocused: FocusState<Bool>.Binding
    let onSend: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KBTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $draft,
                    prompt: Text("Ask about plans, billing, or your order…")
                        .foregroundStyle(KBTheme.inkMuted)
                )
                .font(.system(size: 14.5))
                .foregroundStyle(KBTheme.ink)
                .focused(isInputFocused)
                .submitLabel(.send)
                .onSubmit {
                    onSend()
                }
                .accessibilityIdentifier("chatInput")

                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(canSend ? KBTheme.accent : KBTheme.disabled)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityIdentifier("sendButton")
                .accessibilityLabel("Send")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KBTheme.canvas)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isInputFocused.wrappedValue ? KBTheme.accent : KBTheme.border, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KBTheme.surface)
        }
    }
}
