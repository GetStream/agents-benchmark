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
        .background(Theme.canvas.ignoresSafeArea())
    }

    // MARK: - Header bar

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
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
                        .foregroundStyle(Theme.ink)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(Theme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(Theme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button(action: { viewModel.startNewChat() }) {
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
                .buttonStyle(.plain)
                .disabled(viewModel.isEmpty)
                .opacity(viewModel.isEmpty ? 0.45 : 1.0)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 16)
            .frame(height: 56)

            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
        .background(Theme.surface.ignoresSafeArea(edges: .top))
    }

    // MARK: - Middle canvas

    private var middleCanvas: some View {
        Group {
            if viewModel.isEmpty {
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
                Spacer(minLength: 56)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.accent)
                        .frame(width: 48, height: 48)
                        .shadow(color: Theme.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                    KiteMarkView(inverted: false, size: 25)
                }

                Text("How can we help?")
                    .font(.system(size: 22.5, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundStyle(Theme.ink)
                    .padding(.top, 18)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundStyle(Theme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 310)
                    .padding(.top, 8)

                VStack(spacing: 10) {
                    ForEach(ChatViewModel.starterPrompts) { item in
                        Button(action: { viewModel.sendStarter(item.prompt) }) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.category)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundStyle(Theme.accent)
                                    Text(item.prompt)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(Theme.ink)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 8)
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
                    }
                }
                .padding(.top, 26)
                .padding(.horizontal, 16)

                Spacer(minLength: 40)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var conversationThreadView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) so all replies remain in the accessibility tree
                VStack(alignment: .leading, spacing: 15) {
                    ForEach(viewModel.messages) { message in
                        if message.role == .user {
                            userMessageRow(message)
                                .id(message.id)
                        } else {
                            assistantMessageRow(message)
                                .id(message.id)
                        }
                    }

                    if viewModel.isThinking {
                        thinkingRow
                            .id("thinking-indicator")
                    }

                    if let error = viewModel.errorState {
                        errorRow(error)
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
            .onChange(of: viewModel.errorState) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
            }
        }
    }

    private func userMessageRow(_ message: ChatMessage) -> some View {
        HStack {
            Spacer(minLength: 56)
            Text(message.text)
                .font(.system(size: 14.5, weight: .regular))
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

    private func assistantMessageRow(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 9) {
            assistantAvatar
                .padding(.top, 20)

            VStack(alignment: .leading, spacing: 5) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.leading, 2)

                Text(MarkdownFormatter.render(message.text))
                    .lineSpacing(3.5)
                    .multilineTextAlignment(.leading)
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
            KiteMarkView(inverted: true, size: 13)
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

            Spacer()
        }
    }

    private func errorRow(_ error: ChatErrorState) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text("Could not get a reply: \(error.message)")
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.errorText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            Button(action: { viewModel.retryLastError() }) {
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
        .padding(.leading, 35)
    }

    // MARK: - Bottom composer dock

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
                .font(.system(size: 14.5))
                .foregroundStyle(Theme.ink)
                .focused($isInputFocused)
                .submitLabel(.send)
                .onSubmit {
                    viewModel.sendCurrentDraft()
                }
                .accessibilityIdentifier("chatInput")

                Button(action: { viewModel.sendCurrentDraft() }) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .bold))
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

private struct ThinkingDotsView: View {
    @State private var phase = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { idx in
                Circle()
                    .fill(Theme.inkSecondary)
                    .frame(width: 5, height: 5)
                    .opacity(phase ? 1.0 : 0.3)
                    .animation(
                        .easeInOut(duration: 0.6)
                            .repeatForever(autoreverses: true)
                            .delay(Double(idx) * 0.2),
                        value: phase
                    )
            }
        }
        .onAppear {
            phase = true
        }
    }
}
