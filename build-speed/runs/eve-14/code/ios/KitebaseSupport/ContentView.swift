import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Group {
                if viewModel.messages.isEmpty && !viewModel.isLoading {
                    emptyStateView
                } else {
                    conversationThread
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(KiteTheme.canvas)

            composerDock
        }
        .background(KiteTheme.canvas)
        .preferredColorScheme(.light)
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(KiteTheme.accent)
                        .frame(width: 32, height: 32)
                    KiteMarkView(inverted: false, size: 18)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(KiteTheme.ink)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(KiteTheme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(KiteTheme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    viewModel.startNewChat()
                } label: {
                    Text("New chat")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(KiteTheme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(KiteTheme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KiteTheme.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(viewModel.messages.isEmpty && !viewModel.isLoading)
                .opacity((viewModel.messages.isEmpty && !viewModel.isLoading) ? 0.45 : 1.0)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 16)
            .frame(height: 56)

            Rectangle()
                .fill(KiteTheme.border)
                .frame(height: 1)
        }
        .background(KiteTheme.surface.ignoresSafeArea(edges: .top))
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 44)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KiteTheme.accent)
                        .frame(width: 48, height: 48)
                        .shadow(color: KiteTheme.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                    KiteMarkView(inverted: false, size: 25)
                }
                .padding(.bottom, 16)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundStyle(KiteTheme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(KiteTheme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .frame(maxWidth: 310)
                    .padding(.bottom, 26)

                VStack(spacing: 10) {
                    ForEach(kitebaseStarterPrompts) { item in
                        Button {
                            viewModel.sendPrompt(item.prompt)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.category)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundStyle(KiteTheme.accent)

                                    Text(item.prompt)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(KiteTheme.ink)
                                        .multilineTextAlignment(.leading)
                                        .lineSpacing(2)
                                }

                                Spacer(minLength: 8)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(KiteTheme.inkMuted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(KiteTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .stroke(KiteTheme.border, lineWidth: 1)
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
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Conversation Thread

    private var conversationThread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) so all replies remain accessible in multi-turn conversations.
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(viewModel.messages) { message in
                        messageRow(message)
                            .id(message.id)
                    }

                    if viewModel.isLoading {
                        thinkingRow
                            .id("thinking-indicator")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: viewModel.isLoading) { _, _ in
                scrollToBottom(proxy: proxy)
            }
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            if viewModel.isLoading {
                proxy.scrollTo("thinking-indicator", anchor: .bottom)
            } else if let last = viewModel.messages.last {
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
    }

    @ViewBuilder
    private func messageRow(_ message: ChatMessage) -> some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 52)
                Text(message.content)
                    .font(.system(size: 14.5, weight: .regular))
                    .lineSpacing(3)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(KiteTheme.accent)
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

        case .assistant:
            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(KiteTheme.inkSecondary)
                    .padding(.leading, 36)

                HStack(alignment: .top, spacing: 10) {
                    assistantAvatar

                    Text(MarkdownRenderer.attributedString(from: message.content))
                        .lineSpacing(3)
                        .tint(KiteTheme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("assistantMessage")
                        .padding(.horizontal, 15)
                        .padding(.vertical, 12)
                        .background(KiteTheme.surface)
                        .clipShape(
                            UnevenRoundedRectangle(
                                topLeadingRadius: 18,
                                bottomLeadingRadius: 4,
                                bottomTrailingRadius: 18,
                                topTrailingRadius: 18,
                                style: .continuous
                            )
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
                        .shadow(color: KiteTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)

                    Spacer(minLength: 18)
                }
            }

        case .error(let retryPrompt):
            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(KiteTheme.inkSecondary)
                    .padding(.leading, 36)

                HStack(alignment: .top, spacing: 10) {
                    assistantAvatar

                    VStack(alignment: .leading, spacing: 8) {
                        Text(message.content)
                            .font(.system(size: 13.5, weight: .regular))
                            .foregroundStyle(KiteTheme.errorText)

                        Button {
                            viewModel.retry(prompt: retryPrompt)
                        } label: {
                            Text("Retry")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(KiteTheme.errorText)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(KiteTheme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(KiteTheme.errorBorder, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(KiteTheme.errorBg)
                    .clipShape(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 18,
                            bottomLeadingRadius: 4,
                            bottomTrailingRadius: 18,
                            topTrailingRadius: 18,
                            style: .continuous
                        )
                    )
                    .overlay(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 18,
                            bottomLeadingRadius: 4,
                            bottomTrailingRadius: 18,
                            topTrailingRadius: 18,
                            style: .continuous
                        )
                        .stroke(KiteTheme.errorBorder, lineWidth: 1)
                    )

                    Spacer(minLength: 18)
                }
            }
        }
    }

    private var assistantAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(KiteTheme.accentSoft)
                .frame(width: 26, height: 26)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(KiteTheme.accentBorder, lineWidth: 1)
                )
            KiteMarkView(inverted: true, size: 14)
        }
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 10) {
            assistantAvatar

            ThinkingPillView()

            Spacer(minLength: 24)
        }
    }

    // MARK: - Bottom Composer Dock

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KiteTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField("Ask about plans, billing, or your order…", text: $viewModel.draft)
                    .font(.system(size: 14.5))
                    .foregroundStyle(KiteTheme.ink)
                    .tint(KiteTheme.accent)
                    .submitLabel(.send)
                    .disabled(viewModel.isLoading)
                    .focused($isInputFocused)
                    .onSubmit {
                        viewModel.sendCurrentDraft()
                    }
                    .accessibilityIdentifier("chatInput")

                Button {
                    viewModel.sendCurrentDraft()
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(viewModel.canSend ? KiteTheme.accent : KiteTheme.disabled)
                            .frame(width: 36, height: 36)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.white)
                    }
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canSend)
                .accessibilityIdentifier("sendButton")
                .accessibilityLabel("Send")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(KiteTheme.canvas)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
    @State private var phase: Int = 0
    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(KiteTheme.inkSecondary)
                        .frame(width: 5, height: 5)
                        .opacity(phase == index ? 0.9 : 0.3)
                }
            }
            Text("Thinking…")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(KiteTheme.inkSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(KiteTheme.surface)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: 18,
                bottomLeadingRadius: 4,
                bottomTrailingRadius: 18,
                topTrailingRadius: 18,
                style: .continuous
            )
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
        .onReceive(timer) { _ in
            withAnimation(.easeInOut(duration: 0.25)) {
                phase = (phase + 1) % 3
            }
        }
    }
}
