import StreamAgentsCore
import StreamAgentsUI
import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = SupportViewModel()
    @State private var draft: String = ""

    var body: some View {
        Group {
            if let sessionState = viewModel.sessionState {
                LiveChatScreen(
                    sessionState: sessionState,
                    draft: $draft,
                    onNewChat: {
                        draft = ""
                        viewModel.startNewChat()
                    }
                )
                .id(ObjectIdentifier(sessionState))
            } else {
                BootstrapChatScreen(
                    queuedPrompt: viewModel.queuedPrompt,
                    bootstrapError: viewModel.bootstrapError,
                    draft: $draft,
                    onSend: { text in
                        draft = ""
                        viewModel.enqueuePromptBeforeReady(text)
                    },
                    onRetry: {
                        viewModel.startBootstrap()
                    },
                    onNewChat: {
                        draft = ""
                        viewModel.startNewChat()
                    }
                )
            }
        }
        .preferredColorScheme(.light)
        .onDisappear {
            Task { await viewModel.shutdown() }
        }
    }
}

private struct LiveChatScreen: View {
    @ObservedObject var sessionState: AgentSessionState
    @Binding var draft: String
    let onNewChat: () -> Void

    @State private var lastSentPrompt: String?

    private var visibleMessages: [AIMessage] {
        sessionState.messages.filter { msg in
            if msg.role == .user { return true }
            return !msg.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var isBusy: Bool {
        switch sessionState.status {
        case .thinking, .streaming:
            return true
        case .idle, .error:
            return false
        }
    }

    private var showThinking: Bool {
        switch sessionState.status {
        case .thinking:
            return true
        case .streaming:
            if let last = visibleMessages.last, last.role == .assistant,
               !last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return false
            }
            return true
        case .idle, .error:
            return false
        }
    }

    private var errorInfo: (message: String, canRetry: Bool)? {
        if case .failed(let message, _, _) = sessionState.connection {
            return (message.isEmpty ? "Could not connect to Kitebase Support." : message, true)
        }
        if case .error(let message, _, let canRetry) = sessionState.status {
            return (message.isEmpty ? "Something went wrong. Please try again." : message, canRetry)
        }
        return nil
    }

    private var hasThread: Bool {
        !visibleMessages.isEmpty || showThinking || errorInfo != nil
    }

    var body: some View {
        ChatLayoutShell(
            hasThread: hasThread,
            isBusy: isBusy,
            draft: $draft,
            onNewChat: onNewChat,
            onSend: { text in sendPrompt(text) }
        ) {
            if !hasThread {
                EmptyStateView(onSelectStarter: { prompt in sendPrompt(prompt) })
            } else {
                ConversationThreadView(
                    messages: visibleMessages,
                    showThinking: showThinking,
                    errorMessage: errorInfo?.message,
                    onRetry: errorInfo != nil ? { retryAction() } : nil
                )
            }
        }
    }

    private func sendPrompt(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBusy else { return }
        lastSentPrompt = trimmed
        draft = ""
        sessionState.createResponse(trimmed)
    }

    private func retryAction() {
        if case .failed = sessionState.connection {
            sessionState.retry()
        } else if case .error(_, _, let canRetry) = sessionState.status {
            if canRetry {
                sessionState.retry()
            } else if let prompt = lastSentPrompt {
                sessionState.clearError()
                sessionState.createResponse(prompt)
            } else {
                sessionState.clearError()
            }
        }
    }
}

private struct BootstrapChatScreen: View {
    let queuedPrompt: String?
    let bootstrapError: String?
    @Binding var draft: String
    let onSend: (String) -> Void
    let onRetry: () -> Void
    let onNewChat: () -> Void

    private var hasThread: Bool {
        queuedPrompt != nil || bootstrapError != nil
    }

    var body: some View {
        ChatLayoutShell(
            hasThread: hasThread,
            isBusy: queuedPrompt != nil && bootstrapError == nil,
            draft: $draft,
            onNewChat: onNewChat,
            onSend: onSend
        ) {
            if !hasThread {
                EmptyStateView(onSelectStarter: onSend)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let queuedPrompt {
                            UserBubbleRow(text: queuedPrompt)
                        }
                        if queuedPrompt != nil && bootstrapError == nil {
                            ThinkingIndicatorRow()
                        }
                        if let bootstrapError {
                            ErrorCardRow(message: bootstrapError, onRetry: onRetry)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 16)
                }
                .background(KBColor.canvas)
            }
        }
    }
}

private struct ChatLayoutShell<Content: View>: View {
    let hasThread: Bool
    let isBusy: Bool
    @Binding var draft: String
    let onNewChat: () -> Void
    let onSend: (String) -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HeaderBarView(canStartNewChat: hasThread, onNewChat: onNewChat)
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(KBColor.canvas)
            ComposerDockView(
                draft: $draft,
                isBusy: isBusy,
                onSend: { onSend(draft) }
            )
        }
        .background(KBColor.canvas)
    }
}

private struct HeaderBarView: View {
    let canStartNewChat: Bool
    let onNewChat: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                BrandBadgeView(boxSize: 32, cornerRadius: 9, iconSize: 18)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(KBColor.ink)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(KBColor.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(KBColor.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button(action: onNewChat) {
                    Text("New chat")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(KBColor.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KBColor.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(KBColor.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canStartNewChat)
                .opacity(canStartNewChat ? 1.0 : 0.45)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)

            Rectangle()
                .fill(KBColor.border)
                .frame(height: 1)
        }
        .background(KBColor.surface.ignoresSafeArea(edges: .top))
    }
}

private struct EmptyStateView: View {
    let onSelectStarter: (String) -> Void

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    BrandBadgeView(
                        boxSize: 48,
                        cornerRadius: 14,
                        iconSize: 26,
                        elevated: true
                    )
                    .padding(.bottom, 16)

