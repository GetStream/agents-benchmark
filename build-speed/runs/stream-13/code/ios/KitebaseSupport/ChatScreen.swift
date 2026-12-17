import StreamAgentsCore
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

struct ChatScreen: View {
    @StateObject private var controller = SupportSessionController()
    @State private var draft = ""

    var body: some View {
        Group {
            if let sessionState = controller.sessionState {
                ActiveChatView(
                    state: sessionState,
                    draft: $draft,
                    bootError: controller.bootError,
                    onNewChat: {
                        draft = ""
                        controller.startNewChat()
                    },
                    onRetryBoot: {
                        controller.retryBootstrap()
                    }
                )
                .id(controller.sessionKey)
            } else {
                BootChatScaffold(
                    draft: $draft,
                    bootError: controller.bootError,
                    onRetryBoot: { controller.retryBootstrap() }
                )
            }
        }
        .preferredColorScheme(.light)
        .onAppear {
            controller.startIfNeeded()
        }
    }
}

private struct BootChatScaffold: View {
    @Binding var draft: String
    let bootError: String?
    let onRetryBoot: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(canStartNewChat: false, onNewChat: {})

            ScrollView {
                if let bootError {
                    VStack(alignment: .leading, spacing: 14) {
                        ErrorRow(message: bootError, canRetry: true, onRetry: onRetryBoot)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    EmptyStateView(disabled: true, onSelect: { _ in })
                }
            }
            .background(KBTheme.canvas)

            ComposerDock(draft: $draft, canSend: false, onSend: {})
        }
        .background(KBTheme.canvas)
    }
}

private struct ActiveChatView: View {
    @ObservedObject var state: AgentSessionState
    @Binding var draft: String
    let bootError: String?
    let onNewChat: () -> Void
    let onRetryBoot: () -> Void

    private var visibleMessages: [AIMessage] {
        state.messages.filter { msg in
            msg.role == .user || !msg.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var isBusy: Bool {
        state.status.isBusy
    }

    private var hasConversation: Bool {
        !state.messages.isEmpty || isBusy
    }

    private var showThinking: Bool {
        switch state.status {
        case .thinking:
            return true
        case .streaming:
            guard let last = visibleMessages.last else { return true }
            return last.role != .assistant || last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default:
            return false
        }
    }

    private var errorInfo: (message: String, canRetry: Bool)? {
        if let bootError {
            return (bootError, true)
        }
        if case .error(let message, _, let canRetry) = state.status {
            return (message, canRetry)
        }
        if case .failed(let message, _, _) = state.connection {
            return (message, true)
        }
        return nil
    }

    private var isConnectionFailed: Bool {
        if case .failed = state.connection { return true }
        return false
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isBusy && !isConnectionFailed
    }

    private func send(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBusy, !isConnectionFailed else { return }
        state.createResponse(trimmed)
        draft = ""
    }

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(canStartNewChat: hasConversation, onNewChat: onNewChat)

            ScrollViewReader { proxy in
                ScrollView {
                    if !hasConversation && errorInfo == nil {
                        EmptyStateView(
                            disabled: isBusy || isConnectionFailed,
                            onSelect: { prompt in send(prompt) }
                        )
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(visibleMessages) { message in
                                if message.role == .user {
                                    UserBubbleRow(text: message.text)
                                        .id(message.id)
                                } else {
                                    let isComplete = !message.isGenerating
                                        && !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    AssistantBubbleRow(text: message.text, isComplete: isComplete)
                                        .id(message.id)
                                }
                            }

                            if showThinking {
                                ThinkingRow()
                                    .id("thinking-row")
                            }

                            if let errorInfo {
                                ErrorRow(
                                    message: errorInfo.message,
                                    canRetry: errorInfo.canRetry,
                                    onRetry: {
                                        if bootError != nil {
                                            onRetryBoot()
                                        } else {
                                            state.retry()
                                        }
                                    }
                                )
                                .id("error-row")
                            }

                            Color.clear
                                .frame(height: 1)
                                .id("bottom-anchor")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .background(KBTheme.canvas)
                .onChange(of: visibleMessages.count) {
                    scrollToBottom(proxy)
                }
                .onChange(of: visibleMessages.last?.text) {
                    scrollToBottom(proxy)
                }
                .onChange(of: showThinking) {
                    scrollToBottom(proxy)
                }
            }

            ComposerDock(
                draft: $draft,
                canSend: canSend,
                onSend: { send(draft) }
            )
        }
        .background(KBTheme.canvas)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo("bottom-anchor", anchor: .bottom)
        }
    }
}

private struct HeaderBar: View {
    let canStartNewChat: Bool
    let onNewChat: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                BrandBadgeView(size: 32, cornerRadius: 9, markSize: 18)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(KBTheme.ink)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(KBTheme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12))
                            .foregroundStyle(KBTheme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button(action: onNewChat) {
                    Text("New chat")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(KBTheme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KBTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KBTheme.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canStartNewChat)
                .opacity(canStartNewChat ? 1.0 : 0.45)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(KBTheme.surface)

            Rectangle()
                .fill(KBTheme.border)
                .frame(height: 1)
        }
        .background(KBTheme.surface.ignoresSafeArea(edges: .top))
    }
}

