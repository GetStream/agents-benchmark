import StreamAgentsCore
import StreamAgentsUI
import SwiftUI

private struct StarterPrompt: Identifiable {
    let id: String
    let eyebrow: String
    let prompt: String
}

private let starterPrompts: [StarterPrompt] = [
    StarterPrompt(
        id: "plans",
        eyebrow: "PLANS & BILLING",
        prompt: "Compare Kitebase Free, Team, and Business plans"
    ),
    StarterPrompt(
        id: "scribe",
        eyebrow: "KITEBASE SCRIBE",
        prompt: "What comes in the box with the Kitebase Scribe?"
    ),
    StarterPrompt(
        id: "tracking",
        eyebrow: "ORDER TRACKING",
        prompt: "How do I track my Scribe order?"
    ),
]

struct SupportRootView: View {
    @StateObject private var controller = SupportSessionController()

    var body: some View {
        ChatScreen(
            state: controller.sessionState,
            onNewChat: { controller.resetConversation() }
        )
        .id(controller.conversationID)
        .preferredColorScheme(.light)
    }
}

private struct ChatScreen: View {
    @ObservedObject var state: AgentSessionState
    let onNewChat: () -> Void

    @State private var draft = ""
    @State private var lastSentPrompt: String?

    private var isBusy: Bool {
        state.status.isBusy
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isBusy
    }

    private var latestAssistantHasText: Bool {
        guard let last = state.messages.last, last.role == .assistant else { return false }
        return !last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var showThinking: Bool {
        switch state.status {
        case .thinking:
            return true
        case .streaming:
            return !latestAssistantHasText
        default:
            return false
        }
    }

    private var errorMessage: String? {
        if case .failed(let message, _, _) = state.connection, !state.messages.isEmpty || lastSentPrompt != nil {
            return message.isEmpty ? "Could not connect to Kitebase Support." : message
        }
        if case .error(let message, _, _) = state.status {
            return message.isEmpty ? "Something went wrong while getting a reply." : message
        }
        return nil
    }

    private var hasConversationContent: Bool {
        !state.messages.isEmpty || errorMessage != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            middleCanvas
            composerDock
        }
        .background(KitebaseColors.canvas.ignoresSafeArea())
        .onDisappear {
            Task { await state.close() }
        }
    }

