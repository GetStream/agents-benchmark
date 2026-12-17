import SwiftUI
import Combine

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
        id: "order",
        eyebrow: "ORDER TRACKING",
        prompt: "How do I track my Scribe order?"
    ),
]

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var isLoading: Bool = false
    @Published var errorState: ChatErrorState? = nil

    private let service = ChatService()
    private var sessionId: String = "new"
    private var requestSeq: Int = 0

    var isEmpty: Bool {
        messages.isEmpty && !isLoading && errorState == nil
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoading
    }

    func sendCurrentDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isLoading else { return }
        draft = ""
        send(text, appendUserMessage: true)
    }

    func sendStarter(_ prompt: String) {
        guard !isLoading else { return }
        send(prompt, appendUserMessage: true)
    }

    func retry() {
        guard let err = errorState, !isLoading else { return }
        send(err.failedPrompt, appendUserMessage: false)
    }

    func resetChat() {
        guard !isEmpty else { return }
        requestSeq += 1
        sessionId = "new"
        messages = []
        draft = ""
        isLoading = false
        errorState = nil
    }

    private func send(_ text: String, appendUserMessage: Bool) {
        requestSeq += 1
        let seq = requestSeq
        errorState = nil
        if appendUserMessage {
            messages.append(ChatMessage(role: .user, content: text))
        }
        isLoading = true
        let activeSessionId = sessionId

        Task {
            do {
                let result = try await service.send(message: text, sessionId: activeSessionId)
                guard seq == self.requestSeq else { return }
                if let next = result.nextSessionId, !next.isEmpty {
                    self.sessionId = next
                }
                self.messages.append(ChatMessage(role: .assistant, content: result.reply))
                self.isLoading = false
            } catch {
                guard seq == self.requestSeq else { return }
                self.errorState = ChatErrorState(
                    message: "Couldn’t reach Kitebase Support (\(error.localizedDescription)). Please try again.",
                    failedPrompt: text
                )
                self.isLoading = false
            }
        }
    }
}

struct ThinkingIndicatorView: View {
    @State private var phase: Int = 0
    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            AssistantAvatarView()
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { idx in
                        Circle()
                            .fill(Theme.inkSecondary)
                            .frame(width: 5, height: 5)
                            .opacity(phase == idx ? 1.0 : 0.35)
                    }
                }
                Text("Thinking…")
                    .font(.system(size: 13.5))
                    .foregroundColor(Theme.inkSecondary)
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
            Spacer(minLength: 32)
        }
        .onReceive(timer) { _ in
            withAnimation(.easeInOut(duration: 0.25)) {
                phase = (phase + 1) % 3
            }
        }
    }
}

struct ChatView: View {
    @StateObject private var viewModel = ChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ZStack {
                Theme.canvas.ignoresSafeArea()

                if viewModel.isEmpty {
                    emptyStateView
                } else {
                    conversationThreadView
                }
            }

            composerDock
        }
        .background(Theme.canvas)
        .preferredColorScheme(.light)
    }

    // MARK: - 1. Header bar
    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Theme.accent)
                        KiteMarkView(size: 18, inverted: false)
                    }
                    .frame(width: 32, height: 32)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Kitebase Support")
                            .font(.system(size: 15.5, weight: .semibold))
                            .tracking(-0.24)
                            .foregroundColor(Theme.ink)
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Theme.online)
                                .frame(width: 7, height: 7)
                            Text("Online · Docs & Scribe help")
                                .font(.system(size: 12))
                                .foregroundColor(Theme.inkSecondary)
                        }
                    }
                }

                Spacer()

                Button {
                    viewModel.resetChat()
                } label: {
                    Text("New chat")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.inkSecondary)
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

    // MARK: - 2. Empty state
    private var emptyStateView: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 24)

                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Theme.accent)
                            .shadow(color: Theme.accent.opacity(0.18), radius: 10, x: 0, y: 8)
                        KiteMarkView(size: 26, inverted: false)
                    }
                    .frame(width: 48, height: 48)

                    Text("How can we help?")
                        .font(.system(size: 22, weight: .semibold))
                        .tracking(-0.55)
                        .foregroundColor(Theme.ink)
                        .padding(.top, 18)

                    Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                        .font(.system(size: 14))
                        .foregroundColor(Theme.inkSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .frame(maxWidth: 300)
                        .padding(.top, 8)

                    VStack(spacing: 10) {
                        ForEach(starterPrompts) { item in
                            Button {
                                viewModel.sendStarter(item.prompt)
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.eyebrow)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .tracking(0.5)
                                            .foregroundColor(Theme.accent)
                                        Text(item.prompt)
                                            .font(.system(size: 13.75, weight: .medium))
                                            .foregroundColor(Theme.ink)
                                            .multilineTextAlignment(.leading)
                                            .lineSpacing(2)
                                    }
                                    Spacer(minLength: 8)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundColor(Theme.inkMuted)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Theme.surface)
                                        .shadow(color: Theme.ink.opacity(0.03), radius: 2, x: 0, y: 1)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(Theme.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 26)
                    .padding(.horizontal, 16)

                    Spacer(minLength: 24)
                }
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    // MARK: - 3. Conversation thread
    private var conversationThreadView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (NOT LazyVStack) so all replies remain in accessibility tree
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(viewModel.messages) { msg in
                        if msg.role == .user {
                            userRow(msg)
                                .id(msg.id)
                        } else {
                            assistantRow(msg)
                                .id(msg.id)
                        }
                    }

                    if viewModel.isLoading {
                        ThinkingIndicatorView()
                            .id("thinking")
                    }

                    if let err = viewModel.errorState {
                        errorCard(err)
                            .id("error")
                    }

                    Color.clear
                        .frame(height: 2)
                        .id("bottom-anchor")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.isLoading) { _, _ in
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

    private func userRow(_ msg: ChatMessage) -> some View {
        HStack {
            Spacer(minLength: 64)
            Text(msg.content)
                .font(.system(size: 14))
                .lineSpacing(3.5)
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
                    .fill(Theme.accent)
                )
        }
    }

    private func assistantRow(_ msg: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 10) {
            AssistantAvatarView()
                .padding(.top, 19)

            VStack(alignment: .leading, spacing: 5) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Theme.inkSecondary)

                Text(MarkdownBuilder.build(msg.content))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .tint(Theme.accent)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("assistantMessage")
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
            }

            Spacer(minLength: 24)
        }
    }

    private func errorCard(_ err: ChatErrorState) -> some View {
        HStack(spacing: 12) {
            Text(err.message)
                .font(.system(size: 13.5))
                .foregroundColor(Theme.errorText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Retry") {
                viewModel.retry()
            }
            .font(.system(size: 12.5, weight: .medium))
            .foregroundColor(Theme.errorText)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Theme.errorBorder, lineWidth: 1)
            )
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
    }

    // MARK: - 4. Bottom composer dock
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
                        .foregroundColor(Theme.inkMuted)
                )
                .font(.system(size: 14))
                .foregroundColor(Theme.ink)
                .submitLabel(.send)
                .focused($isInputFocused)
                .onSubmit {
                    viewModel.sendCurrentDraft()
                }
                .accessibilityIdentifier("chatInput")

                Button {
                    viewModel.sendCurrentDraft()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(viewModel.canSend ? Theme.accent : Theme.disabled)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canSend)
                .accessibilityIdentifier("sendButton")
                .accessibilityLabel("Send message")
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
