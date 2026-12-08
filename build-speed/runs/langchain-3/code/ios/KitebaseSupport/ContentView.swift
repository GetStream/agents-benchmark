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

    private var headerBar: some View {
        VStack(spacing: 0) {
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
                        .tracking(-0.2)
                        .foregroundColor(Theme.ink)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Theme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(Theme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    viewModel.resetConversation()
                } label: {
                    Text("New chat")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Theme.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Theme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Theme.border, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .disabled(viewModel.isEmpty)
                .opacity(viewModel.isEmpty ? 0.45 : 1.0)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .background(Theme.surface.ignoresSafeArea(edges: .top))

            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
    }

    private var middleCanvas: some View {
        Group {
            if viewModel.isEmpty {
                emptyStateView
            } else {
                conversationThreadView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.canvas)
    }

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 36)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.accent)
                        .shadow(color: Theme.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                    KiteMarkView(size: 25, inverted: false)
                }
                .frame(width: 48, height: 48)

                Text("How can we help?")
                    .font(.system(size: 22.5, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundColor(Theme.ink)
                    .padding(.top, 18)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14.5, weight: .regular))
                    .lineSpacing(3)
                    .foregroundColor(Theme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                    .padding(.top, 8)

                VStack(spacing: 10) {
                    ForEach(StarterPrompt.defaults) { item in
                        Button {
                            viewModel.sendStarter(item)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.eyebrow)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.55)
                                        .foregroundColor(Theme.accent)
                                    Text(item.prompt)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(Theme.ink)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(Theme.inkMuted)
                            }
                            .padding(.horizontal, 15)
                            .padding(.vertical, 13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .stroke(Theme.border, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 26)
                .padding(.bottom, 24)

                Spacer(minLength: 24)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var conversationThreadView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(viewModel.messages) { msg in
                        if msg.role == .user {
                            userBubbleRow(msg)
                                .id(msg.id)
                        } else {
                            assistantBubbleRow(msg)
                                .id(msg.id)
                        }
                    }

                    if viewModel.isSending {
                        thinkingRow
                            .id("thinking-indicator")
                    }

                    if let err = viewModel.errorMessage {
                        errorRow(err)
                            .id("error-indicator")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("bottom-anchor")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.isSending) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.errorMessage) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
            }
        }
    }

    private func userBubbleRow(_ msg: ChatMessage) -> some View {
        HStack {
            Spacer(minLength: 56)
            Text(msg.content)
                .font(.system(size: 14.5, weight: .regular))
                .lineSpacing(3)
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.accent)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 18,
                        bottomLeadingRadius: 18,
                        bottomTrailingRadius: 4,
                        topTrailingRadius: 18,
                        style: .continuous
                    )
                )
        }
    }

    private func assistantBubbleRow(_ msg: ChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Kitebase Support")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(Theme.inkSecondary)
                .padding(.leading, 34)

            HStack(alignment: .top, spacing: 8) {
                AssistantAvatarView()

                let shape = UnevenRoundedRectangle(
                    topLeadingRadius: 18,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 18,
                    topTrailingRadius: 18,
                    style: .continuous
                )

                Text(MarkdownFormatter.attributedString(from: msg.content))
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("assistantMessage")
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Theme.surface)
                    .overlay(shape.stroke(Theme.border, lineWidth: 1))
                    .clipShape(shape)
                    .shadow(color: Theme.ink.opacity(0.04), radius: 2, x: 0, y: 1)

                Spacer(minLength: 18)
            }
        }
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 8) {
            AssistantAvatarView()

            let shape = UnevenRoundedRectangle(
                topLeadingRadius: 18,
                bottomLeadingRadius: 4,
                bottomTrailingRadius: 18,
                topTrailingRadius: 18,
                style: .continuous
            )

            HStack(spacing: 8) {
                ThinkingDotsView()
                Text("Thinking…")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(Theme.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Theme.surface)
            .overlay(shape.stroke(Theme.border, lineWidth: 1))
            .clipShape(shape)
            .shadow(color: Theme.ink.opacity(0.04), radius: 2, x: 0, y: 1)

            Spacer(minLength: 24)
        }
    }

    private func errorRow(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            AssistantAvatarView()

            let shape = UnevenRoundedRectangle(
                topLeadingRadius: 16,
                bottomLeadingRadius: 4,
                bottomTrailingRadius: 16,
                topTrailingRadius: 16,
                style: .continuous
            )

            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(Theme.errorText)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    viewModel.retryLast()
                } label: {
                    Text("Retry")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Theme.errorText)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Theme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Theme.errorBorder, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.errorBg)
            .overlay(shape.stroke(Theme.errorBorder, lineWidth: 1))
            .clipShape(shape)

            Spacer(minLength: 24)
        }
    }

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField("Ask about plans, billing, or your order…", text: $viewModel.draft)
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundColor(Theme.ink)
                    .focused($isInputFocused)
                    .submitLabel(.send)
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
                        .background(viewModel.canSend ? Theme.accent : Theme.disabled)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .disabled(!viewModel.canSend)
                .accessibilityIdentifier("sendButton")
                .accessibilityLabel("Send")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(Theme.canvas)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isInputFocused ? Theme.accent : Theme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.surface.ignoresSafeArea(edges: .bottom))
        }
    }
}

struct ThinkingDotsView: View {
    @State private var activeIndex = 0
    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { idx in
                Circle()
                    .fill(Theme.inkSecondary)
                    .frame(width: 5, height: 5)
                    .opacity(activeIndex == idx ? 1.0 : 0.3)
                    .scaleEffect(activeIndex == idx ? 1.08 : 0.9)
                    .animation(.easeInOut(duration: 0.25), value: activeIndex)
            }
        }
        .onReceive(timer) { _ in
            activeIndex = (activeIndex + 1) % 3
        }
    }
}
