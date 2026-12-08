import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            middleCanvas
            composerDock
        }
        .background(Theme.canvas.ignoresSafeArea())
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Theme.accent)
                    KiteMarkView(size: 18, inverted: false)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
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

                Spacer()

                Button(action: { viewModel.newChat() }) {
                    Text("New chat")
                        .font(.system(size: 13, weight: .medium))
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

    // MARK: - Middle Canvas

    @ViewBuilder
    private var middleCanvas: some View {
        if viewModel.isEmpty {
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 52)

                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Theme.accent)
                            .shadow(color: Theme.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                        KiteMarkView(size: 26, inverted: false)
                    }
                    .frame(width: 48, height: 48)

                    Text("How can we help?")
                        .font(.system(size: 22.5, weight: .semibold))
                        .tracking(-0.5)
                        .foregroundColor(Theme.ink)
                        .padding(.top, 16)

                    Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                        .font(.system(size: 14))
                        .foregroundColor(Theme.inkSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .frame(maxWidth: 310)
                        .padding(.top, 8)

                    VStack(spacing: 10) {
                        ForEach(viewModel.starterPrompts) { item in
                            Button(action: { viewModel.sendStarter(item.prompt) }) {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.category)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .tracking(0.5)
                                            .foregroundColor(Theme.accent)
                                        Text(item.prompt)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(Theme.ink)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(Theme.inkMuted)
                                }
                                .padding(.horizontal, 15)
                                .padding(.vertical, 13)
                                .background(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .fill(Theme.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .stroke(Theme.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 24)
                    .padding(.horizontal, 18)

                    Spacer(minLength: 32)
                }
                .frame(maxWidth: .infinity)
            }
            .background(Theme.canvas)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        ForEach(viewModel.messages) { message in
                            if message.role == .user {
                                userBubbleRow(message)
                                    .id(message.id)
                            } else {
                                assistantBubbleRow(message)
                                    .id(message.id)
                            }
                        }

                        if viewModel.isThinking {
                            thinkingRow
                                .id("thinking-indicator")
                        }

                        if let err = viewModel.errorMessage {
                            errorRow(err)
                                .id("error-card")
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("bottom-anchor")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Theme.canvas)
                .onChange(of: viewModel.messages.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("bottom-anchor", anchor: .bottom)
                    }
                }
                .onChange(of: viewModel.isThinking) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("bottom-anchor", anchor: .bottom)
                    }
                }
            }
        }
    }

    private func userBubbleRow(_ message: ChatMessage) -> some View {
        HStack {
            Spacer(minLength: 56)
            Text(message.content)
                .font(.system(size: 14.5))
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
                    .fill(Theme.accent)
                )
        }
    }

    private func assistantBubbleRow(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatarView()
                .padding(.top, 19)

            VStack(alignment: .leading, spacing: 5) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Theme.inkSecondary)

                Text(MarkdownFormatter.format(message.content))
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)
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
                    .accessibilityIdentifier("assistantMessage")
            }

            Spacer(minLength: 24)
        }
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 9) {
            AssistantAvatarView()
            ThinkingPillView()
            Spacer(minLength: 24)
        }
    }

    private func errorRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            AssistantAvatarView()
            HStack(spacing: 10) {
                Text(text)
                    .font(.system(size: 13.5))
                    .foregroundColor(Theme.errorText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button(action: { viewModel.retry() }) {
                    Text("Retry")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(Theme.errorText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Theme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(Theme.errorBorder, lineWidth: 1)
                        )
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.errorBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.errorBorder, lineWidth: 1)
            )
            Spacer(minLength: 24)
        }
    }

    // MARK: - Composer Dock

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField(
                    "Ask about plans, billing, or your order…",
                    text: $viewModel.draft
                )
                .font(.system(size: 14.5))
                .foregroundColor(Theme.ink)
                .focused($isInputFocused)
                .submitLabel(.send)
                .onSubmit {
                    viewModel.sendCurrentDraft()
                }
                .accessibilityIdentifier("chatInput")

                Button(action: { viewModel.sendCurrentDraft() }) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(viewModel.canSend ? Theme.accent : Theme.disabled)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    .frame(width: 36, height: 36)
                }
                .disabled(!viewModel.canSend)
                .accessibilityIdentifier("sendButton")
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

private struct ThinkingPillView: View {
    @State private var phase: Int = 0
    private let timer = Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(Theme.inkSecondary)
                        .frame(width: 5.5, height: 5.5)
                        .opacity(phase == index ? 0.95 : 0.3)
                        .animation(.easeInOut(duration: 0.3), value: phase)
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
        .onReceive(timer) { _ in
            phase = (phase + 1) % 3
        }
    }
}
