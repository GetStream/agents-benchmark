import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ZStack {
                KitebaseTheme.canvas
                    .ignoresSafeArea()

                if !viewModel.hasConversation {
                    emptyStateView
                } else {
                    conversationThreadView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            composerDock
        }
        .background(KitebaseTheme.canvas)
    }

    // MARK: - Header

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(KitebaseTheme.accent)
                    KiteMarkView(inverted: false, size: 18)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundColor(KitebaseTheme.ink)

                    HStack(spacing: 5.5) {
                        Circle()
                            .fill(KitebaseTheme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(KitebaseTheme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button(action: {
                    viewModel.newChat()
                }) {
                    Text("New chat")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(KitebaseTheme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KitebaseTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(KitebaseTheme.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.hasConversation)
                .opacity(viewModel.hasConversation ? 1.0 : 0.45)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(KitebaseTheme.surface)

            Rectangle()
                .fill(KitebaseTheme.border)
                .frame(height: 1)
        }
        .background(KitebaseTheme.surface.ignoresSafeArea(edges: .top))
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 48)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KitebaseTheme.accent)
                        .shadow(color: KitebaseTheme.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                    KiteMarkView(inverted: false, size: 26)
                }
                .frame(width: 48, height: 48)

                Text("How can we help?")
                    .font(.system(size: 22.5, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundColor(KitebaseTheme.ink)
                    .padding(.top, 16)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .lineSpacing(3.5)
                    .multilineTextAlignment(.center)
                    .foregroundColor(KitebaseTheme.inkSecondary)
                    .padding(.horizontal, 32)
                    .padding(.top, 8)

                VStack(spacing: 10) {
                    ForEach(viewModel.starterPrompts) { item in
                        Button(action: {
                            isInputFocused = false
                            viewModel.sendStarter(item.prompt)
                        }) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.eyebrow)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundColor(KitebaseTheme.accent)
                                    Text(item.prompt)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(KitebaseTheme.ink)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Spacer(minLength: 4)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(KitebaseTheme.inkMuted)
                            }
                            .padding(.horizontal, 15)
                            .padding(.vertical, 13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(KitebaseTheme.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(KitebaseTheme.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 24)

                Spacer(minLength: 32)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Conversation Thread

    private var conversationThreadView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) so all replies remain in the accessibility tree
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(viewModel.messages) { message in
                        if message.role == .user {
                            userMessageRow(message)
                                .id(message.id)
                        } else {
                            assistantMessageRow(message)
                                .id(message.id)
                        }
                    }

                    if viewModel.isLoading {
                        thinkingRow
                            .id("thinking-indicator")
                    }

                    if let error = viewModel.errorMessage {
                        errorRow(error)
                            .id("error-card")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("thread-bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.isLoading) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
        }
    }

    private func userMessageRow(_ message: ChatMessage) -> some View {
        HStack {
            Spacer(minLength: 48)
            Text(message.text)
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
                    .fill(KitebaseTheme.accent)
                )
        }
    }

    private func assistantMessageRow(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatarView()
                .padding(.top, 18)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(KitebaseTheme.inkSecondary)
                    .padding(.leading, 2)

                Text(MarkdownFormatter.attributed(message.text))
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)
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
                        .fill(KitebaseTheme.surface)
                        .shadow(color: KitebaseTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
                    )
                    .overlay(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 18,
                            bottomLeadingRadius: 4,
                            bottomTrailingRadius: 18,
                            topTrailingRadius: 18,
                            style: .continuous
                        )
                        .strokeBorder(KitebaseTheme.border, lineWidth: 1)
                    )
                    .accessibilityIdentifier("assistantMessage")
            }

            Spacer(minLength: 24)
        }
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 9) {
            AssistantAvatarView()

            ThinkingPillView()

            Spacer(minLength: 24)
        }
    }

    private func errorRow(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatarView()

            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(KitebaseTheme.errorText)
                    .fixedSize(horizontal: false, vertical: true)

                if viewModel.lastFailedPrompt != nil {
                    Button(action: {
                        viewModel.retryLast()
                    }) {
                        Text("Retry")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(KitebaseTheme.errorText)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(KitebaseTheme.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(KitebaseTheme.errorBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KitebaseTheme.errorBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(KitebaseTheme.errorBorder, lineWidth: 1)
            )

            Spacer(minLength: 24)
        }
    }

    // MARK: - Composer Dock

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KitebaseTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField("Ask about plans, billing, or your order…", text: $viewModel.draft)
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundColor(KitebaseTheme.ink)
                    .focused($isInputFocused)
                    .submitLabel(.send)
                    .onSubmit {
                        viewModel.sendCurrentDraft()
                    }
                    .accessibilityIdentifier("chatInput")

                Button(action: {
                    viewModel.sendCurrentDraft()
                }) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(viewModel.canSend ? KitebaseTheme.accent : KitebaseTheme.disabled)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canSend)
                .accessibilityIdentifier("sendButton")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KitebaseTheme.canvas)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isInputFocused ? KitebaseTheme.accent : KitebaseTheme.border,
                        lineWidth: 1
                    )
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KitebaseTheme.surface)
        }
        .background(KitebaseTheme.surface.ignoresSafeArea(edges: .bottom))
    }
}

private struct ThinkingPillView: View {
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(KitebaseTheme.inkSecondary)
                        .frame(width: 5, height: 5)
                        .opacity(pulse ? 0.9 : 0.28)
                        .animation(
                            .easeInOut(duration: 0.65)
                                .repeatForever(autoreverses: true)
                                .delay(Double(index) * 0.18),
                            value: pulse
                        )
                }
            }
            Text("Thinking…")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundColor(KitebaseTheme.inkSecondary)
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
            .fill(KitebaseTheme.surface)
            .shadow(color: KitebaseTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
        )
        .overlay(
            UnevenRoundedRectangle(
                topLeadingRadius: 18,
                bottomLeadingRadius: 4,
                bottomTrailingRadius: 18,
                topTrailingRadius: 18,
                style: .continuous
            )
            .strokeBorder(KitebaseTheme.border, lineWidth: 1)
        )
        .onAppear {
            pulse = true
        }
    }
}
