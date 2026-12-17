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

struct SupportChatView: View {
    @StateObject private var controller = SupportSessionController()
    @State private var draft = ""

    var body: some View {
        Group {
            if let sessionState = controller.sessionState {
                ActiveSessionChatView(
                    state: sessionState,
                    draft: $draft,
                    onNewChat: {
                        draft = ""
                        controller.newChat()
                    }
                )
            } else {
                BootingChatView(
                    draft: $draft,
                    queuedPrompt: controller.queuedPrompt,
                    bootError: controller.bootError,
                    onSend: { text in
                        draft = ""
                        controller.send(text)
                    },
                    onRetry: { controller.start() }
                )
            }
        }
        .preferredColorScheme(.light)
        .onAppear {
            if controller.sessionState == nil {
                controller.start()
            }
        }
        .onDisappear {
            controller.close()
        }
    }
}

private struct ActiveSessionChatView: View {
    @ObservedObject var state: AgentSessionState
    @Binding var draft: String
    let onNewChat: () -> Void

    private var anyGenerating: Bool {
        state.messages.contains { $0.role == .assistant && $0.isGenerating }
    }

    private var isBusy: Bool {
        state.status.isBusy || anyGenerating
    }

    private var hasVisibleAssistantStreaming: Bool {
        guard let last = state.messages.last else { return false }
        return last.role == .assistant && !last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var showThinking: Bool {
        switch state.status {
        case .thinking:
            return true
        case .streaming:
            return !hasVisibleAssistantStreaming
        default:
            return false
        }
    }

    private var errorMessage: String? {
        if case .failed(let message, _, _) = state.connection {
            return message.isEmpty ? "Could not connect to Kitebase Support." : message
        }
        if case .error(let message, _, _) = state.status {
            return message.isEmpty ? "Something went wrong while getting a reply." : message
        }
        return nil
    }

    private var hasConversation: Bool {
        !state.messages.isEmpty || showThinking
    }

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBusy else { return }
        draft = ""
        state.createResponse(trimmed)
    }

    var body: some View {
        VStack(spacing: 0) {
            HeaderBarView(canStartNewChat: hasConversation, onNewChat: onNewChat)

            ZStack {
                KiteTheme.canvas.ignoresSafeArea(.container, edges: [])

                if !hasConversation && errorMessage == nil {
                    EmptyStateView(disabled: isBusy, onSelectPrompt: { send($0) })
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                ForEach(state.messages) { message in
                                    if message.role == .user {
                                        UserBubbleRow(text: message.text)
                                    } else if !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        AssistantBubbleRow(
                                            text: message.text,
                                            isComplete: !message.isGenerating
                                        )
                                    }
                                }

                                if showThinking {
                                    ThinkingRowView()
                                }

                                if let err = errorMessage {
                                    ErrorCardRowView(message: err, onRetry: { state.retry() })
                                }

                                Color.clear
                                    .frame(height: 1)
                                    .id("bottom-anchor")
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 16)
                        }
                        .onChange(of: state.messages.count) { _ in
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo("bottom-anchor", anchor: .bottom)
                            }
                        }
                        .onChange(of: state.messages.last?.text ?? "") { _ in
                            proxy.scrollTo("bottom-anchor", anchor: .bottom)
                        }
                        .onChange(of: showThinking) { _ in
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo("bottom-anchor", anchor: .bottom)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ComposerDockView(
                draft: $draft,
                disabled: isBusy,
                onSend: { send(draft) }
            )
        }
        .background(KiteTheme.surface.ignoresSafeArea())
    }
}

private struct BootingChatView: View {
    @Binding var draft: String
    let queuedPrompt: String?
    let bootError: String?
    let onSend: (String) -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HeaderBarView(canStartNewChat: false, onNewChat: {})

            ZStack {
                KiteTheme.canvas

                if let queuedPrompt {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            UserBubbleRow(text: queuedPrompt)
                            ThinkingRowView()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 16)
                    }
                } else if let bootError {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            ErrorCardRowView(message: bootError, onRetry: onRetry)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 16)
                    }
                } else {
                    EmptyStateView(disabled: false, onSelectPrompt: onSend)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ComposerDockView(
                draft: $draft,
                disabled: queuedPrompt != nil,
                onSend: { onSend(draft) }
            )
        }
        .background(KiteTheme.surface.ignoresSafeArea())
    }
}

private struct HeaderBarView: View {
    let canStartNewChat: Bool
    let onNewChat: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(KiteTheme.accent)
                    KiteMarkView(inverted: false, size: 18)
                }
                .frame(width: 32, height: 32)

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
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(KiteTheme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(KiteTheme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KiteTheme.border, lineWidth: 1)
                        )
                        .cornerRadius(8)
                }
                .disabled(!canStartNewChat)
                .opacity(canStartNewChat ? 1.0 : 0.45)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(KiteTheme.surface)

            Rectangle()
                .fill(KiteTheme.border)
                .frame(height: 1)
        }
    }
}

