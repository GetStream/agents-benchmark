import StreamAgentsCore
import StreamAgentsUI
import SwiftUI

struct StarterPrompt: Identifiable {
    let id: String
    let category: String
    let prompt: String
}

private let starterPrompts: [StarterPrompt] = [
    StarterPrompt(
        id: "plans",
        category: "PLANS & BILLING",
        prompt: "Compare Kitebase Free, Team, and Business plans"
    ),
    StarterPrompt(
        id: "scribe",
        category: "KITEBASE SCRIBE",
        prompt: "What comes in the box with the Kitebase Scribe?"
    ),
    StarterPrompt(
        id: "orders",
        category: "ORDER TRACKING",
        prompt: "How do I track my Scribe order?"
    ),
]

struct RootSupportView: View {
    @StateObject private var controller = SupportSessionController()
    @State private var draft = ""

    var body: some View {
        Group {
            if let sessionState = controller.sessionState {
                LiveSupportScreen(
                    state: sessionState,
                    draft: $draft,
                    onNewChat: {
                        draft = ""
                        controller.startNewChat()
                    }
                )
                .id(ObjectIdentifier(sessionState))
            } else {
                BootstrapSupportScreen(
                    draft: $draft,
                    queuedPrompt: controller.queuedPrompt,
                    bootstrapError: controller.bootstrapError,
                    onSend: { text in
                        controller.queueOrSend(text)
                    },
                    onRetry: {
                        Task { await controller.bootstrap() }
                    },
                    onNewChat: {
                        draft = ""
                        controller.startNewChat()
                    }
                )
            }
        }
        .preferredColorScheme(.light)
        .onDisappear {
            controller.closeCurrent()
        }
    }
}

private struct BootstrapSupportScreen: View {
    @Binding var draft: String
    let queuedPrompt: String?
    let bootstrapError: String?
    let onSend: (String) -> Void
    let onRetry: () -> Void
    let onNewChat: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(canReset: queuedPrompt != nil, onNewChat: onNewChat)

            ZStack {
                KiteTheme.canvas.ignoresSafeArea()
                if let queuedPrompt {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            UserBubbleView(text: queuedPrompt)
                            ThinkingRowView()
                            if let bootstrapError {
                                ErrorCardView(message: bootstrapError, onRetry: onRetry)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 16)
                    }
                } else if let bootstrapError {
                    VStack {
                        ErrorCardView(message: bootstrapError, onRetry: onRetry)
                            .padding(.horizontal, 14)
                            .padding(.top, 20)
                        Spacer()
                    }
                } else {
                    EmptyStateView(busy: false, onSelectPrompt: onSend)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ComposerDock(
                draft: $draft,
                busy: queuedPrompt != nil && bootstrapError == nil,
                onSend: {
                    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    draft = ""
                    onSend(text)
                }
            )
        }
        .background(KiteTheme.canvas)
    }
}

private struct LiveSupportScreen: View {
    @ObservedObject var state: AgentSessionState
    @Binding var draft: String
    let onNewChat: () -> Void

    @State private var lastSubmittedPrompt: String?

    private var visibleMessages: [AIMessage] {
        state.messages.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var isBusy: Bool {
        switch state.status {
        case .thinking, .streaming:
            return true
        case .idle, .error:
            return false
        @unknown default:
            return false
        }
    }

    private var showThinkingPill: Bool {
        let last = visibleMessages.last
        let hasStreamingText = (last?.role == .assistant) && (last?.isGenerating == true) && !(last?.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        switch state.status {
        case .thinking:
            return true
        case .streaming:
            return !hasStreamingText
        case .idle, .error:
            return false
        @unknown default:
            return false
        }
    }

    private var errorMessage: String? {
        if case .failed(let message, _, _) = state.connection {
            return message.isEmpty ? "Unable to connect to Kitebase Support." : message
        }
        if case .error(let message, _, _) = state.status {
            return message.isEmpty ? "Something went wrong getting a reply." : message
        }
        return nil
    }

    private var hasConversation: Bool {
        !visibleMessages.isEmpty || showThinkingPill || errorMessage != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(canReset: hasConversation, onNewChat: onNewChat)

            ZStack {
                KiteTheme.canvas
                if !hasConversation {
                    EmptyStateView(busy: isBusy) { prompt in
                        sendText(prompt)
                    }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                ForEach(visibleMessages) { msg in
                                    if msg.role == .user {
                                        UserBubbleView(text: msg.text)
                                    } else {
                                        AssistantMessageRowView(
                                            text: msg.text,
                                            isFinal: !msg.isGenerating
                                        )
                                    }
                                }

                                if showThinkingPill {
                                    ThinkingRowView()
                                }

                                if let errorMessage {
                                    ErrorCardView(message: errorMessage) {
                                        handleRetry()
                                    }
                                }

                                Color.clear
                                    .frame(height: 1)
                                    .id("bottomAnchor")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 16)
                        }
                        .onChange(of: visibleMessages.count) { _, _ in
                            scrollToBottom(proxy)
                        }
                        .onChange(of: visibleMessages.last?.text ?? "") { _, _ in
                            scrollToBottom(proxy)
                        }
                        .onChange(of: showThinkingPill) { _, _ in
                            scrollToBottom(proxy)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ComposerDock(
                draft: $draft,
                busy: isBusy,
                onSend: {
                    let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty, !isBusy else { return }
                    draft = ""
                    sendText(text)
                }
            )
        }
        .background(KiteTheme.canvas)
    }

    private func sendText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBusy else { return }
        lastSubmittedPrompt = trimmed
        state.createResponse(trimmed)
    }

    private func handleRetry() {
        if case .failed = state.connection {
            state.retry()
            return
        }
        if case .error(_, _, let canRetry) = state.status {
            if canRetry {
                state.retry()
            } else if let last = lastSubmittedPrompt {
                state.clearError()
                state.createResponse(last)
            } else {
                state.clearError()
            }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo("bottomAnchor", anchor: .bottom)
            }
        }
    }
}

