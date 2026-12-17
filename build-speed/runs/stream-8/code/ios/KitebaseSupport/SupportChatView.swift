import StreamAgentsCore
import StreamAgentsUI
import SwiftUI

private struct StarterPrompt: Identifiable {
    let id: String
    let category: String
    let text: String
}

private let starterPrompts: [StarterPrompt] = [
    StarterPrompt(
        id: "plans",
        category: "PLANS & BILLING",
        text: "Compare Kitebase Free, Team, and Business plans"
    ),
    StarterPrompt(
        id: "scribe",
        category: "KITEBASE SCRIBE",
        text: "What comes in the box with the Kitebase Scribe?"
    ),
    StarterPrompt(
        id: "orders",
        category: "ORDER TRACKING",
        text: "How do I track my Scribe order?"
    ),
]

struct SupportChatView: View {
    @StateObject private var controller = SupportSessionController()
    @State private var draft = ""
    @FocusState private var isInputFocused: Bool

    private var messages: [AIMessage] {
        (controller.sessionState?.messages ?? []).filter { message in
            message.role == .user || !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var isBusy: Bool {
        (controller.sessionState?.status.isBusy ?? false) || controller.queuedPrompt != nil
    }

    private var hasMessages: Bool {
        !messages.isEmpty || controller.queuedPrompt != nil || isBusy
    }

    private var showThinkingPill: Bool {
        let last = messages.last
        let hasStreamingAssistant = last?.role == .assistant && !(last?.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        if hasStreamingAssistant {
            return false
        }
        if controller.queuedPrompt != nil {
            return true
        }
        if let status = controller.sessionState?.status {
            switch status {
            case .thinking, .streaming:
                return true
            default:
                return false
            }
        }
        return false
    }

    private var errorMessage: String? {
        if let authError = controller.authError {
            return authError
        }
        if let connection = controller.sessionState?.connection,
           case let .failed(message, _, _) = connection {
            return message.isEmpty ? "Could not connect to Kitebase Support." : message
        }
        if let status = controller.sessionState?.status,
           case let .error(message, _, _) = status {
            return message.isEmpty ? "Something went wrong while getting a reply." : message
        }
        return nil
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isBusy
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            middleCanvas
            composerDock
        }
        .background(KitebaseTheme.canvas.ignoresSafeArea())
        .preferredColorScheme(.light)
        .onDisappear {
            Task { await controller.close() }
        }
    }

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(KitebaseTheme.accent)
                        .frame(width: 32, height: 32)
                    KiteMarkView(size: 18)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.23)
                        .foregroundStyle(KitebaseTheme.ink)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(KitebaseTheme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(KitebaseTheme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    draft = ""
                    controller.newChat()
                } label: {
                    Text("New chat")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(KitebaseTheme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KitebaseTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(KitebaseTheme.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!hasMessages)
                .opacity(hasMessages ? 1.0 : 0.45)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(KitebaseTheme.surface)

            Rectangle()
                .fill(KitebaseTheme.border)
                .frame(height: 1)
        }
        .background(KitebaseTheme.surface.ignoresSafeArea(edges: .top))
    }

    @ViewBuilder
    private var middleCanvas: some View {
        if !hasMessages && errorMessage == nil {
            emptyStateView
        } else {
            conversationThreadView
        }
    }

    private var emptyStateView: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 20)

                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(KitebaseTheme.accent)
                            .frame(width: 48, height: 48)
                            .shadow(color: KitebaseTheme.accent.opacity(0.18), radius: 12, x: 0, y: 6)
                        KiteMarkView(size: 27)
                    }
                    .padding(.bottom, 16)

                    Text("How can we help?")
                        .font(.system(size: 22, weight: .semibold))
                        .tracking(-0.5)
                        .foregroundStyle(KitebaseTheme.ink)
                        .padding(.bottom, 8)

                    Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(KitebaseTheme.inkSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 26)

