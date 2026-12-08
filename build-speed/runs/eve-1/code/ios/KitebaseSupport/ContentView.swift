import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ZStack {
                Theme.canvas.ignoresSafeArea()

                if viewModel.isEmpty {
                    emptyStateView
                } else {
                    conversationThreadView
                }
            }

            composerDock
        }
        .background(Theme.canvas)
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Theme.accent)
                    KiteMarkView(inverted: false, size: 19)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(Theme.ink)

                    HStack(spacing: 5.5) {
                        Circle()
                            .fill(Theme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(Theme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button(action: viewModel.newChat) {
                    Text("New chat")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Theme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Theme.border, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isEmpty)
                .opacity(viewModel.isEmpty ? 0.45 : 1.0)
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(Theme.surface)

            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
        .background(Theme.surface.ignoresSafeArea(edges: .top))
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 44)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.accent)
                        .shadow(color: Theme.accent.opacity(0.18), radius: 12, x: 0, y: 6)
                    KiteMarkView(inverted: false, size: 27)
                }
                .frame(width: 48, height: 48)

                Text("How can we help?")
                    .font(.system(size: 22.5, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(Theme.ink)
                    .padding(.top, 18)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .lineSpacing(4)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.top, 8)
                    .padding(.horizontal, 28)

                VStack(spacing: 10) {
                    ForEach(ChatViewModel.starters) { starter in
                        Button {
                            isInputFocused = false
                            viewModel.sendStarter(starter.prompt)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(starter.eyebrow)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundStyle(Theme.accent)
                                    Text(starter.prompt)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(Theme.ink)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.inkMuted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Theme.border, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 26)
                .padding(.horizontal, 16)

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
                // Use a regular VStack (not LazyVStack) so all replies remain in the accessibility tree
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(viewModel.messages) { message in
                        if message.role == .user {
                            userMessageRow(message)
                        } else {
                            assistantMessageRow(message)
                        }
                    }

                    if viewModel.isThinking {
                        thinkingRow
                            .id("thinking-indicator")
                    }

                    if let err = viewModel.errorState {
                        errorRow(err)
                            .id("error-card")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("thread-bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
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
        }
    }

    private func userMessageRow(_ message: ChatMessage) -> some View {
        HStack {
            Spacer(minLength: 48)
            Text(message.text)
                .font(.system(size: 14.5, weight: .regular))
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

    private func assistantMessageRow(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 8) {
            AssistantAvatarView()
                .padding(.top, 18)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)

                let bubbleShape = UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18,
                    style: .continuous
                )

                Text(MarkdownRenderer.render(message.text))
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("assistantMessage")
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(
                        bubbleShape
                            .fill(Theme.surface)
                            .shadow(color: Theme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
                    )
                    .overlay(
                        bubbleShape
                            .strokeBorder(Theme.border, lineWidth: 1)
                    )
            }

            Spacer(minLength: 18)
        }
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 8) {
            AssistantAvatarView()

            let pillShape = UnevenRoundedRectangle(
                topLeadingRadius: 18,
                bottomLeadingRadius: 4,
                bottomTrailingRadius: 18,
                topTrailingRadius: 18,
                style: .continuous
            )

            HStack(spacing: 8) {
                PulsingDotsView()
                Text("Thinking…")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(Theme.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                pillShape
                    .fill(Theme.surface)
                    .shadow(color: Theme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
            )
            .overlay(
                pillShape
                    .strokeBorder(Theme.border, lineWidth: 1)
            )

            Spacer(minLength: 18)
        }
    }

    private func errorRow(_ err: ChatErrorState) -> some View {
        HStack(alignment: .top, spacing: 8) {
            AssistantAvatarView()

            HStack(spacing: 10) {
                Text(err.message)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(Theme.errorText)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                Button("Retry") {
                    viewModel.retryLast()
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.errorText)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Theme.errorBorder, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Theme.errorBg)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.errorBorder, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Spacer(minLength: 18)
        }
    }

    // MARK: - Bottom Composer Dock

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
                        .foregroundStyle(Theme.inkMuted)
                )
                .font(.system(size: 14.5, weight: .regular))
                .foregroundStyle(Theme.ink)
                .focused($isInputFocused)
                .submitLabel(.send)
                .onSubmit {
                    viewModel.sendDraft()
                }
                .accessibilityIdentifier("chatInput")

                Button {
                    isInputFocused = false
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
                .buttonStyle(.plain)
                .disabled(!viewModel.canSend)
                .accessibilityIdentifier("sendButton")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(Theme.canvas)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isInputFocused ? Theme.accent : Theme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.surface)
        }
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
    }
}

struct PulsingDotsView: View {
    @State private var animating = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { idx in
                Circle()
                    .fill(Theme.inkSecondary)
                    .frame(width: 6, height: 6)
                    .opacity(animating ? 0.9 : 0.25)
                    .animation(
                        .easeInOut(duration: 0.55)
                            .repeatForever(autoreverses: true)
                            .delay(Double(idx) * 0.16),
                        value: animating
                    )
            }
        }
        .onAppear {
            animating = true
        }
    }
}
