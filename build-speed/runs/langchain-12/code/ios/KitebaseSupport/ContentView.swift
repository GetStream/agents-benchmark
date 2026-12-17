import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ZStack {
                KiteTheme.canvas.ignoresSafeArea()

                if viewModel.isEmpty {
                    emptyStateView
                } else {
                    conversationScrollView
                }
            }

            composerDock
        }
        .background(KiteTheme.canvas)
        .preferredColorScheme(.light)
    }

    // MARK: - 1. Header Bar

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(KiteTheme.accent)
                    KiteMarkView(size: 18, inverted: false)
                }
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundColor(KiteTheme.ink)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(KiteTheme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(KiteTheme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button(action: { viewModel.startNewChat() }) {
                    Text("New chat")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(KiteTheme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KiteTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KiteTheme.border, lineWidth: 1)
                        )
                }
                .disabled(viewModel.isEmpty)
                .opacity(viewModel.isEmpty ? 0.45 : 1.0)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)

            Rectangle()
                .fill(KiteTheme.border)
                .frame(height: 1)
        }
        .background(KiteTheme.surface.ignoresSafeArea(edges: .top))
    }

    // MARK: - 2. Empty State

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 56)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KiteTheme.accent)
                        .shadow(color: KiteTheme.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                    KiteMarkView(size: 26, inverted: false)
                }
                .frame(width: 48, height: 48)
                .padding(.bottom, 16)
                .accessibilityHidden(true)

                Text("How can we help?")
                    .font(.system(size: 22.5, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundColor(KiteTheme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .lineSpacing(4)
                    .multilineTextAlignment(.center)
                    .foregroundColor(KiteTheme.inkSecondary)
                    .frame(maxWidth: 300)
                    .padding(.bottom, 24)

                VStack(spacing: 10) {
                    ForEach(ChatViewModel.starterPrompts) { item in
                        Button(action: { viewModel.sendStarter(item.prompt) }) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.eyebrow)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundColor(KiteTheme.accent)

                                    Text(item.prompt)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(KiteTheme.ink)
                                        .multilineTextAlignment(.leading)
                                }

                                Spacer(minLength: 6)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(KiteTheme.inkMuted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(KiteTheme.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(KiteTheme.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)

                Spacer(minLength: 40)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - 3. Conversation Thread

    private var conversationScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (never LazyVStack) so all replies stay in the accessibility tree
                VStack(spacing: 14) {
                    ForEach(viewModel.messages) { msg in
                        if msg.role == .user {
                            userBubbleRow(msg.content)
                                .id(msg.id)
                        } else {
                            assistantBubbleRow(msg.content)
                                .id(msg.id)
                        }
                    }

                    if viewModel.isThinking {
                        thinkingRow
                            .id("thinking-indicator")
                    }

                    if let err = viewModel.errorState {
                        errorRow(err)
                            .id("error-indicator")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: viewModel.isThinking) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: viewModel.errorState) { _, _ in
                scrollToBottom(proxy: proxy)
            }
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            if viewModel.errorState != nil {
                proxy.scrollTo("error-indicator", anchor: .bottom)
            } else if viewModel.isThinking {
                proxy.scrollTo("thinking-indicator", anchor: .bottom)
            } else if let last = viewModel.messages.last {
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
    }

    private func userBubbleRow(_ text: String) -> some View {
        HStack {
            Spacer(minLength: 48)
            Text(text)
                .font(.system(size: 14, weight: .regular))
                .lineSpacing(4)
                .foregroundColor(.white)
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
                    .fill(KiteTheme.accent)
                )
        }
    }

    private func assistantBubbleRow(_ markdown: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatarView()
                .padding(.top, 18)

            VStack(alignment: .leading, spacing: 4) {
                // Sender label kept OUTSIDE the assistantMessage element
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(KiteTheme.inkSecondary)
                    .padding(.leading, 2)

                Text(MarkdownRenderer.render(markdown))
                    .lineSpacing(4)
                    .tint(KiteTheme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("assistantMessage")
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
                        .fill(KiteTheme.surface)
                        .shadow(color: KiteTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
                    )
                    .overlay(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 18,
                            bottomLeadingRadius: 4,
                            bottomTrailingRadius: 18,
                            topTrailingRadius: 18,
                            style: .continuous
                        )
                        .stroke(KiteTheme.border, lineWidth: 1)
                    )
            }

            Spacer(minLength: 20)
        }
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 9) {
            AssistantAvatarView()

            ThinkingPillView()

            Spacer(minLength: 20)
        }
    }

    private func errorRow(_ err: ChatErrorState) -> some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatarView()

            VStack(alignment: .leading, spacing: 8) {
                Text(err.message)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(KiteTheme.errorText)

                Button(action: { viewModel.retryLastError() }) {
                    Text("Retry")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(KiteTheme.errorText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KiteTheme.errorBorder, lineWidth: 1)
                        )
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KiteTheme.errorBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KiteTheme.errorBorder, lineWidth: 1)
            )

            Spacer(minLength: 20)
        }
    }

    // MARK: - 4. Bottom Composer Dock

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KiteTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $viewModel.draft,
                    prompt: Text("Ask about plans, billing, or your order…")
                        .foregroundColor(KiteTheme.inkMuted)
                )
                .font(.system(size: 14.5))
                .foregroundColor(KiteTheme.ink)
                .focused($isInputFocused)
                .submitLabel(.send)
                .onSubmit {
                    viewModel.sendDraft()
                }
                .accessibilityIdentifier("chatInput")

                Button(action: {
                    viewModel.sendDraft()
                }) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(viewModel.canSend ? KiteTheme.accent : KiteTheme.disabled)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    .frame(width: 36, height: 36)
                }
                .disabled(!viewModel.canSend)
                .accessibilityIdentifier("sendButton")
                .accessibilityLabel("Send")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KiteTheme.canvas)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isInputFocused ? KiteTheme.accent : KiteTheme.border, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(KiteTheme.surface.ignoresSafeArea(edges: .bottom))
    }
}

private struct ThinkingPillView: View {
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { idx in
                    Circle()
                        .fill(KiteTheme.inkSecondary)
                        .frame(width: 5, height: 5)
                        .opacity(pulse ? 1.0 : 0.3)
                        .animation(
                            .easeInOut(duration: 0.7)
                                .repeatForever(autoreverses: true)
                                .delay(Double(idx) * 0.2),
                            value: pulse
                        )
                }
            }

            Text("Thinking…")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundColor(KiteTheme.inkSecondary)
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
            .fill(KiteTheme.surface)
            .shadow(color: KiteTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
        )
        .overlay(
            UnevenRoundedRectangle(
                topLeadingRadius: 18,
                bottomLeadingRadius: 4,
                bottomTrailingRadius: 18,
                topTrailingRadius: 18,
                style: .continuous
            )
            .stroke(KiteTheme.border, lineWidth: 1)
        )
        .onAppear {
            pulse = true
        }
    }
}