private struct HeaderBar: View {
    let canReset: Bool
    let onNewChat: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(KiteTheme.accent)
                    .frame(width: 32, height: 32)
                    .overlay(KiteMarkView(inverted: false, size: 18))

                VStack(alignment: .leading, spacing: 2) {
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

                Button(action: onNewChat) {
                    Text("New chat")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(KiteTheme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KiteTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KiteTheme.border, lineWidth: 1)
                        )
                }
                .disabled(!canReset)
                .opacity(canReset ? 1.0 : 0.45)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(KiteTheme.surface.ignoresSafeArea(edges: .top))

            Rectangle()
                .fill(KiteTheme.border)
                .frame(height: 1)
        }
    }
}

private struct EmptyStateView: View {
    let busy: Bool
    let onSelectPrompt: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 48)

                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KiteTheme.accent)
                    .frame(width: 48, height: 48)
                    .overlay(KiteMarkView(inverted: false, size: 26))
                    .shadow(color: KiteTheme.accent.opacity(0.18), radius: 12, x: 0, y: 6)
                    .padding(.bottom, 16)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundColor(KiteTheme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(KiteTheme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 300)
                    .padding(.bottom, 26)

                VStack(spacing: 10) {
                    ForEach(starterPrompts) { item in
                        Button {
                            onSelectPrompt(item.prompt)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.category)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundColor(KiteTheme.accent)

                                    Text(item.prompt)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(KiteTheme.ink)
                                        .multilineTextAlignment(.leading)
                                }

                                Spacer(minLength: 4)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(KiteTheme.inkMuted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(KiteTheme.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(KiteTheme.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(busy)
                    }
                }
                .frame(maxWidth: 440)
                .padding(.horizontal, 16)

                Spacer(minLength: 32)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct UserBubbleView: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            Text(text)
                .font(.system(size: 14, weight: .regular))
                .lineSpacing(3)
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
}

private struct AssistantAvatarView: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(KiteTheme.accentSoft)
            .frame(width: 26, height: 26)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(KiteTheme.accentBorder, lineWidth: 1)
            )
            .overlay(KiteMarkView(inverted: true, size: 14))
            .accessibilityHidden(true)
    }
}

private struct AssistantMessageRowView: View {
    let text: String
    let isFinal: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Kitebase Support")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(KiteTheme.inkSecondary)
                .padding(.leading, 35)

            HStack(alignment: .top, spacing: 9) {
                AssistantAvatarView()

                bubbleView
                    .frame(maxWidth: UIScreen.main.bounds.width * 0.80, alignment: .leading)

                Spacer(minLength: 16)
            }
        }
    }

    @ViewBuilder
    private var bubbleView: some View {
        let baseBubble = MarkdownMessageView(content: text)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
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

        if isFinal {
            baseBubble
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(plainTextFromMarkdown(text))
                .accessibilityIdentifier("assistantMessage")
        } else {
            baseBubble
        }
    }
}

private struct ThinkingRowView: View {
    @State private var phase = 0

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            AssistantAvatarView()

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { idx in
                        Circle()
                            .fill(KiteTheme.inkSecondary)
                            .frame(width: 5, height: 5)
                            .opacity(phase == idx ? 1.0 : 0.3)
                    }
                }
                Text("Thinking…")
                    .font(.system(size: 13.5, weight: .regular))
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
        .onAppear {
            Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { _ in
                withAnimation(.easeInOut(duration: 0.3)) {
                    phase = (phase + 1) % 3
                }
            }
        }
    }
}

private struct ErrorCardView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundColor(KiteTheme.errorText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button(action: onRetry) {
                Text("Retry")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(KiteTheme.errorText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(KiteTheme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(KiteTheme.errorBorder, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(KiteTheme.errorBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KiteTheme.errorBorder, lineWidth: 1)
        )
    }
}

private struct ComposerDock: View {
    @Binding var draft: String
    let busy: Bool
    let onSend: () -> Void

    private var canSend: Bool {
        !busy && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KiteTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField("Ask about plans, billing, or your order…", text: $draft)
                    .font(.system(size: 14.5))
                    .foregroundColor(KiteTheme.ink)
                    .submitLabel(.send)
                    .onSubmit {
                        if canSend { onSend() }
                    }
                    .accessibilityIdentifier("chatInput")

                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(canSend ? KiteTheme.accent : KiteTheme.disabled)
                        )
                }
                .disabled(!canSend)
                .accessibilityIdentifier("sendButton")
                .accessibilityLabel("Send")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KiteTheme.canvas)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KiteTheme.border, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KiteTheme.surface.ignoresSafeArea(edges: .bottom))
        }
    }
}
