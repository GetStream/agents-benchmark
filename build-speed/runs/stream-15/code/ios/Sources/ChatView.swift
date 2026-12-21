import StreamAgentsCore
import StreamAgentsUI
import SwiftUI

private struct StarterPromptItem: Identifiable {
    let id: String
    let eyebrow: String
    let prompt: String
}

private let starterPrompts: [StarterPromptItem] = [
    StarterPromptItem(
        id: "plans",
        eyebrow: "PLANS & BILLING",
        prompt: "Compare Kitebase Free, Team, and Business plans"
    ),
    StarterPromptItem(
        id: "scribe",
        eyebrow: "KITEBASE SCRIBE",
        prompt: "What comes in the box with the Kitebase Scribe?"
    ),
    StarterPromptItem(
        id: "tracking",
        eyebrow: "ORDER TRACKING",
        prompt: "How do I track my Scribe order?"
    ),
]

struct ChatScreen: View {
    @ObservedObject var store: SupportChatStore

    var body: some View {
        ChatSessionContent(
            store: store,
            state: store.sessionState
        )
    }
}

private struct ChatSessionContent: View {
    @ObservedObject var store: SupportChatStore
    @ObservedObject var state: AgentSessionState
    @State private var draft: String = ""

    private var visibleMessages: [AIMessage] {
        state.messages.filter { message in
            if message.role == .user {
                return true
            }
            return !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var hasVisibleStreamingAssistant: Bool {
        guard let last = visibleMessages.last else { return false }
        return last.role == .assistant && last.isGenerating
    }

    private var showThinking: Bool {
        state.status.isBusy && !hasVisibleStreamingAssistant
    }

    private var errorMessage: String? {
        if case .error(let message, _, _) = state.status {
            return message.isEmpty ? "Something went wrong while generating a reply." : message
        }
        if case .failed(let message, _, _) = state.connection {
            return message.isEmpty ? "Unable to connect to Kitebase Support." : message
        }
        return nil
    }

    private var hasConversation: Bool {
        !visibleMessages.isEmpty || state.status.isBusy || errorMessage != nil
    }

    private var sendDisabled: Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || state.status.isBusy
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            if !hasConversation {
                emptyStateView
            } else {
                conversationScrollView
            }

            composerDock
        }
        .background(KitebaseTheme.canvas.ignoresSafeArea())
        .preferredColorScheme(.light)
    }

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(KitebaseTheme.accent)
                    .frame(width: 32, height: 32)
                    .overlay(KiteMarkView(size: 18))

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

                Button {
                    draft = ""
                    store.resetConversation()
                } label: {
                    Text("New chat")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(KitebaseTheme.inkSecondary)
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
                .disabled(!hasConversation)
                .opacity(hasConversation ? 1.0 : 0.45)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .background(KitebaseTheme.surface.ignoresSafeArea(edges: .top))

            Rectangle()
                .fill(KitebaseTheme.border)
                .frame(height: 1)
        }
    }

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 44)

                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KitebaseTheme.accent)
                    .frame(width: 48, height: 48)
                    .overlay(KiteMarkView(size: 26))
                    .shadow(
                        color: KitebaseTheme.accent.opacity(0.18),
                        radius: 10,
                        x: 0,
                        y: 8
                    )
                    .padding(.bottom, 16)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundColor(KitebaseTheme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14, weight: .regular))
                    .lineSpacing(4)
                    .multilineTextAlignment(.center)
                    .foregroundColor(KitebaseTheme.inkSecondary)
                    .frame(maxWidth: 320)
                    .padding(.bottom, 26)

                VStack(spacing: 10) {
                    ForEach(starterPrompts) { item in
                        Button {
                            store.send(item.prompt)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.eyebrow)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.55)
                                        .foregroundColor(KitebaseTheme.accent)

                                    Text(item.prompt)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .lineSpacing(2)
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
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(KitebaseTheme.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(KitebaseTheme.border, lineWidth: 1)
                            )
                            .shadow(
                                color: KitebaseTheme.ink.opacity(0.03),
                                radius: 2,
                                x: 0,
                                y: 1
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: 440)

                Spacer(minLength: 32)
            }
            .frame(maxWidth: .infinity)
        }
        .background(KitebaseTheme.canvas)
    }

    private var conversationScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) so all replies remain accessible in multi-turn conversations.
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(visibleMessages, id: \.id) { message in
                        if message.role == .user {
                            UserMessageRow(text: message.text)
                        } else {
                            AssistantMessageRow(message: message)
                        }
                    }

                    if showThinking {
                        ThinkingRow()
                    }

                    if let errorMessage {
                        ErrorRow(message: errorMessage) {
                            store.retry()
                        }
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("bottomAnchor")
                }
                .padding(.vertical, 16)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(KitebaseTheme.canvas)
            .onChange(of: visibleMessages.count) { _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottomAnchor", anchor: .bottom)
                }
            }
            .onChange(of: visibleMessages.last?.text ?? "") { _ in
                proxy.scrollTo("bottomAnchor", anchor: .bottom)
            }
            .onChange(of: showThinking) { _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottomAnchor", anchor: .bottom)
                }
            }
        }
    }

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KitebaseTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField("Ask about plans, billing, or your order…", text: $draft)
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundColor(KitebaseTheme.ink)
                    .submitLabel(.send)
                    .onSubmit {
                        submitDraft()
                    }
                    .accessibilityIdentifier("chatInput")

                Button {
                    submitDraft()
                } label: {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(sendDisabled ? KitebaseTheme.disabled : KitebaseTheme.accent)
                        .frame(width: 36, height: 36)
                        .overlay(
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                        )
                }
                .buttonStyle(.plain)
                .disabled(sendDisabled)
                .accessibilityIdentifier("sendButton")
                .accessibilityLabel("Send")
            }
            .padding(.top, 6)
            .padding(.bottom, 6)
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KitebaseTheme.canvas)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KitebaseTheme.border, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KitebaseTheme.surface.ignoresSafeArea(edges: .bottom))
        }
    }

    private func submitDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !state.status.isBusy else { return }
        draft = ""
        store.send(text)
    }
}

