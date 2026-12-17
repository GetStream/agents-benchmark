import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ZStack {
                KBColor.canvas.ignoresSafeArea()

                if viewModel.messages.isEmpty {
                    emptyStateView
                } else {
                    conversationView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            composerDock
        }
        .background(KBColor.canvas)
    }

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(KBColor.accent)
                        .frame(width: 32, height: 32)
                    KiteMarkView(inverted: false, size: 18)
                }

                VStack(alignment: .leading, spacing: 1.5) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(KBColor.ink)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(KBColor.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12))
                            .foregroundStyle(KBColor.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button(action: {
                    viewModel.startNewChat()
                }) {
                    Text("New chat")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(KBColor.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(KBColor.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KBColor.border, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .disabled(viewModel.messages.isEmpty)
                .opacity(viewModel.messages.isEmpty ? 0.45 : 1.0)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(KBColor.surface.ignoresSafeArea(edges: .top))

            Rectangle()
                .fill(KBColor.border)
                .frame(height: 1)
        }
    }

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 42)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KBColor.accent)
                        .frame(width: 48, height: 48)
                        .shadow(color: KBColor.accent.opacity(0.18), radius: 14, x: 0, y: 8)
                    KiteMarkView(inverted: false, size: 26)
                }
                .padding(.bottom, 16)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundStyle(KBColor.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14))
                    .foregroundStyle(KBColor.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 320)
                    .padding(.bottom, 24)

                VStack(spacing: 10) {
                    ForEach(viewModel.starterPrompts) { item in
                        Button(action: {
                            viewModel.sendPrompt(item.prompt)
                        }) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.category)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.55)
                                        .foregroundStyle(KBColor.accent)
                                    Text(item.prompt)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(KBColor.ink)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(KBColor.inkMuted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: 440, alignment: .leading)
                            .background(KBColor.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(KBColor.border, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(viewModel.isSending)
                    }
                }
                .padding(.horizontal, 18)

                Spacer(minLength: 24)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var conversationView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Keep all replies in a regular VStack inside ScrollView for full XCUITest accessibility
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(viewModel.messages) { message in
                        messageRow(message)
                            .id(message.id)
                    }

                    if viewModel.isSending {
                        ThinkingRowView()
                            .id("thinking-indicator")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: viewModel.messages.count) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: viewModel.isSending) { _, _ in
                scrollToBottom(proxy: proxy)
            }
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            if viewModel.isSending {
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
                Spacer(minLength: 48)
                Text(message.text)
                    .font(.system(size: 14.5))
                    .lineSpacing(3)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(KBColor.accent)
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
            HStack(alignment: .top, spacing: 8) {
                assistantAvatar
                    .padding(.top, 18)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Kitebase Support")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(KBColor.inkSecondary)
                        .padding(.leading, 2)

                    Text(MarkdownRenderer.render(message.text))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 12)
                        .background(KBColor.surface)
                        .overlay(
                            UnevenRoundedRectangle(
                                topLeadingRadius: 18,
                                bottomLeadingRadius: 4,
                                bottomTrailingRadius: 18,
                                topTrailingRadius: 18,
                                style: .continuous
                            )
                            .stroke(KBColor.border, lineWidth: 1)
                        )
                        .clipShape(
                            UnevenRoundedRectangle(
                                topLeadingRadius: 18,
                                bottomLeadingRadius: 4,
                                bottomTrailingRadius: 18,
                                topTrailingRadius: 18,
                                style: .continuous
                            )
                        )
                        .shadow(color: KBColor.ink.opacity(0.04), radius: 2, x: 0, y: 1)
                        .accessibilityIdentifier("assistantMessage")
                }

                Spacer(minLength: 24)
            }

        case .error(let retryPrompt):
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(message.text)
                        .font(.system(size: 13.5))
                        .foregroundStyle(KBColor.errorText)
                        .lineSpacing(2)

                    Button(action: {
                        viewModel.sendPrompt(retryPrompt, isRetry: true)
                    }) {
                        Text("Retry")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(KBColor.errorText)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(KBColor.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(KBColor.errorBorder, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isSending)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(KBColor.errorBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(KBColor.errorBorder, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                Spacer(minLength: 32)
            }
        }
    }

    private var assistantAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(KBColor.accentSoft)
                .frame(width: 26, height: 26)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(KBColor.accentBorder, lineWidth: 1)
                )
            KiteMarkView(inverted: true, size: 15)
        }
    }

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KBColor.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField("Ask about plans, billing, or your order…", text: $viewModel.draft)
                    .font(.system(size: 14.5))
                    .foregroundStyle(KBColor.ink)
                    .tint(KBColor.accent)
                    .submitLabel(.send)
                    .focused($inputFocused)
                    .onSubmit {
                        viewModel.sendCurrentDraft()
                    }
                    .accessibilityIdentifier("chatInput")

                Button(action: {
                    viewModel.sendCurrentDraft()
                }) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 36, height: 36)
                        .background(viewModel.canSend ? KBColor.accent : KBColor.disabled)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .disabled(!viewModel.canSend)
                .accessibilityLabel("Send")
                .accessibilityIdentifier("sendButton")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(KBColor.canvas)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(inputFocused ? KBColor.accent : KBColor.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KBColor.surface.ignoresSafeArea(edges: .bottom))
        }
    }
}

private struct ThinkingRowView: View {
    @State private var pulse = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(KBColor.accentSoft)
                    .frame(width: 26, height: 26)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(KBColor.accentBorder, lineWidth: 1)
                    )
                KiteMarkView(inverted: true, size: 15)
            }

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(KBColor.inkSecondary)
                            .frame(width: 5, height: 5)
                            .opacity(pulse ? 1.0 : 0.3)
                            .animation(
                                .easeInOut(duration: 0.7)
                                    .repeatForever(autoreverses: true)
                                    .delay(Double(index) * 0.18),
                                value: pulse
                            )
                    }
                }
                Text("Thinking…")
                    .font(.system(size: 13.5))
                    .foregroundStyle(KBColor.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(KBColor.surface)
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18,
                    style: .continuous
                )
                .stroke(KBColor.border, lineWidth: 1)
            )
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18,
                    style: .continuous
                )
            )
            .shadow(color: KBColor.ink.opacity(0.04), radius: 2, x: 0, y: 1)

            Spacer(minLength: 24)
        }
        .onAppear {
            pulse = true
        }
    }
}