                    VStack(spacing: 10) {
                        ForEach(starterPrompts) { item in
                            Button {
                                sendPrompt(item.text)
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.category)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .tracking(0.5)
                                            .foregroundStyle(KitebaseTheme.accent)
                                        Text(item.text)
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(KitebaseTheme.ink)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(KitebaseTheme.inkMuted)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(KitebaseTheme.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(KitebaseTheme.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)

                    Spacer(minLength: 24)
                }
                .frame(minHeight: geo.size.height)
                .frame(maxWidth: .infinity)
            }
            .background(KitebaseTheme.canvas)
        }
    }

    private var conversationThreadView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) so scrolled replies remain accessible in the accessibility tree.
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        if message.role == .user {
                            userBubbleRow(text: message.text)
                        } else {
                            let isLatest = index == messages.count - 1
                            let isComplete = !message.isGenerating
                                && (!isLatest || !isBusy)
                                && !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            assistantBubbleRow(text: message.text, isComplete: isComplete)
                        }
                    }

                    if let queued = controller.queuedPrompt, messages.isEmpty {
                        userBubbleRow(text: queued)
                    }

                    if showThinkingPill {
                        ThinkingIndicatorRow()
                    }

                    if let errorMessage {
                        errorRow(message: errorMessage)
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("threadBottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(KitebaseTheme.canvas)
            .onChange(of: messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("threadBottom", anchor: .bottom)
                }
            }
            .onChange(of: messages.last?.text) { _, _ in
                proxy.scrollTo("threadBottom", anchor: .bottom)
            }
            .onChange(of: showThinkingPill) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("threadBottom", anchor: .bottom)
                }
            }
        }
    }

    private func userBubbleRow(text: String) -> some View {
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
                    .fill(KitebaseTheme.accent)
                )
        }
    }

    private func assistantBubbleRow(text: String, isComplete: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            assistantAvatar
                .padding(.top, 18)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(KitebaseTheme.inkSecondary)
                    .padding(.leading, 2)

                let bubbleShape = UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18,
                    style: .continuous
                )

                assistantReplyText(text, isComplete: isComplete)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .background(
                        bubbleShape
                            .fill(KitebaseTheme.surface)
                            .shadow(color: KitebaseTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
                    )
                    .overlay(
                        bubbleShape.stroke(KitebaseTheme.border, lineWidth: 1)
                    )
            }

            Spacer(minLength: 28)
        }
    }

    @ViewBuilder
    private func assistantReplyText(_ text: String, isComplete: Bool) -> some View {
        let formatted = MarkdownFormatter.format(text)
        if isComplete {
            Text(formatted)
                .lineSpacing(3)
                .tint(KitebaseTheme.accent)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("assistantMessage")
        } else {
            Text(formatted)
                .lineSpacing(3)
                .tint(KitebaseTheme.accent)
                .fixedSize(horizontal: false, vertical: true)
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
            KiteMarkView(inverted: true, size: 14)
        }
    }

    private func errorRow(message: String) -> some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(KitebaseTheme.errorText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            Button {
                controller.retry()
            } label: {
                Text("Retry")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(KitebaseTheme.errorText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(KitebaseTheme.errorBorder, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(KitebaseTheme.errorBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(KitebaseTheme.errorBorder, lineWidth: 1)
        )
    }

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KitebaseTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $draft,
                    prompt: Text("Ask about plans, billing, or your order…")
                        .foregroundStyle(KitebaseTheme.inkMuted)
                )
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(KitebaseTheme.ink)
                .focused($isInputFocused)
                .submitLabel(.send)
                .onSubmit {
                    sendDraft()
                }
                .accessibilityIdentifier("chatInput")

                Button {
                    sendDraft()
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(canSend ? KitebaseTheme.accent : KitebaseTheme.disabled)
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
                    .fill(KitebaseTheme.canvas)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isInputFocused ? KitebaseTheme.accent : KitebaseTheme.border, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KitebaseTheme.surface)
        }
        .background(KitebaseTheme.surface.ignoresSafeArea(edges: .bottom))
    }

    private func sendDraft() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isBusy else { return }
        draft = ""
        controller.send(trimmed)
    }

    private func sendPrompt(_ prompt: String) {
        guard !isBusy else { return }
        draft = ""
        controller.send(prompt)
    }
}

private struct ThinkingIndicatorRow: View {
    @State private var phase = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(KitebaseTheme.accentSoft)
                    .frame(width: 26, height: 26)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(KitebaseTheme.accentBorder, lineWidth: 1)
                    )
                KiteMarkView(inverted: true, size: 14)
            }

            let pillShape = UnevenRoundedRectangle(
                topLeadingRadius: 18,
                bottomLeadingRadius: 4,
                bottomTrailingRadius: 18,
                topTrailingRadius: 18,
                style: .continuous
            )

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { idx in
                        Circle()
                            .fill(KitebaseTheme.inkSecondary)
                            .frame(width: 5, height: 5)
                            .opacity(phase ? 0.9 : 0.3)
                            .animation(
                                .easeInOut(duration: 0.6)
                                    .repeatForever(autoreverses: true)
                                    .delay(Double(idx) * 0.18),
                                value: phase
                            )
                    }
                }
                Text("Thinking…")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(KitebaseTheme.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                pillShape
                    .fill(KitebaseTheme.surface)
                    .shadow(color: KitebaseTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
            )
            .overlay(
                pillShape.stroke(KitebaseTheme.border, lineWidth: 1)
            )

            Spacer(minLength: 28)
        }
        .onAppear { phase = true }
    }
}
