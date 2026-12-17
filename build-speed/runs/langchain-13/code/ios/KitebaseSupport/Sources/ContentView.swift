import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ZStack {
                Theme.canvas.ignoresSafeArea()
                if viewModel.isThreadEmpty {
                    emptyStateView
                } else {
                    conversationThread
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            composerDock
        }
        .background(Theme.canvas)
    }

    // MARK: - 1. Header bar

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Theme.accent)
                        .frame(width: 32, height: 32)
                    KiteMarkView(inverted: false, size: 18)
                }

                VStack(alignment: .leading, spacing: 1) {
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

                Button(action: {
                    viewModel.startNewChat()
                }) {
                    Text("New chat")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Theme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Theme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Theme.border, lineWidth: 1)
                        )
                }
                .disabled(viewModel.isThreadEmpty)
                .opacity(viewModel.isThreadEmpty ? 0.45 : 1.0)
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

    // MARK: - 2. Empty state

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 36)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.accent)
                        .frame(width: 48, height: 48)
                        .shadow(color: Theme.accent.opacity(0.18), radius: 10, x: 0, y: 5)
                    KiteMarkView(inverted: false, size: 26)
                }
                .padding(.bottom, 16)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundColor(Theme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(Theme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 300)
                    .padding(.bottom, 24)

                VStack(spacing: 10) {
                    ForEach(StarterPrompt.defaults) { item in
                        Button(action: {
                            isInputFocused = false
                            viewModel.sendStarter(item.prompt)
                        }) {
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
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Spacer(minLength: 8)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(Theme.inkMuted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: 440, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Theme.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)

                Spacer(minLength: 36)
            }
            .frame(maxWidth: .infinity, minHeight: 460)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - 3. Conversation thread

    private var conversationThread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Use regular VStack (not LazyVStack) so all replies remain accessible in UI tests.
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(viewModel.messages) { msg in
                        if msg.role == .user {
                            userBubbleRow(msg)
                        } else {
                            assistantBubbleRow(msg)
                        }
                    }

                    if viewModel.isLoading {
                        thinkingRow
                    }

                    if let errorState = viewModel.errorState {
                        errorRow(errorState)
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("threadBottomAnchor")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) { _, _ in
                scrollToBottom(proxy)
            }
            .onChange(of: viewModel.isLoading) { _, _ in
                scrollToBottom(proxy)
            }
            .onChange(of: viewModel.errorState) { _, _ in
                scrollToBottom(proxy)
            }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo("threadBottomAnchor", anchor: .bottom)
        }
    }

    private func userBubbleRow(_ message: ChatMessage) -> some View {
        HStack {
            Spacer(minLength: 56)
            Text(message.content)
                .font(.system(size: 14.5, weight: .regular))
                .lineSpacing(3)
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
                    .fill(Theme.accent)
                )
        }
    }

    private func assistantBubbleRow(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 9) {
            assistantAvatar
                .padding(.top, 19)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Theme.inkSecondary)
                    .padding(.leading, 2)

                MarkdownMessageView(markdown: message.content)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .background(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 18,
                            bottomLeadingRadius: 4,
                            bottomTrailingRadius: 18,
                            topTrailingRadius: 18,
                            style: .continuous
                        )
                        .fill(Theme.surface)
                        .shadow(color: Theme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
                    )
                    .overlay(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 18,
                            bottomLeadingRadius: 4,
                            bottomTrailingRadius: 18,
                            topTrailingRadius: 18,
                            style: .continuous
                        )
                        .stroke(Theme.border, lineWidth: 1)
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityLabel(MarkdownTextHelper.plainText(from: message.content))
                    .accessibilityIdentifier("assistantMessage")
            }

            Spacer(minLength: 24)
        }
    }

    private var assistantAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.accentSoft)
                .frame(width: 26, height: 26)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Theme.accentBorder, lineWidth: 1)
                )
            KiteMarkView(inverted: true, size: 14)
        }
        .accessibilityHidden(true)
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 9) {
            assistantAvatar

            HStack(spacing: 8) {
                ThinkingDotsView()
                Text("Thinking…")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(Theme.inkSecondary)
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
                .fill(Theme.surface)
                .shadow(color: Theme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18,
                    style: .continuous
                )
                .stroke(Theme.border, lineWidth: 1)
            )

            Spacer(minLength: 24)
        }
    }

    private func errorRow(_ errorState: ChatErrorState) -> some View {
        HStack(spacing: 10) {
            Text(errorState.message)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundColor(Theme.errorText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            Button(action: {
                viewModel.retryLastPrompt()
            }) {
                Text("Retry")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Theme.errorText)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Theme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Theme.errorBorder, lineWidth: 1)
                    )
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.errorBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.errorBorder, lineWidth: 1)
        )
    }

    // MARK: - 4. Bottom composer dock

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $viewModel.draft,
                    prompt: Text("Ask about plans, billing, or your order…")
                        .foregroundColor(Theme.inkMuted)
                )
                .font(.system(size: 14.5, weight: .regular))
                .foregroundColor(Theme.ink)
                .submitLabel(.send)
                .disabled(viewModel.isLoading)
                .focused($isInputFocused)
                .onSubmit {
                    viewModel.sendCurrentDraft()
                }
                .accessibilityIdentifier("chatInput")

                Button(action: {
                    isInputFocused = false
                    viewModel.sendCurrentDraft()
                }) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(viewModel.canSend ? Theme.accent : Theme.disabled)
                        )
                }
                .disabled(!viewModel.canSend)
                .accessibilityLabel("Send")
                .accessibilityIdentifier("sendButton")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.canvas)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isInputFocused ? Theme.accent : Theme.border, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.surface.ignoresSafeArea(edges: .bottom))
        }
    }
}

private struct ThinkingDotsView: View {
    @State private var phase: Int = 0
    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { idx in
                Circle()
                    .fill(Theme.inkSecondary)
                    .frame(width: 5, height: 5)
                    .opacity(phase == idx ? 0.95 : 0.3)
                    .animation(.easeInOut(duration: 0.25), value: phase)
            }
        }
        .onReceive(timer) { _ in
            phase = (phase + 1) % 3
        }
        .accessibilityHidden(true)
    }
}
