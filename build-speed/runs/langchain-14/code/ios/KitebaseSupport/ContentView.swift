import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            middleCanvas
            composerDock
        }
        .background(KitebaseTheme.canvas.ignoresSafeArea())
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(KitebaseTheme.accent)
                    KiteMarkView()
                        .padding(6)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.23)
                        .foregroundColor(KitebaseTheme.ink)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(KitebaseTheme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(KitebaseTheme.inkSecondary)
                    }
                }

                Spacer()

                Button {
                    viewModel.startNewChat()
                } label: {
                    Text("New chat")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(KitebaseTheme.inkSecondary)
                        .padding(.vertical, 6)
                        .padding(.horizontal, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KitebaseTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KitebaseTheme.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canStartNewChat)
                .opacity(viewModel.canStartNewChat ? 1.0 : 0.45)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .background(KitebaseTheme.surface)

            Rectangle()
                .fill(KitebaseTheme.border)
                .frame(height: 1)
        }
        .background(KitebaseTheme.surface.ignoresSafeArea(edges: .top))
    }

    // MARK: - Middle Scrollable Canvas

    private var middleCanvas: some View {
        Group {
            if viewModel.messages.isEmpty && !viewModel.isThinking && viewModel.errorMessage == nil {
                emptyStateView
            } else {
                conversationThreadView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(KitebaseTheme.canvas)
    }

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 48)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KitebaseTheme.accent)
                        .shadow(color: KitebaseTheme.accent.opacity(0.18), radius: 12, x: 0, y: 6)
                    KiteMarkView()
                        .padding(10)
                }
                .frame(width: 48, height: 48)
                .padding(.bottom, 16)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.55)
                    .foregroundColor(KitebaseTheme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .lineSpacing(4)
                    .multilineTextAlignment(.center)
                    .foregroundColor(KitebaseTheme.inkSecondary)
                    .frame(maxWidth: 300)
                    .padding(.bottom, 24)

                VStack(spacing: 10) {
                    ForEach(viewModel.starterPrompts) { item in
                        Button {
                            viewModel.sendStarter(item)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.category)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundColor(KitebaseTheme.accent)
                                    Text(item.prompt)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(KitebaseTheme.ink)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(KitebaseTheme.inkMuted)
                            }
                            .padding(.vertical, 12)
                            .padding(.horizontal, 14)
                            .frame(maxWidth: 440, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(KitebaseTheme.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(KitebaseTheme.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)

                Spacer(minLength: 32)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var conversationThreadView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) so all scrolled replies stay in the accessibility tree
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(viewModel.messages) { msg in
                        if msg.role == .user {
                            userBubbleRow(msg)
                        } else {
                            assistantBubbleRow(msg)
                        }
                    }

                    if viewModel.isThinking {
                        thinkingRow
                            .id("thinking-indicator")
                    }

                    if let err = viewModel.errorMessage {
                        errorRow(err)
                            .id("error-indicator")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("thread-bottom")
                }
                .padding(.vertical, 16)
                .padding(.horizontal, 14)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.isThinking) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.errorMessage) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
        }
    }

    private func userBubbleRow(_ msg: ChatMessage) -> some View {
        HStack {
            Spacer(minLength: 52)
            Text(msg.content)
                .font(.system(size: 14.5, weight: .regular))
                .lineSpacing(3.5)
                .foregroundColor(.white)
                .padding(.vertical, 10)
                .padding(.horizontal, 14)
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
        .id(msg.id)
    }

    private func assistantBubbleRow(_ msg: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 9) {
            assistantAvatar
                .padding(.top, 19)

            VStack(alignment: .leading, spacing: 5) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(KitebaseTheme.inkSecondary)
                    .padding(.leading, 2)

                Text(MarkdownBuilder.attributedString(from: msg.content))
                    .lineSpacing(4)
                    .tint(KitebaseTheme.accent)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("assistantMessage")
                    .padding(.vertical, 12)
                    .padding(.horizontal, 15)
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
                        .stroke(KitebaseTheme.border, lineWidth: 1)
                    )
            }

            Spacer(minLength: 24)
        }
        .id(msg.id)
    }

    private var assistantAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(KitebaseTheme.accentSoft)
            KiteMarkView(inverted: true)
                .padding(4.5)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(KitebaseTheme.accentBorder, lineWidth: 1)
        )
        .frame(width: 26, height: 26)
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 9) {
            assistantAvatar
            ThinkingPillView()
            Spacer()
        }
    }

    private func errorRow(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            assistantAvatar
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(KitebaseTheme.errorText)
                Button {
                    viewModel.retryLast()
                } label: {
                    Text("Retry")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(KitebaseTheme.errorText)
                        .padding(.vertical, 5)
                        .padding(.horizontal, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KitebaseTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KitebaseTheme.errorBorder, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 11)
            .padding(.horizontal, 14)
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 14,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 14,
                    topTrailingRadius: 14,
                    style: .continuous
                )
                .fill(KitebaseTheme.errorBg)
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 14,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 14,
                    topTrailingRadius: 14,
                    style: .continuous
                )
                .stroke(KitebaseTheme.errorBorder, lineWidth: 1)
            )
            Spacer(minLength: 24)
        }
    }

    // MARK: - Bottom Composer Dock

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KitebaseTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField("Ask about plans, billing, or your order…", text: $viewModel.draft)
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundColor(KitebaseTheme.ink)
                    .submitLabel(.send)
                    .focused($isInputFocused)
                    .onSubmit {
                        viewModel.sendDraft()
                    }
                    .accessibilityIdentifier("chatInput")

                Button {
                    viewModel.sendDraft()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(viewModel.canSend ? KitebaseTheme.accent : KitebaseTheme.disabled)
                        )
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
                    .stroke(isInputFocused ? KitebaseTheme.accent : KitebaseTheme.border, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KitebaseTheme.surface)
        }
        .background(KitebaseTheme.surface.ignoresSafeArea(edges: .bottom))
    }
}

private struct ThinkingPillView: View {
    @State private var phase: Int = 0
    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 9) {
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { idx in
                    Circle()
                        .fill(KitebaseTheme.inkSecondary)
                        .frame(width: 6, height: 6)
                        .opacity(phase == idx ? 0.9 : 0.25)
                        .animation(.easeInOut(duration: 0.3), value: phase)
                }
            }

            Text("Thinking…")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundColor(KitebaseTheme.inkSecondary)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 14)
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
            .stroke(KitebaseTheme.border, lineWidth: 1)
        )
        .onReceive(timer) { _ in
            phase = (phase + 1) % 3
        }
    }
}
