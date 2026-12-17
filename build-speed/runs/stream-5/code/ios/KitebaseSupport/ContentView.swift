import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ZStack {
                Theme.canvas.ignoresSafeArea()
                if viewModel.hasConversation {
                    conversationThread
                } else {
                    emptyState
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            composerDock
        }
        .background(Theme.canvas.ignoresSafeArea())
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Theme.accent)
                        .frame(width: 32, height: 32)
                    KiteMark(inverted: false, size: 18)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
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

                Spacer()

                Button {
                    viewModel.newChat()
                } label: {
                    Text("New chat")
                        .font(.system(size: 13, weight: .medium))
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
                .disabled(!viewModel.hasConversation)
                .opacity(viewModel.hasConversation ? 1.0 : 0.45)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .background(Theme.surface)

            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
        .background(Theme.surface.ignoresSafeArea(edges: .top))
    }

    // MARK: - Empty State

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 44)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.accent)
                        .frame(width: 48, height: 48)
                        .shadow(color: Color(hex: 0x1F4E5F, alpha: 0.18), radius: 12, x: 0, y: 6)
                    KiteMark(inverted: false, size: 26)
                }
                .padding(.bottom, 18)

                Text("How can we help?")
                    .font(.system(size: 22.5, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(Theme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundStyle(Theme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .frame(maxWidth: 310)
                    .padding(.bottom, 26)

                VStack(spacing: 10) {
                    ForEach(viewModel.starterPrompts) { item in
                        Button {
                            viewModel.sendStarter(item.prompt)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.eyebrow)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.6)
                                        .foregroundStyle(Theme.accent)
                                    Text(item.prompt)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(Theme.ink)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Theme.inkMuted)
                            }
                            .padding(.horizontal, 15)
                            .padding(.vertical, 13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(Theme.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .stroke(Theme.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: 440)
                .padding(.horizontal, 16)

                Spacer(minLength: 32)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Conversation Thread

    private var conversationThread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) so all replies remain accessible in the accessibility tree
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(viewModel.messages) { message in
                        if message.role == .user {
                            userBubble(message)
                                .id(message.id)
                        } else {
                            assistantBubble(message)
                                .id(message.id)
                        }
                    }

                    if viewModel.isThinking {
                        thinkingRow
                            .id("thinking-indicator")
                    }

                    if let error = viewModel.errorMessage {
                        errorCard(error)
                            .id("error-card")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("bottom-anchor")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }
            .onChange(of: viewModel.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.isThinking) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
            }
        }
    }

    private func userBubble(_ message: ChatMessage) -> some View {
        HStack {
            Spacer(minLength: 56)
            Text(message.content)
                .font(.system(size: 14.25, weight: .regular))
                .lineSpacing(3.5)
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

    private func assistantBubble(_ message: ChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Kitebase Support")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
                .padding(.leading, 35)

            HStack(alignment: .top, spacing: 9) {
                assistantAvatar

                Text(MarkdownFormatter.attributedString(from: message.content))
                    .lineSpacing(4)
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
                        .fill(Theme.surface)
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
                        .stroke(Theme.border, lineWidth: 1)
                    )
                    .accessibilityLabel(message.content)
                    .accessibilityIdentifier("assistantMessage")

                Spacer(minLength: 24)
            }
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
            KiteMark(inverted: true, size: 15)
        }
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
                .stroke(Theme.border, lineWidth: 1)
            )
            Spacer()
        }
    }

    private func errorCard(_ text: String) -> some View {
        HStack(spacing: 12) {
            Text(text)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(Theme.errorText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Retry") {
                viewModel.retryLast()
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(Theme.errorText)
            .padding(.horizontal, 11)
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
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.errorBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.errorBorder, lineWidth: 1)
        )
    }

    // MARK: - Composer Dock

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField("Ask about plans, billing, or your order…", text: $viewModel.draft)
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundStyle(Theme.ink)
                    .submitLabel(.send)
                    .focused($isInputFocused)
                    .disabled(viewModel.isThinking)
                    .onSubmit {
                        viewModel.sendDraft()
                    }
                    .accessibilityIdentifier("chatInput")

                Button {
                    viewModel.sendDraft()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(viewModel.canSend ? Theme.accent : Theme.disabled)
                        )
                }
                .disabled(!viewModel.canSend)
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
            .background(Theme.surface)
        }
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
    }
}

private struct ThinkingDotsView: View {
    @State private var animating = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Theme.inkSecondary)
                    .frame(width: 6, height: 6)
                    .opacity(animating ? 1.0 : 0.3)
                    .animation(
                        .easeInOut(duration: 0.6)
                            .repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.2),
                        value: animating
                    )
            }
        }
        .onAppear {
            animating = true
        }
    }
}
