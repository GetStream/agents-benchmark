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
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Theme.accent)
                        .frame(width: 32, height: 32)
                    KiteMarkView(inverted: false, size: 18)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.23)
                        .foregroundStyle(Theme.ink)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Theme.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(Theme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    viewModel.startNewChat()
                } label: {
                    Text("New chat")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.inkSecondary)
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

    // MARK: - Middle Canvas

    private var middleCanvas: some View {
        GeometryReader { geo in
            if viewModel.isEmpty {
                ScrollView {
                    emptyStateView
                        .frame(minHeight: geo.size.height)
                }
                .background(Theme.canvas)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(viewModel.messages) { msg in
                                if msg.role == .user {
                                    userMessageRow(msg.content, maxWidth: geo.size.width * 0.80)
                                        .id(msg.id)
                                } else {
                                    assistantMessageRow(msg.content, maxWidth: geo.size.width * 0.90)
                                        .id(msg.id)
                                }
                            }

                            if viewModel.isLoading {
                                thinkingRow
                                    .id("thinking-row")
                            }

                            if let err = viewModel.errorInfo {
                                errorRow(err)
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
                    .background(Theme.canvas)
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
                    .onChange(of: viewModel.errorInfo) { _, _ in
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("bottom-anchor", anchor: .bottom)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.accent)
                    .frame(width: 48, height: 48)
                    .shadow(color: Theme.accent.opacity(0.18), radius: 10, x: 0, y: 8)
                KiteMarkView(inverted: false, size: 25)
            }
            .padding(.bottom, 16)

            Text("How can we help?")
                .font(.system(size: 22, weight: .semibold))
                .tracking(-0.55)
                .foregroundStyle(Theme.ink)
                .padding(.bottom, 8)

            Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                .font(.system(size: 14, weight: .regular))
                .lineSpacing(4)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
                .padding(.bottom, 24)

            VStack(spacing: 10) {
                ForEach(ChatViewModel.starterPrompts) { item in
                    Button {
                        viewModel.sendStarter(item.prompt)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.eyebrow)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .tracking(0.5)
                                    .foregroundStyle(Theme.accent)
                                Text(item.prompt)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(Theme.ink)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 6)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.inkMuted)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Theme.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)

            Spacer(minLength: 24)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Conversation Rows

    private func userMessageRow(_ text: String, maxWidth: CGFloat) -> some View {
        HStack {
            Spacer(minLength: 24)
            Text(text)
                .font(.system(size: 14.5, weight: .regular))
                .lineSpacing(3.5)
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
                    .fill(Theme.accent)
                )
                .frame(maxWidth: maxWidth, alignment: .trailing)
        }
        .frame(maxWidth: .infinity)
    }

    private func assistantMessageRow(_ text: String, maxWidth: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 9) {
            assistantAvatar
                .padding(.top, 19)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)

                Text(MarkdownRenderer.render(text))
                    .lineSpacing(3.5)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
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
            .frame(maxWidth: maxWidth, alignment: .leading)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var assistantAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.accentSoft)
                .frame(width: 26, height: 26)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Theme.accentBorder, lineWidth: 1)
                .frame(width: 26, height: 26)
            KiteMarkView(inverted: true, size: 14)
        }
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 9) {
            assistantAvatar
            ThinkingPillView()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func errorRow(_ err: ChatErrorInfo) -> some View {
        HStack(alignment: .top, spacing: 9) {
            assistantAvatar
            VStack(alignment: .leading, spacing: 8) {
                Text("Couldn't get a reply: \(err.message)")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(Theme.errorText)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    viewModel.retryLast()
                } label: {
                    Text("Retry")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.errorText)
                        .padding(.horizontal, 11)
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
            Spacer(minLength: 16)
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
                    "",
                    text: $viewModel.draft,
                    prompt: Text("Ask about plans, billing, or your order…")
                        .foregroundStyle(Theme.inkMuted)
                )
                .font(.system(size: 14.5, weight: .regular))
                .foregroundStyle(Theme.ink)
                .focused($isInputFocused)
                .submitLabel(.send)
                .onSubmit {
                    viewModel.sendDraft()
                }
                .accessibilityIdentifier("chatInput")

                Button {
                    viewModel.sendDraft()
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(viewModel.canSend ? Theme.accent : Theme.disabled)
                            .frame(width: 36, height: 36)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.white)
                    }
                }
                .buttonStyle(.plain)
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
    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { idx in
                    Circle()
                        .fill(Theme.inkSecondary)
                        .frame(width: 5, height: 5)
                        .opacity(phase == idx ? 1.0 : 0.3)
                }
            }
            Text("Thinking…")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(Theme.inkSecondary)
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
            withAnimation(.easeInOut(duration: 0.25)) {
                phase = (phase + 1) % 3
            }
        }
    }
}
