import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(
                isNewChatDisabled: viewModel.isThreadEmpty,
                onNewChat: { viewModel.resetChat() }
            )

            ZStack {
                Theme.canvas.ignoresSafeArea()

                if viewModel.isThreadEmpty {
                    EmptyStateView(onSelectPrompt: { prompt in
                        viewModel.sendPrompt(prompt)
                    })
                } else {
                    ConversationThreadView(
                        messages: viewModel.messages,
                        isLoading: viewModel.isLoading,
                        errorMessage: viewModel.errorMessage,
                        onRetry: { viewModel.retryLastPrompt() }
                    )
                }
            }

            ComposerDock(
                draft: $viewModel.draft,
                canSend: viewModel.canSend,
                onSend: { viewModel.sendCurrentDraft() }
            )
        }
        .background(Theme.canvas)
    }
}

private struct HeaderBar: View {
    let isNewChatDisabled: Bool
    let onNewChat: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Theme.accent)
                        .frame(width: 32, height: 32)
                    KiteMarkView(inverted: false, size: 19)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundColor(Theme.ink)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(Theme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(Theme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button(action: onNewChat) {
                    Text("New chat")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Theme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Theme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Theme.border, lineWidth: 1)
                        )
                        .cornerRadius(8)
                }
                .disabled(isNewChatDisabled)
                .opacity(isNewChatDisabled ? 0.45 : 1.0)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .background(Theme.surface.ignoresSafeArea(edges: .top))

            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
    }
}

private struct EmptyStateView: View {
    let onSelectPrompt: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 48)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.accent)
                        .frame(width: 48, height: 48)
                        .shadow(color: Theme.accent.opacity(0.18), radius: 10, x: 0, y: 8)
                    KiteMarkView(inverted: false, size: 26)
                }
                .padding(.bottom, 18)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundColor(Theme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .lineSpacing(4)
                    .foregroundColor(Theme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                    .padding(.bottom, 26)

                VStack(spacing: 10) {
                    ForEach(StarterPrompt.all) { item in
                        Button(action: { onSelectPrompt(item.prompt) }) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.eyebrow)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundColor(Theme.accent)
                                    Text(item.prompt)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(Theme.ink)
                                        .multilineTextAlignment(.leading)
                                }

                                Spacer(minLength: 8)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Theme.inkMuted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Theme.border, lineWidth: 1)
                            )
                            .cornerRadius(12)
                            .shadow(color: Theme.ink.opacity(0.03), radius: 2, x: 0, y: 1)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: 440)

                Spacer(minLength: 32)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct ConversationThreadView: View {
    let messages: [ChatMessage]
    let isLoading: Bool
    let errorMessage: String?
    let onRetry: () -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) so all replies remain accessible in the tree
                VStack(spacing: 14) {
                    ForEach(messages) { message in
                        if message.role == .user {
                            UserBubbleRow(text: message.content)
                                .id(message.id)
                        } else {
                            AssistantBubbleRow(text: message.content)
                                .id(message.id)
                        }
                    }

                    if isLoading {
                        ThinkingRow()
                            .id("thinking-indicator")
                    }

                    if let error = errorMessage {
                        ErrorRow(message: error, onRetry: onRetry)
                            .id("error-card")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("thread-bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
            .onChange(of: isLoading) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
            .onChange(of: errorMessage) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
        }
    }
}

private struct UserBubbleRow: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            Text(text)
                .font(.system(size: 14, weight: .regular))
                .lineSpacing(3.5)
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.accent)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 18,
                        bottomLeadingRadius: 18,
                        bottomTrailingRadius: 4,
                        topTrailingRadius: 18,
                        style: .continuous
                    )
                )
        }
    }
}

private struct AssistantAvatar: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.accentSoft)
                .frame(width: 26, height: 26)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Theme.accentBorder, lineWidth: 1)
                )
            KiteMarkView(inverted: true, size: 15)
        }
    }
}

private struct AssistantBubbleRow: View {
    let text: String

    private var bubbleShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 18,
            bottomLeadingRadius: 4,
            bottomTrailingRadius: 18,
            topTrailingRadius: 18,
            style: .continuous
        )
    }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatar()
                .padding(.top, 19)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Theme.inkSecondary)
                    .padding(.leading, 2)

                Text(MarkdownRenderer.render(text))
                    .font(.system(size: 14, weight: .regular))
                    .lineSpacing(3.5)
                    .foregroundColor(Theme.ink)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("assistantMessage")
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Theme.surface)
                    .clipShape(bubbleShape)
                    .overlay(bubbleShape.stroke(Theme.border, lineWidth: 1))
                    .shadow(color: Theme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
            }

            Spacer(minLength: 28)
        }
    }
}

private struct ThinkingRow: View {
    @State private var pulsePhase: Int = 0

    private var pillShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 18,
            bottomLeadingRadius: 4,
            bottomTrailingRadius: 18,
            topTrailingRadius: 18,
            style: .continuous
        )
    }

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            AssistantAvatar()

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(Theme.inkSecondary)
                            .frame(width: 5, height: 5)
                            .opacity(pulsePhase == index ? 1.0 : 0.3)
                    }
                }

                Text("Thinking…")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(Theme.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Theme.surface)
            .clipShape(pillShape)
            .overlay(pillShape.stroke(Theme.border, lineWidth: 1))
            .shadow(color: Theme.ink.opacity(0.04), radius: 2, x: 0, y: 1)

            Spacer()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 350_000_000)
                withAnimation(.easeInOut(duration: 0.25)) {
                    pulsePhase = (pulsePhase + 1) % 3
                }
            }
        }
    }
}

private struct ErrorRow: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatar()

            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(Theme.errorText)

                Button(action: onRetry) {
                    Text("Retry")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.errorText)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Color.white)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Theme.errorBorder, lineWidth: 1)
                        )
                        .cornerRadius(8)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.errorBg)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.errorBorder, lineWidth: 1)
            )
            .cornerRadius(14)

            Spacer(minLength: 28)
        }
    }
}

private struct ComposerDock: View {
    @Binding var draft: String
    let canSend: Bool
    let onSend: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField("Ask about plans, billing, or your order…", text: $draft)
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundColor(Theme.ink)
                    .submitLabel(.send)
                    .onSubmit {
                        if canSend {
                            onSend()
                        }
                    }
                    .accessibilityIdentifier("chatInput")

                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(canSend ? Theme.accent : Theme.disabled)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .disabled(!canSend)
                .accessibilityIdentifier("sendButton")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(Theme.canvas)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.border, lineWidth: 1)
            )
            .cornerRadius(14)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.surface.ignoresSafeArea(edges: .bottom))
        }
    }
}
