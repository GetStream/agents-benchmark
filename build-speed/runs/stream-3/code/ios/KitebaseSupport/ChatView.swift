import SwiftUI

struct ChatView: View {
    @StateObject private var viewModel = ChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            canvasArea
            composerDock
        }
        .background(Theme.canvas.ignoresSafeArea())
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Theme.accent)
                        .frame(width: 32, height: 32)
                    KiteMarkView(inverted: false, size: 18)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.23)
                        .foregroundStyle(Theme.ink)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(Theme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(Theme.inkSecondary)
                    }
                }
            }

            Spacer(minLength: 8)

            Button(action: { viewModel.startNewChat() }) {
                Text("New chat")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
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
            .buttonStyle(.plain)
            .opacity(viewModel.isEmpty ? 0.45 : 1.0)
            .disabled(viewModel.isEmpty)
            .accessibilityIdentifier("newChatButton")
        }
        .padding(.horizontal, 14)
        .frame(height: 56)
        .background(Theme.surface.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
    }

    @ViewBuilder
    private var canvasArea: some View {
        if viewModel.isEmpty {
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 48)

                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Theme.accent)
                            .frame(width: 48, height: 48)
                            .shadow(color: Theme.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                        KiteMarkView(inverted: false, size: 25)
                    }
                    .padding(.bottom, 16)

                    Text("How can we help?")
                        .font(.system(size: 22.5, weight: .semibold))
                        .tracking(-0.5)
                        .foregroundStyle(Theme.ink)
                        .padding(.bottom, 8)

                    Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                        .font(.system(size: 14.25, weight: .regular))
                        .lineSpacing(3)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.inkSecondary)
                        .frame(maxWidth: 310)
                        .padding(.bottom, 24)

                    VStack(spacing: 10) {
                        ForEach(StarterPrompt.defaults) { item in
                            Button(action: { viewModel.sendStarter(item) }) {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.category)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .tracking(0.5)
                                            .foregroundStyle(Theme.accent)

                                        Text(item.prompt)
                                            .font(.system(size: 13.75, weight: .medium))
                                            .foregroundStyle(Theme.ink)
                                            .multilineTextAlignment(.leading)
                                    }

                                    Spacer(minLength: 8)

                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(Theme.inkMuted)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                                        .fill(Theme.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                                        .stroke(Theme.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: 440)

                    Spacer(minLength: 36)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.canvas)
            .onTapGesture { isInputFocused = false }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(viewModel.messages) { message in
                            if message.role == .user {
                                userRow(message)
                                    .id(message.id)
                            } else {
                                assistantRow(message)
                                    .id(message.id)
                            }
                        }

                        if viewModel.isThinking {
                            thinkingRow
                                .id("thinking-indicator")
                        }

                        if let errMsg = viewModel.errorMessage {
                            errorRow(errMsg)
                                .id("error-card")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Theme.canvas)
                .onChange(of: viewModel.messages.count) { _, _ in
                    scrollToBottom(proxy: proxy)
                }
                .onChange(of: viewModel.isThinking) { _, _ in
                    scrollToBottom(proxy: proxy)
                }
                .onChange(of: viewModel.errorMessage) { _, _ in
                    scrollToBottom(proxy: proxy)
                }
            }
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            if viewModel.errorMessage != nil {
                proxy.scrollTo("error-card", anchor: .bottom)
            } else if viewModel.isThinking {
                proxy.scrollTo("thinking-indicator", anchor: .bottom)
            } else if let last = viewModel.messages.last {
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
    }

    private func userRow(_ message: ChatMessage) -> some View {
        HStack(spacing: 0) {
            Spacer(minLength: 48)
            Text(message.content)
                .font(.system(size: 14.25, weight: .regular))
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
                    .fill(Theme.accent)
                )
        }
    }

    private func assistantRow(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 9) {
            assistantAvatar
                .padding(.top, 19)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.leading, 2)

                Text(MarkdownFormatter.attributedString(from: message.content))
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("assistantMessage")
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
            }

            Spacer(minLength: 20)
        }
    }

    private var assistantAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.accentSoft)
                .frame(width: 26, height: 26)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Theme.accentBorder, lineWidth: 1)
                .frame(width: 26, height: 26)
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
                    .foregroundStyle(Theme.inkSecondary)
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

            Spacer(minLength: 20)
        }
    }

    private func errorRow(_ message: String) -> some View {
        HStack(alignment: .center, spacing: 9) {
            assistantAvatar

            HStack(spacing: 10) {
                Text(message)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(Theme.errorText)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: { viewModel.retryLastPrompt() }) {
                    Text("Retry")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.errorText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Theme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Theme.errorBorder, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.errorBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.errorBorder, lineWidth: 1)
            )

            Spacer(minLength: 20)
        }
    }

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
                .font(.system(size: 14.25, weight: .regular))
                .foregroundStyle(Theme.ink)
                .focused($isInputFocused)
                .submitLabel(.send)
                .onSubmit {
                    viewModel.sendDraft()
                }
                .accessibilityIdentifier("chatInput")

                Button(action: { viewModel.sendDraft() }) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(viewModel.canSend ? Theme.accent : Theme.disabled)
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

struct ThinkingDotsView: View {
    @State private var activeIndex: Int = 0
    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Theme.inkSecondary)
                    .frame(width: 5, height: 5)
                    .opacity(activeIndex == index ? 1.0 : 0.32)
                    .animation(.easeInOut(duration: 0.28), value: activeIndex)
            }
        }
        .onReceive(timer) { _ in
            activeIndex = (activeIndex + 1) % 3
        }
        .accessibilityHidden(true)
    }
}
