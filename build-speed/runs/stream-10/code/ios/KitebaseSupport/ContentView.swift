import StreamAgentsCore
import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = SupportViewModel()
    @State private var draft = ""
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ZStack {
                KitebaseTheme.canvas
                    .ignoresSafeArea(.container, edges: [])

                if !viewModel.hasConversation {
                    emptyStateView
                } else {
                    conversationThread
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            composerDock
        }
        .background(KitebaseTheme.surface.ignoresSafeArea())
        .onDisappear {
            Task { await viewModel.close() }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(KitebaseTheme.accent)
                    .frame(width: 32, height: 32)
                KiteMarkView(inverted: false, size: 17)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("Kitebase Support")
                    .font(.system(size: 15.5, weight: .semibold))
                    .tracking(-0.2)
                    .foregroundColor(KitebaseTheme.ink)
                HStack(spacing: 5) {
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
                draft = ""
                viewModel.startNewChat()
            }) {
                Text("New chat")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(KitebaseTheme.inkSecondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(KitebaseTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(KitebaseTheme.border, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .disabled(!viewModel.hasConversation)
            .opacity(viewModel.hasConversation ? 1.0 : 0.45)
            .accessibilityIdentifier("newChatButton")
        }
        .padding(.horizontal, 14)
        .frame(height: 56)
        .background(KitebaseTheme.surface)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(KitebaseTheme.border)
                .frame(height: 1)
        }
    }

    // MARK: - Empty state

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 48)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KitebaseTheme.accent)
                        .frame(width: 48, height: 48)
                        .shadow(color: KitebaseTheme.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                    KiteMarkView(inverted: false, size: 25)
                }
                .padding(.bottom, 16)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundColor(KitebaseTheme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(KitebaseTheme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 300)
                    .padding(.bottom, 24)

                VStack(spacing: 10) {
                    ForEach(SupportViewModel.starters) { starter in
                        Button(action: {
                            viewModel.send(starter.prompt)
                        }) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(starter.eyebrow)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundColor(KitebaseTheme.accent)
                                    Text(starter.prompt)
                                        .font(.system(size: 13.75, weight: .medium))
                                        .foregroundColor(KitebaseTheme.ink)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(KitebaseTheme.inkMuted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(KitebaseTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(KitebaseTheme.border, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(viewModel.isBusy)
                    }
                }
                .frame(maxWidth: 440)

                Spacer(minLength: 32)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Conversation thread

    private var conversationThread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) so scrolled replies remain in the accessibility tree.
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(viewModel.messages) { msg in
                        if msg.role == .user {
                            userRow(text: msg.text)
                                .id(msg.id)
                        } else {
                            assistantRow(message: msg)
                                .id(msg.id)
                        }
                    }

                    if viewModel.showQueuedUserBubble, let pending = viewModel.queuedPrompt {
                        userRow(text: pending)
                            .id("queued-user")
                    }

                    if viewModel.showThinking {
                        thinkingRow
                            .id("thinking-row")
                    }

                    if let err = viewModel.errorMessage {
                        errorRow(message: err)
                            .id("error-row")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("thread-bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: viewModel.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.messages.last?.text ?? "") { _, _ in
                proxy.scrollTo("thread-bottom", anchor: .bottom)
            }
            .onChange(of: viewModel.showThinking) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
        }
    }

    private func userRow(text: String) -> some View {
        HStack {
            Spacer(minLength: 48)
            Text(text)
                .font(.system(size: 14, weight: .regular))
                .foregroundColor(.white)
                .lineSpacing(3)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    BubbleShape(topLeft: 18, topRight: 18, bottomRight: 4, bottomLeft: 18)
                        .fill(KitebaseTheme.accent)
                )
        }
    }

    private func assistantRow(message: AIMessage) -> some View {
        let isFinalized =
            !message.isGenerating &&
            !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return HStack(alignment: .top, spacing: 8) {
            assistantAvatar
                .padding(.top, 18)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(KitebaseTheme.inkSecondary)

                MarkdownReplyText(markdown: message.text, isFinalized: isFinalized)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .background(
                        BubbleShape(topLeft: 18, topRight: 18, bottomRight: 18, bottomLeft: 4)
                            .fill(KitebaseTheme.surface)
                            .shadow(color: KitebaseTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
                    )
                    .overlay(
                        BubbleShape(topLeft: 18, topRight: 18, bottomRight: 18, bottomLeft: 4)
                            .stroke(KitebaseTheme.border, lineWidth: 1)
                    )
            }

            Spacer(minLength: 24)
        }
    }

    private var assistantAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(KitebaseTheme.accentSoft)
                .frame(width: 26, height: 26)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(KitebaseTheme.accentBorder, lineWidth: 1)
                )
            KiteMarkView(inverted: true, size: 13)
        }
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 8) {
            assistantAvatar
            HStack(spacing: 8) {
                ThinkingDotsView()
                Text("Thinking…")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(KitebaseTheme.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                BubbleShape(topLeft: 18, topRight: 18, bottomRight: 18, bottomLeft: 4)
                    .fill(KitebaseTheme.surface)
                    .shadow(color: KitebaseTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
            )
            .overlay(
                BubbleShape(topLeft: 18, topRight: 18, bottomRight: 18, bottomLeft: 4)
                    .stroke(KitebaseTheme.border, lineWidth: 1)
            )
            Spacer(minLength: 24)
        }
    }

    private func errorRow(message: String) -> some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundColor(KitebaseTheme.errorText)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 8)

            Button("Retry") {
                viewModel.retry()
            }
            .font(.system(size: 12.5, weight: .medium))
            .foregroundColor(KitebaseTheme.errorText)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(KitebaseTheme.surface)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(KitebaseTheme.errorBorder, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            BubbleShape(topLeft: 14, topRight: 14, bottomRight: 14, bottomLeft: 4)
                .fill(KitebaseTheme.errorBg)
        )
        .overlay(
            BubbleShape(topLeft: 14, topRight: 14, bottomRight: 14, bottomLeft: 4)
                .stroke(KitebaseTheme.errorBorder, lineWidth: 1)
        )
    }

    // MARK: - Composer dock

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !viewModel.isBusy
    }

    private func submitDraft() {
        guard canSend else { return }
        let text = draft
        draft = ""
        viewModel.send(text)
    }

    private var composerDock: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Ask about plans, billing, or your order…", text: $draft)
                    .font(.system(size: 14.5))
                    .foregroundColor(KitebaseTheme.ink)
                    .submitLabel(.send)
                    .focused($isInputFocused)
                    .onSubmit {
                        submitDraft()
                    }
                    .accessibilityIdentifier("chatInput")

                Button(action: submitDraft) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(canSend ? KitebaseTheme.accent : KitebaseTheme.disabled)
                        )
                }
                .disabled(!canSend)
                .accessibilityIdentifier("sendButton")
                .accessibilityLabel("Send")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(KitebaseTheme.canvas)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isInputFocused ? KitebaseTheme.accent : KitebaseTheme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(KitebaseTheme.surface)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(KitebaseTheme.border)
                .frame(height: 1)
        }
    }
}

private struct ThinkingDotsView: View {
    @State private var phase = 0

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(KitebaseTheme.inkSecondary)
                    .frame(width: 5.5, height: 5.5)
                    .opacity(phase == index ? 0.95 : 0.3)
            }
        }
        .onAppear {
            Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { _ in
                withAnimation(.easeInOut(duration: 0.25)) {
                    phase = (phase + 1) % 3
                }
            }
        }
    }
}