    // MARK: - Header bar

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(KitebaseColors.accent)
                        .frame(width: 32, height: 32)
                    KiteMarkView()
                        .frame(width: 19, height: 19)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(KitebaseColors.ink)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(KitebaseColors.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(KitebaseColors.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button(action: handleNewChat) {
                    Text("New chat")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(KitebaseColors.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KitebaseColors.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KitebaseColors.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!hasConversationContent)
                .opacity(hasConversationContent ? 1.0 : 0.45)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .background(KitebaseColors.surface)

            Rectangle()
                .fill(KitebaseColors.border)
                .frame(height: 1)
        }
        .background(KitebaseColors.surface.ignoresSafeArea(edges: .top))
    }

    // MARK: - Scrollable middle canvas

    @ViewBuilder
    private var middleCanvas: some View {
        if !hasConversationContent {
            ScrollView {
                emptyState
                    .frame(maxWidth: .infinity)
                    .containerRelativeFrame(.vertical, alignment: .center)
            }
            .background(KitebaseColors.canvas)
            .scrollDismissesKeyboard(.interactively)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        ForEach(state.messages) { message in
                            if message.role == .user {
                                userBubble(text: message.text)
                            } else if !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                assistantRow(message: message)
                            }
                        }

                        if showThinking {
                            thinkingRow
                                .id("thinking-pill")
                        }

                        if let errorMessage, !showThinking {
                            errorCard(message: errorMessage)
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
                .background(KitebaseColors.canvas)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: state.messages.count) { _, _ in
                    scrollToBottom(proxy)
                }
                .onChange(of: state.messages.last?.text ?? "") { _, _ in
                    scrollToBottom(proxy)
                }
                .onChange(of: showThinking) { _, _ in
                    scrollToBottom(proxy)
                }
            }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo("thread-bottom", anchor: .bottom)
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KitebaseColors.accent)
                    .frame(width: 48, height: 48)
                    .shadow(color: KitebaseColors.accent.opacity(0.18), radius: 10, x: 0, y: 8)
                KiteMarkView()
                    .frame(width: 26, height: 26)
            }
            .padding(.bottom, 16)

            Text("How can we help?")
                .font(.system(size: 22.5, weight: .semibold))
                .tracking(-0.5)
                .foregroundStyle(KitebaseColors.ink)
                .padding(.bottom, 8)

            Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                .font(.system(size: 14, weight: .regular))
                .lineSpacing(3)
                .multilineTextAlignment(.center)
                .foregroundStyle(KitebaseColors.inkSecondary)
                .frame(maxWidth: 300)
                .padding(.bottom, 24)

            VStack(spacing: 10) {
                ForEach(starterPrompts) { item in
                    Button {
                        send(item.prompt)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.eyebrow)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .tracking(0.5)
                                    .foregroundStyle(KitebaseColors.accent)

                                Text(item.prompt)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(KitebaseColors.ink)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(KitebaseColors.inkMuted)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(KitebaseColors.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(KitebaseColors.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("starterPrompt")
                }
            }
            .frame(maxWidth: 440)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 24)
    }

    // MARK: - Message rows

    private func userBubble(text: String) -> some View {
        HStack {
            Spacer(minLength: 48)
            Text(text)
                .font(.system(size: 14.5, weight: .regular))
                .lineSpacing(3)
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    AsymmetricBubbleShape(
                        topLeading: 18,
                        topTrailing: 18,
                        bottomTrailing: 4,
                        bottomLeading: 18
                    )
                    .fill(KitebaseColors.accent)
                )
        }
    }

    private func assistantRow(message: AIMessage) -> some View {
        let isComplete = !message.isGenerating

        return VStack(alignment: .leading, spacing: 5) {
            Text("Kitebase Support")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(KitebaseColors.inkSecondary)
                .padding(.leading, 35)

            HStack(alignment: .top, spacing: 9) {
                assistantAvatar

                assistantBubbleContent(message: message, isComplete: isComplete)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .background(
                        AsymmetricBubbleShape(
                            topLeading: 18,
                            topTrailing: 18,
                            bottomTrailing: 18,
                            bottomLeading: 4
                        )
                        .fill(KitebaseColors.surface)
                        .shadow(color: KitebaseColors.ink.opacity(0.04), radius: 2, x: 0, y: 1)
                    )
                    .overlay(
                        AsymmetricBubbleShape(
                            topLeading: 18,
                            topTrailing: 18,
                            bottomTrailing: 18,
                            bottomLeading: 4
                        )
                        .stroke(KitebaseColors.border, lineWidth: 1)
                    )

                Spacer(minLength: 20)
            }
        }
    }

    @ViewBuilder
    private func assistantBubbleContent(message: AIMessage, isComplete: Bool) -> some View {
        if isComplete {
            StreamingMessageView(
                content: message.text,
                isGenerating: false
            )
            .id("\(message.id)-done")
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("assistantMessage")
        } else {
            StreamingMessageView(
                content: message.text,
                isGenerating: true
            )
            .id("\(message.id)-live")
        }
    }

    private var assistantAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(KitebaseColors.accentSoft)
                .frame(width: 26, height: 26)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(KitebaseColors.accentBorder, lineWidth: 1)
                .frame(width: 26, height: 26)
            KiteMarkView(inverted: true)
                .frame(width: 14, height: 14)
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
                    .foregroundStyle(KitebaseColors.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                AsymmetricBubbleShape(
                    topLeading: 18,
                    topTrailing: 18,
                    bottomTrailing: 18,
                    bottomLeading: 4
                )
                .fill(KitebaseColors.surface)
            )
            .overlay(
                AsymmetricBubbleShape(
                    topLeading: 18,
                    topTrailing: 18,
                    bottomTrailing: 18,
                    bottomLeading: 4
                )
                .stroke(KitebaseColors.border, lineWidth: 1)
            )

            Spacer(minLength: 20)
        }
    }

    private func errorCard(message: String) -> some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(KitebaseColors.errorText)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 8)

            Button("Retry", action: handleRetry)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(KitebaseColors.errorText)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(KitebaseColors.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(KitebaseColors.errorBorder, lineWidth: 1)
                )
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(KitebaseColors.errorBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KitebaseColors.errorBorder, lineWidth: 1)
        )
    }

    // MARK: - Bottom composer dock

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KitebaseColors.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $draft,
                    prompt: Text("Ask about plans, billing, or your order…")
                        .foregroundColor(KitebaseColors.inkMuted)
                )
                .font(.system(size: 14.5, weight: .regular))
                .foregroundStyle(KitebaseColors.ink)
                .submitLabel(.send)
                .onSubmit {
                    send(draft)
                }
                .accessibilityIdentifier("chatInput")

                Button {
                    send(draft)
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(canSend ? KitebaseColors.accent : KitebaseColors.disabled)
                            .frame(width: 36, height: 36)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.white)
                    }
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityIdentifier("sendButton")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KitebaseColors.canvas)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KitebaseColors.border, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KitebaseColors.surface)
        }
        .background(KitebaseColors.surface.ignoresSafeArea(edges: .bottom))
    }

    // MARK: - Actions

    private func send(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBusy else { return }
        draft = ""
        lastSentPrompt = trimmed
        state.createResponse(trimmed)
    }

    private func handleNewChat() {
        draft = ""
        lastSentPrompt = nil
        onNewChat()
    }

    private func handleRetry() {
        if case .failed = state.connection {
            state.retry()
            return
        }
        if case .error(_, _, let canRetry) = state.status, canRetry {
            state.retry()
            return
        }
        state.clearError()
        if let lastSentPrompt {
            state.createResponse(lastSentPrompt)
        }
    }
}

private struct ThinkingDotsView: View {
    @State private var phase = 0

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(KitebaseColors.inkSecondary)
                    .frame(width: 5, height: 5)
                    .opacity(phase == index ? 1.0 : 0.3)
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(.easeInOut(duration: 0.25)) {
                    phase = (phase + 1) % 3
                }
            }
        }
    }
}
