import SwiftUI

struct ContentView: View {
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

    // MARK: - 1. Header bar

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Theme.accent)
                        KiteMarkView(size: 19, inverted: false)
                    }
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kitebase Support")
                            .font(.system(size: 15.5, weight: .semibold))
                            .tracking(-0.23)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)

                        HStack(spacing: 5) {
                            Circle()
                                .fill(Theme.online)
                                .frame(width: 7, height: 7)
                            Text("Online · Docs & Scribe help")
                                .font(.system(size: 12, weight: .regular))
                                .foregroundStyle(Theme.inkSecondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 8)

                Button {
                    isInputFocused = false
                    viewModel.startNewChat()
                } label: {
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
                .disabled(!viewModel.hasConversation)
                .opacity(viewModel.hasConversation ? 1.0 : 0.45)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)

            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
        .background(Theme.surface.ignoresSafeArea(edges: .top))
    }

    // MARK: - 2 & 3. Middle canvas (Empty state or Conversation thread)

    private var canvasArea: some View {
        Group {
            if !viewModel.hasConversation {
                emptyStateView
            } else {
                conversationThreadView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.canvas)
    }

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 40)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.accent)
                        .shadow(color: Theme.accent.opacity(0.18), radius: 10, x: 0, y: 8)
                    KiteMarkView(size: 26, inverted: false)
                }
                .frame(width: 48, height: 48)
                .padding(.bottom, 16)
                .accessibilityHidden(true)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.55)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .lineSpacing(4)
                    .foregroundStyle(Theme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 310)
                    .padding(.top, 8)

                VStack(spacing: 10) {
                    ForEach(viewModel.starterPrompts) { item in
                        Button {
                            isInputFocused = false
                            viewModel.sendStarter(item.prompt)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.category)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.55)
                                        .foregroundStyle(Theme.accent)
                                    Text(item.prompt)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(Theme.ink)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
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
                        .disabled(viewModel.isLoading)
                    }
                }
                .padding(.top, 26)
                .frame(maxWidth: 440)

                Spacer(minLength: 40)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 560)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var conversationThreadView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) per DESIGN.md so scrolled replies
                // stay present in the accessibility tree during multi-turn conversations.
                VStack(alignment: .leading, spacing: 15) {
                    ForEach(viewModel.messages) { msg in
                        if msg.role == .user {
                            userBubbleRow(msg.content)
                                .id(msg.id)
                        } else {
                            assistantBubbleRow(msg.content)
                                .id(msg.id)
                        }
                    }

                    if viewModel.isLoading {
                        thinkingIndicatorRow
                            .id("thinking-indicator")
                    }

                    if let err = viewModel.errorState, !viewModel.isLoading {
                        errorRow(err)
                            .id("error-card")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("bottom-anchor")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.isLoading) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
            }
        }
    }

    private func userBubbleRow(_ text: String) -> some View {
        HStack {
            Spacer(minLength: 56)
            Text(text)
                .font(.system(size: 14.5, weight: .regular))
                .lineSpacing(3.5)
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    BubbleCornerShape(
                        topLeading: 18,
                        topTrailing: 18,
                        bottomTrailing: 4,
                        bottomLeading: 18
                    )
                    .fill(Theme.accent)
                )
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func assistantBubbleRow(_ markdown: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Keep sender label OUTSIDE the assistantMessage element per DESIGN.md.
            Text("Kitebase Support")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
                .padding(.leading, 35)

            HStack(alignment: .top, spacing: 9) {
                AssistantAvatarView()

                MarkdownMessageView(markdown: markdown)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .background(
                        BubbleCornerShape(
                            topLeading: 18,
                            topTrailing: 18,
                            bottomTrailing: 18,
                            bottomLeading: 4
                        )
                        .fill(Theme.surface)
                        .shadow(color: Theme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
                    )
                    .overlay(
                        BubbleCornerShape(
                            topLeading: 18,
                            topTrailing: 18,
                            bottomTrailing: 18,
                            bottomLeading: 4
                        )
                        .stroke(Theme.border, lineWidth: 1)
                    )
                    .accessibilityIdentifier("assistantMessage")

                Spacer(minLength: 24)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var thinkingIndicatorRow: some View {
        HStack(alignment: .center, spacing: 9) {
            AssistantAvatarView()

            ThinkingPillView()

            Spacer(minLength: 24)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func errorRow(_ err: ChatErrorState) -> some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatarView()

            HStack(spacing: 10) {
                Text(err.message)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(Theme.errorText)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                Button {
                    viewModel.retryLast()
                } label: {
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
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.errorBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.errorBorder, lineWidth: 1)
            )

            Spacer(minLength: 24)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 4. Bottom composer dock

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField("Ask about plans, billing, or your order…", text: $viewModel.draft)
                    .font(.system(size: 14.5))
                    .foregroundStyle(Theme.ink)
                    .focused($isInputFocused)
                    .submitLabel(.send)
                    .onSubmit {
                        viewModel.sendDraft()
                    }
                    .padding(.vertical, 6)
                    .accessibilityIdentifier("chatInput")

                Button {
                    viewModel.sendDraft()
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(viewModel.canSend ? Theme.accent : Theme.disabled)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.white)
                    }
                    .frame(width: 36, height: 36)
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
        }
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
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
                        .fill(Theme.inkSecondary)
                        .frame(width: 5, height: 5)
                        .opacity(phase == index ? 1.0 : 0.28)
                }
            }
            Text("Thinking…")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(Theme.inkSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            BubbleCornerShape(
                topLeading: 18,
                topTrailing: 18,
                bottomTrailing: 18,
                bottomLeading: 4
            )
            .fill(Theme.surface)
            .shadow(color: Theme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
        )
        .overlay(
            BubbleCornerShape(
                topLeading: 18,
                topTrailing: 18,
                bottomTrailing: 18,
                bottomLeading: 4
            )
            .stroke(Theme.border, lineWidth: 1)
        )
        .onReceive(timer) { _ in
            withAnimation(.easeInOut(duration: 0.25)) {
                phase = (phase + 1) % 3
            }
        }
    }
}