private struct EmptyStateView: View {
    let disabled: Bool
    let onSelectPrompt: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 44)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KiteTheme.accent)
                        .shadow(color: KiteTheme.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                    KiteMarkView(inverted: false, size: 25)
                }
                .frame(width: 48, height: 48)
                .padding(.bottom, 16)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundColor(KiteTheme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .lineSpacing(4)
                    .foregroundColor(KiteTheme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 310)
                    .padding(.bottom, 24)

                VStack(spacing: 10) {
                    ForEach(starterPrompts) { item in
                        Button(action: { onSelectPrompt(item.prompt) }) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.eyebrow)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundColor(KiteTheme.accent)
                                    Text(item.prompt)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(KiteTheme.ink)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(KiteTheme.inkMuted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(KiteTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(KiteTheme.border, lineWidth: 1)
                            )
                            .cornerRadius(12)
                        }
                        .buttonStyle(.plain)
                        .disabled(disabled)
                    }
                }
                .frame(maxWidth: 440)

                Spacer(minLength: 32)
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct AssistantAvatarView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(KiteTheme.accentSoft)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(KiteTheme.accentBorder, lineWidth: 1)
            KiteMarkView(inverted: true, size: 14)
        }
        .frame(width: 26, height: 26)
    }
}

private struct UserBubbleRow: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            Text(text)
                .font(.system(size: 14, weight: .regular))
                .lineSpacing(3.5)
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    BubbleCornersShape(topLeft: 18, topRight: 18, bottomRight: 4, bottomLeft: 18)
                        .fill(KiteTheme.accent)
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

            VStack(alignment: .leading, spacing: 5) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(KiteTheme.inkSecondary)
                    .padding(.leading, 2)

                let bubbleShape = BubbleCornersShape(
                    topLeft: 18,
                    topRight: 18,
                    bottomRight: 18,
                    bottomLeft: 4
                )

                Text(MarkdownRenderer.render(text))
                    .lineSpacing(4)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .background(
                        bubbleShape
                            .fill(KiteTheme.surface)
                            .shadow(color: KiteTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
                    )
                    .overlay(
                        bubbleShape
                            .stroke(KiteTheme.border, lineWidth: 1)
                    )
                    .accessibilityIdentifier(isComplete ? "assistantMessage" : "assistantStreaming")
            }

            Spacer(minLength: 24)
        }
    }
}

private struct ThinkingRowView: View {
    @State private var pulse = false

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            AssistantAvatarView()

            let pillShape = BubbleCornersShape(
                topLeft: 18,
                topRight: 18,
                bottomRight: 18,
                bottomLeft: 4
            )

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(KiteTheme.inkSecondary)
                            .frame(width: 5.5, height: 5.5)
                            .opacity(pulse ? 1.0 : 0.25)
                            .animation(
                                .easeInOut(duration: 0.65)
                                    .repeatForever(autoreverses: true)
                                    .delay(Double(index) * 0.18),
                                value: pulse
                            )
                    }
                }
                Text("Thinking…")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(KiteTheme.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                pillShape
                    .fill(KiteTheme.surface)
                    .shadow(color: KiteTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
            )
            .overlay(
                pillShape.stroke(KiteTheme.border, lineWidth: 1)
            )

            Spacer(minLength: 24)
        }
        .onAppear {
            pulse = true
        }
    }
}

private struct ErrorCardRowView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatarView()

            HStack(spacing: 10) {
                Text(message)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(KiteTheme.errorText)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onRetry) {
                    Text("Retry")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(KiteTheme.errorText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(KiteTheme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KiteTheme.errorBorder, lineWidth: 1)
                        )
                        .cornerRadius(8)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(KiteTheme.errorBg)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KiteTheme.errorBorder, lineWidth: 1)
            )
            .cornerRadius(14)

            Spacer(minLength: 24)
        }
    }
}

private struct ComposerDockView: View {
    @Binding var draft: String
    let disabled: Bool
    let onSend: () -> Void

    private var canSend: Bool {
        !disabled && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KiteTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField(
                    "Ask about plans, billing, or your order…",
                    text: $draft
                )
                .font(.system(size: 14, weight: .regular))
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
                        .background(canSend ? KiteTheme.accent : KiteTheme.disabled)
                        .cornerRadius(10)
                }
                .disabled(!canSend)
                .accessibilityIdentifier("sendButton")
                .accessibilityLabel("Send message")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(KiteTheme.canvas)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KiteTheme.border, lineWidth: 1)
            )
            .cornerRadius(14)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KiteTheme.surface)
        }
    }
}