private struct EmptyStateView: View {
    let disabled: Bool
    let onSelect: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 48)

            BrandBadgeView(size: 48, cornerRadius: 14, markSize: 26, withShadow: true)
                .padding(.bottom, 16)

            Text("How can we help?")
                .font(.system(size: 22.5, weight: .semibold))
                .tracking(-0.5)
                .foregroundStyle(KBTheme.ink)
                .padding(.bottom, 8)

            Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                .font(.system(size: 14.5))
                .foregroundStyle(KBTheme.inkSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .frame(maxWidth: 300)
                .padding(.bottom, 26)

            VStack(spacing: 10) {
                ForEach(starterPrompts) { item in
                    Button(action: { onSelect(item.prompt) }) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.eyebrow)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .tracking(0.5)
                                    .foregroundStyle(KBTheme.accent)

                                Text(item.prompt)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(KBTheme.ink)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(KBTheme.inkMuted)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(KBTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(KBTheme.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(disabled)
                }
            }
            .frame(maxWidth: 440)
            .padding(.horizontal, 16)

            Spacer(minLength: 36)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct UserBubbleRow: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 48)
            Text(text)
                .font(.system(size: 14.5))
                .foregroundStyle(Color.white)
                .lineSpacing(3)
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
                    .fill(KBTheme.accent)
                )
        }
    }
}

private struct AssistantBubbleRow: View {
    let text: String
    let isComplete: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatarView()
                .padding(.top, 19)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(KBTheme.inkSecondary)
                    .padding(.leading, 2)

                bubbleView
            }

            Spacer(minLength: 24)
        }
    }

    @ViewBuilder
    private var bubbleView: some View {
        let base = MarkdownTextView(markdown: text)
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
                .fill(KBTheme.surface)
                .shadow(color: KBTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18,
                    style: .continuous
                )
                .stroke(KBTheme.border, lineWidth: 1)
            )

        if isComplete {
            base
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(MarkdownTextView.plainText(from: text))
                .accessibilityAddTraits(.isStaticText)
                .accessibilityIdentifier("assistantMessage")
        } else {
            base
        }
    }
}

private struct ThinkingRow: View {
    @State private var pulse = false

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            AssistantAvatarView()

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(KBTheme.inkSecondary)
                            .frame(width: 5.5, height: 5.5)
                            .opacity(pulse ? 0.95 : 0.3)
                            .animation(
                                .easeInOut(duration: 0.65)
                                    .repeatForever(autoreverses: true)
                                    .delay(Double(index) * 0.18),
                                value: pulse
                            )
                    }
                }
                Text("Thinking…")
                    .font(.system(size: 13.5))
                    .foregroundStyle(KBTheme.inkSecondary)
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
                .fill(KBTheme.surface)
                .shadow(color: KBTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18,
                    style: .continuous
                )
                .stroke(KBTheme.border, lineWidth: 1)
            )

            Spacer(minLength: 24)
        }
        .onAppear { pulse = true }
    }
}

private struct ErrorRow: View {
    let message: String
    let canRetry: Bool
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatarView()

            HStack(spacing: 10) {
                Text(message.isEmpty ? "Something went wrong. Please try again." : message)
                    .font(.system(size: 13.5))
                    .foregroundStyle(KBTheme.errorText)
                    .fixedSize(horizontal: false, vertical: true)

                if canRetry {
                    Button("Retry", action: onRetry)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(KBTheme.errorText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KBTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KBTheme.errorBorder, lineWidth: 1)
                        )
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KBTheme.errorBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KBTheme.errorBorder, lineWidth: 1)
            )

            Spacer(minLength: 24)
        }
    }
}

private struct ComposerDock: View {
    @Binding var draft: String
    let canSend: Bool
    let onSend: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KBTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $draft,
                    prompt: Text("Ask about plans, billing, or your order…")
                        .foregroundStyle(KBTheme.inkMuted)
                )
                .font(.system(size: 14.5))
                .foregroundStyle(KBTheme.ink)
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
                                .fill(canSend ? KBTheme.accent : KBTheme.disabled)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityIdentifier("sendButton")
                .accessibilityLabel("Send")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KBTheme.canvas)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KBTheme.border, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KBTheme.surface.ignoresSafeArea(edges: .bottom))
        }
    }
}
