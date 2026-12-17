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
        .background(KiteTheme.canvas.ignoresSafeArea())
    }

    // MARK: - 1. Header Bar
    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(KiteTheme.accent)
                        .frame(width: 32, height: 32)
                    KiteMarkView(size: 19, inverted: false)
                }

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

                Spacer()

                Button {
                    viewModel.resetConversation()
                } label: {
                    Text("New chat")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(KiteTheme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(KiteTheme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KiteTheme.border, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .disabled(viewModel.isEmpty)
                .opacity(viewModel.isEmpty ? 0.45 : 1.0)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .background(KiteTheme.surface)

            Rectangle()
                .fill(KiteTheme.border)
                .frame(height: 1)
        }
        .background(KiteTheme.surface.ignoresSafeArea(edges: .top))
    }

    // MARK: - 2 & 3. Empty State / Conversation Thread
    private var middleCanvas: some View {
        Group {
            if viewModel.isEmpty {
                emptyStateView
            } else {
                threadView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(KiteTheme.canvas)
    }

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 48)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KiteTheme.accent)
                        .frame(width: 48, height: 48)
                        .shadow(color: KiteTheme.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                    KiteMarkView(size: 27, inverted: false)
                }
                .padding(.bottom, 16)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundColor(KiteTheme.ink)
                    .padding(.bottom, 7)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(KiteTheme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3.5)
                    .frame(maxWidth: 300)
                    .padding(.bottom, 26)

                VStack(spacing: 10) {
                    ForEach(StarterPrompt.defaults) { item in
                        Button {
                            isInputFocused = false
                            viewModel.sendStarter(item.prompt)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.eyebrow)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.55)
                                        .foregroundColor(KiteTheme.accent)
                                    Text(item.prompt)
                                        .font(.system(size: 13.75, weight: .medium))
                                        .foregroundColor(KiteTheme.ink)
                                        .multilineTextAlignment(.leading)
                                }

                                Spacer(minLength: 4)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(KiteTheme.inkMuted)
                            }
                            .padding(.horizontal, 15)
                            .padding(.vertical, 13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(KiteTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .stroke(KiteTheme.border, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: 440)

                Spacer(minLength: 36)
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
        }
    }

    private var threadView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) keeps scrolled replies in the accessibility tree
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(viewModel.messages) { message in
                        if message.role == .user {
                            userBubbleRow(message)
                                .id(message.id)
                        } else {
                            assistantBubbleRow(message)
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
                        .frame(height: 4)
                        .id("thread-bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }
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

    private func userBubbleRow(_ message: ChatMessage) -> some View {
        HStack {
            Spacer(minLength: 56)
            Text(message.content)
                .font(.system(size: 14.25, weight: .regular))
                .lineSpacing(3.5)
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

    private func assistantBubbleRow(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 9) {
            assistantAvatar
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(KiteTheme.inkSecondary)
                    .padding(.leading, 2)

                Text(MarkdownFormatter.attributedString(from: message.content))
                    .font(.system(size: 14.25, weight: .regular))
                    .lineSpacing(3.5)
                    .foregroundColor(KiteTheme.ink)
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
                    .accessibilityIdentifier("assistantMessage")
            }

            Spacer(minLength: 24)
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
            KiteMarkView(size: 15, inverted: true)
        }
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 9) {
            assistantAvatar

            HStack(spacing: 7) {
                PulsingDotsView()
                Text("Thinking…")
                    .font(.system(size: 13, weight: .regular))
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

            Spacer()
        }
    }

    private func errorRow(_ message: String) -> some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundColor(KiteTheme.errorText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            Button("Retry") {
                viewModel.retryLast()
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundColor(KiteTheme.errorText)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(KiteTheme.errorBorder, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(KiteTheme.errorBg)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KiteTheme.errorBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - 4. Bottom Composer Dock
    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KiteTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField(
                    "Ask about plans, billing, or your order…",
                    text: $viewModel.draft
                )
                .font(.system(size: 14.25))
                .foregroundColor(KiteTheme.ink)
                .tint(KiteTheme.accent)
                .autocorrectionDisabled(true)
                .focused($isInputFocused)
                .submitLabel(.send)
                .disabled(viewModel.isLoading)
                .onSubmit {
                    viewModel.sendCurrentDraft()
                }
                .accessibilityIdentifier("chatInput")

                Button {
                    isInputFocused = false
                    viewModel.sendCurrentDraft()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(viewModel.canSend ? KiteTheme.accent : KiteTheme.disabled)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canSend)
                .accessibilityIdentifier("sendButton")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(KiteTheme.canvas)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isInputFocused ? KiteTheme.accent : KiteTheme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KiteTheme.surface)
        }
        .background(KiteTheme.surface.ignoresSafeArea(edges: .bottom))
    }
}

private struct PulsingDotsView: View {
    @State private var activeIndex = 0
    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(KiteTheme.inkSecondary)
                    .frame(width: 5, height: 5)
                    .opacity(activeIndex == index ? 0.9 : 0.3)
                    .animation(.easeInOut(duration: 0.25), value: activeIndex)
            }
        }
        .onReceive(timer) { _ in
            activeIndex = (activeIndex + 1) % 3
        }
    }
}