private struct UserMessageRow: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 48)
            Text(text)
                .font(.system(size: 14, weight: .regular))
                .lineSpacing(4)
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    BubbleShape(
                        topLeading: 18,
                        topTrailing: 18,
                        bottomTrailing: 4,
                        bottomLeading: 18
                    )
                    .fill(KitebaseTheme.accent)
                )
        }
    }
}

private struct AssistantMessageRow: View {
    let message: AIMessage

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            // Kept OUTSIDE the assistantMessage accessibility element.
            Text("Kitebase Support")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(KitebaseTheme.inkSecondary)
                .padding(.leading, 34)

            HStack(alignment: .top, spacing: 8) {
                AssistantAvatarView()

                StreamingMessageView(
                    content: message.text,
                    isGenerating: message.isGenerating
                )
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
                .background(
                    BubbleShape(
                        topLeading: 18,
                        topTrailing: 18,
                        bottomTrailing: 18,
                        bottomLeading: 4
                    )
                    .fill(KitebaseTheme.surface)
                )
                .overlay(
                    BubbleShape(
                        topLeading: 18,
                        topTrailing: 18,
                        bottomTrailing: 18,
                        bottomLeading: 4
                    )
                    .stroke(KitebaseTheme.border, lineWidth: 1)
                )
                .shadow(
                    color: KitebaseTheme.ink.opacity(0.04),
                    radius: 2,
                    x: 0,
                    y: 1
                )
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(
                    message.isGenerating ? "assistantMessageStreaming" : "assistantMessage"
                )

                Spacer(minLength: 24)
            }
        }
    }
}

private struct ThinkingRow: View {
    @State private var pulse = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            AssistantAvatarView()

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(KitebaseTheme.inkSecondary)
                            .frame(width: 6, height: 6)
                            .opacity(pulse ? 0.9 : 0.25)
                            .animation(
                                .easeInOut(duration: 0.7)
                                    .repeatForever(autoreverses: true)
                                    .delay(Double(index) * 0.2),
                                value: pulse
                            )
                    }
                }
                Text("Thinking…")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(KitebaseTheme.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                BubbleShape(
                    topLeading: 18,
                    topTrailing: 18,
                    bottomTrailing: 18,
                    bottomLeading: 4
                )
                .fill(KitebaseTheme.surface)
            )
            .overlay(
                BubbleShape(
                    topLeading: 18,
                    topTrailing: 18,
                    bottomTrailing: 18,
                    bottomLeading: 4
                )
                .stroke(KitebaseTheme.border, lineWidth: 1)
            )
            .shadow(
                color: KitebaseTheme.ink.opacity(0.04),
                radius: 2,
                x: 0,
                y: 1
            )

            Spacer(minLength: 24)
        }
        .onAppear {
            pulse = true
        }
    }
}

private struct ErrorRow: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            AssistantAvatarView()

            HStack(spacing: 12) {
                Text(message)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(KitebaseTheme.errorText)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Retry", action: onRetry)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(KitebaseTheme.errorText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(KitebaseTheme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(KitebaseTheme.errorBorder, lineWidth: 1)
                    )
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(KitebaseTheme.errorBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KitebaseTheme.errorBorder, lineWidth: 1)
            )

            Spacer(minLength: 24)
        }
    }
}
