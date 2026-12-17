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

private func plainTextFromMarkdown(_ markdown: String) -> String {
    var result = markdown
    // Replace markdown links [label](url) with label
    if let linkRegex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\([^)]+\)"#) {
        let range = NSRange(result.startIndex..<result.endIndex, in: result)
        result = linkRegex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "$1")
    }
    // Remove bold markers and inline code backticks
    result = result.replacingOccurrences(of: "**", with: "")
    result = result.replacingOccurrences(of: "`", with: "")
    // Remove leading markdown heading hashes
    if let headingRegex = try? NSRegularExpression(pattern: #"(?m)^#{1,3}\s+"#) {
        let range = NSRange(result.startIndex..<result.endIndex, in: result)
        result = headingRegex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "")
    }
    return result
}

struct RootChatView: View {
    @StateObject private var bootstrap = AgentBootstrap()
    @State private var draft: String = ""
    @FocusState private var inputFocused: Bool

    private var messages: [AIMessage] {
        bootstrap.visibleMessages
    }

    private var hasThread: Bool {
        !messages.isEmpty ||
        bootstrap.queuedPrompt != nil ||
        bootstrap.showThinking ||
        bootstrap.activeErrorMessage != nil
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !bootstrap.isBusy
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ZStack {
                KBTheme.canvas.ignoresSafeArea(.container, edges: [])

                if !hasThread {
                    emptyStateView
                } else {
                    conversationScrollView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            composerDock
        }
        .background(KBTheme.surface.ignoresSafeArea())
        .preferredColorScheme(.light)
        .onDisappear {
            Task { await bootstrap.shutdown() }
        }
    }

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(KBTheme.accent)
                        .frame(width: 32, height: 32)
                    KiteMark(size: 18)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(KBTheme.ink)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(KBTheme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12))
                            .foregroundStyle(KBTheme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    draft = ""
                    bootstrap.startNewChat()
                } label: {
                    Text("New chat")
                        .font(.system(size: 12.5, weight: .medium))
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
                .disabled(!hasThread)
                .opacity(hasThread ? 1.0 : 0.45)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(KBTheme.surface)

            Rectangle()
                .fill(KBTheme.border)
                .frame(height: 1)
        }
    }

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 36)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KBTheme.accent)
                        .frame(width: 48, height: 48)
                        .shadow(color: KBTheme.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                    KiteMark(size: 26)
                }
                .padding(.bottom, 16)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundStyle(KBTheme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14))
                    .foregroundStyle(KBTheme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 300)
                    .padding(.bottom, 24)

                VStack(spacing: 10) {
                    ForEach(starterPrompts) { item in
                        Button {
                            bootstrap.send(item.prompt)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.eyebrow)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundStyle(KBTheme.accent)
                                    Text(item.prompt)
                                        .font(.system(size: 13.75, weight: .medium))
                                        .foregroundStyle(KBTheme.ink)
                                        .multilineTextAlignment(.leading)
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
                        .disabled(bootstrap.isBusy)
                    }
                }
                .frame(maxWidth: 440)

                Spacer(minLength: 24)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
        }
    }

    private var conversationScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) so all replies remain in the accessibility tree during multi-turn conversations.
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(messages.enumerated()), id: \.element.id) { idx, msg in
                        if msg.role == .user {
                            userBubbleRow(text: msg.text)
                        } else {
                            let isLast = idx == messages.count - 1
                            let isComplete = !msg.isGenerating && !(isLast && bootstrap.isBusy)
                            assistantBubbleRow(text: msg.text, isComplete: isComplete)
                        }
                    }

                    if let queued = bootstrap.queuedPrompt, messages.isEmpty {
                        userBubbleRow(text: queued)
                    }

                    if bootstrap.showThinking {
                        thinkingRow
                    }

                    if let errorMessage = bootstrap.activeErrorMessage {
                        errorRow(message: errorMessage)
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("threadBottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }
            .onChange(of: messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("threadBottom", anchor: .bottom)
                }
            }
            .onChange(of: bootstrap.showThinking) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("threadBottom", anchor: .bottom)
                }
            }
        }
    }

    private func userBubbleRow(text: String) -> some View {
        HStack {
            Spacer(minLength: 48)
            Text(text)
                .font(.system(size: 14.25))
                .foregroundStyle(Color.white)
                .lineSpacing(3)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 18,
                        bottomLeadingRadius: 18,
                        bottomTrailingRadius: 4,
                        topTrailingRadius: 18
                    )
                    .fill(KBTheme.accent)
                )
        }
    }

    private func assistantBubbleRow(text: String, isComplete: Bool) -> some View {
        HStack(alignment: .top, spacing: 9) {
            assistantAvatar
                .padding(.top, 19)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(KBTheme.inkSecondary)
                    .padding(.leading, 2)

                assistantBubble(text: text, isComplete: isComplete)
            }

            Spacer(minLength: 20)
        }
    }

    @ViewBuilder
    private func assistantBubble(text: String, isComplete: Bool) -> some View {
        let bubble = MarkdownMessageView(text: text)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18
                )
                .fill(KBTheme.surface)
                .shadow(color: KBTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18
                )
                .stroke(KBTheme.border, lineWidth: 1)
            )

        if isComplete {
            bubble
                .accessibilityElement(children: .combine)
                .accessibilityLabel(plainTextFromMarkdown(text))
                .accessibilityIdentifier("assistantMessage")
        } else {
            bubble
        }
    }

    private var assistantAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(KBTheme.accentSoft)
                .frame(width: 26, height: 26)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(KBTheme.accentBorder, lineWidth: 1)
                )
            KiteMark(size: 15, inverted: true)
        }
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 9) {
            assistantAvatar

            HStack(spacing: 8) {
                ThinkingDotsView()
                Text("Thinking…")
                    .font(.system(size: 13))
                    .foregroundStyle(KBTheme.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18
                )
                .fill(KBTheme.surface)
                .shadow(color: KBTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18
                )
                .stroke(KBTheme.border, lineWidth: 1)
            )

            Spacer(minLength: 20)
        }
    }

    private func errorRow(message: String) -> some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.system(size: 13.5))
                .foregroundStyle(KBTheme.errorText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if bootstrap.canRetryError {
                Button("Retry") {
                    bootstrap.retry()
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(KBTheme.errorText)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(KBTheme.errorBorder, lineWidth: 1)
                )
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(KBTheme.errorBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KBTheme.errorBorder, lineWidth: 1)
        )
    }

    private var composerDock: some View {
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
                .font(.system(size: 14.25))
                .foregroundStyle(KBTheme.ink)
                .submitLabel(.send)
                .focused($inputFocused)
                .onSubmit {
                    submitDraft()
                }
                .accessibilityIdentifier("chatInput")

                Button(action: submitDraft) {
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
                    .stroke(inputFocused ? KBTheme.accent : KBTheme.border, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(KBTheme.surface)
        }
    }

    private func submitDraft() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !bootstrap.isBusy else { return }
        draft = ""
        bootstrap.send(trimmed)
    }
}

private struct ThinkingDotsView: View {
    @State private var activeIndex: Int = 0
    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { idx in
                Circle()
                    .fill(KBTheme.inkSecondary)
                    .frame(width: 5, height: 5)
                    .opacity(activeIndex == idx ? 1.0 : 0.3)
                    .scaleEffect(activeIndex == idx ? 1.05 : 0.85)
                    .animation(.easeInOut(duration: 0.25), value: activeIndex)
            }
        }
        .onReceive(timer) { _ in
            activeIndex = (activeIndex + 1) % 3
        }
    }
}