                    Text("How can we help?")
                        .font(.system(size: 22.5, weight: .semibold))
                        .tracking(-0.4)
                        .foregroundStyle(KBColor.ink)
                        .padding(.bottom, 8)

                    Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                        .font(.system(size: 14, weight: .regular))
                        .lineSpacing(3)
                        .foregroundStyle(KBColor.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)

                    VStack(spacing: 10) {
                        ForEach(StarterPrompt.defaults) { item in
                            Button {
                                onSelectStarter(item.prompt)
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.eyebrow)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .tracking(0.5)
                                            .foregroundStyle(KBColor.accent)
                                        Text(item.prompt)
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(KBColor.ink)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 8)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(KBColor.inkMuted)
                                }
                                .padding(.horizontal, 14.5)
                                .padding(.vertical, 12.5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                                        .fill(KBColor.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                                        .strokeBorder(KBColor.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: 440)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
        }
    }
}

private struct ConversationThreadView: View {
    let messages: [AIMessage]
    let showThinking: Bool
    let errorMessage: String?
    let onRetry: (() -> Void)?

    private let bottomAnchorID = "conversation-bottom-anchor"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Keep all replies in a regular VStack inside ScrollView so scrolled replies
                // remain accessible in the accessibility tree during multi-turn conversations.
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(messages) { message in
                        if message.role == .user {
                            UserBubbleRow(text: message.text)
                        } else {
                            AssistantBubbleRow(message: message)
                        }
                    }

                    if showThinking {
                        ThinkingIndicatorRow()
                    }

                    if let errorMessage {
                        ErrorCardRow(message: errorMessage, onRetry: onRetry)
                    }

                    Color.clear
                        .frame(height: 1)
                        .id(bottomAnchorID)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }
            .onChange(of: messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(bottomAnchorID, anchor: .bottom)
                }
            }
            .onChange(of: messages.last?.text) { _, _ in
                proxy.scrollTo(bottomAnchorID, anchor: .bottom)
            }
            .onChange(of: showThinking) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo(bottomAnchorID, anchor: .bottom)
                }
            }
        }
    }
}

private struct UserBubbleRow: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            Text(text)
                .font(.system(size: 14, weight: .regular))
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
                    .fill(KBColor.accent)
                )
        }
    }
}

private struct AssistantBubbleRow: View {
    let message: AIMessage

    private var isComplete: Bool {
        !message.isGenerating && !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatarView()
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(KBColor.inkSecondary)
                    .padding(.leading, 2)

                let bubbleShape = UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18,
                    style: .continuous
                )

                Text(KBMarkdownRenderer.render(message.text))
                    .lineSpacing(3.5)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier(isComplete ? "assistantMessage" : "assistantMessageStreaming")
                    .padding(.horizontal, 14.5)
                    .padding(.vertical, 12)
                    .background(
                        bubbleShape
                            .fill(KBColor.surface)
                            .shadow(color: KBColor.ink.opacity(0.04), radius: 2, x: 0, y: 1)
                    )
                    .overlay(
                        bubbleShape
                            .strokeBorder(KBColor.border, lineWidth: 1)
                    )
            }

            Spacer(minLength: 20)
        }
    }
}

private struct ThinkingIndicatorRow: View {
    @State private var activeDot = 0

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            AssistantAvatarView()

            let pillShape = UnevenRoundedRectangle(
                topLeadingRadius: 18,
                bottomLeadingRadius: 4,
                bottomTrailingRadius: 18,
                topTrailingRadius: 18,
                style: .continuous
            )

            HStack(spacing: 8) {
                HStack(spacing: 3.5) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(KBColor.inkSecondary)
                            .frame(width: 5, height: 5)
                            .opacity(activeDot == index ? 0.95 : 0.3)
                            .scaleEffect(activeDot == index ? 1.08 : 0.92)
                    }
                }
                Text("Thinking…")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(KBColor.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                pillShape
                    .fill(KBColor.surface)
                    .shadow(color: KBColor.ink.opacity(0.04), radius: 2, x: 0, y: 1)
            )
            .overlay(
                pillShape
                    .strokeBorder(KBColor.border, lineWidth: 1)
            )

            Spacer(minLength: 20)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(360))
                withAnimation(.easeInOut(duration: 0.25)) {
                    activeDot = (activeDot + 1) % 3
                }
            }
        }
    }
}

private struct ErrorCardRow: View {
    let message: String
    let onRetry: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatarView()
                .padding(.top, 2)

            HStack(spacing: 12) {
                Text(message)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(KBColor.errorText)
                    .multilineTextAlignment(.leading)

                if let onRetry {
                    Button(action: onRetry) {
                        Text("Retry")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(KBColor.errorText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(KBColor.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(KBColor.errorBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KBColor.errorBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(KBColor.errorBorder, lineWidth: 1)
            )

            Spacer(minLength: 20)
        }
    }
}

private struct ComposerDockView: View {
    @Binding var draft: String
    let isBusy: Bool
    let onSend: () -> Void

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isBusy
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KBColor.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $draft,
                    prompt: Text("Ask about plans, billing, or your order…")
                        .foregroundStyle(KBColor.inkMuted)
                )
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(KBColor.ink)
                .submitLabel(.send)
                .onSubmit {
                    if canSend { onSend() }
                }
                .accessibilityIdentifier("chatInput")

                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(canSend ? KBColor.accent : KBColor.disabled)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityIdentifier("sendButton")
                .accessibilityLabel("Send message")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KBColor.canvas)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(KBColor.border, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(KBColor.surface.ignoresSafeArea(edges: .bottom))
    }
}
