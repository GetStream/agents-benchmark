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
        .background(DesignTokens.canvas.ignoresSafeArea())
        .tint(DesignTokens.accent)
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(DesignTokens.accent)
                        .frame(width: 32, height: 32)
                    KiteMarkView(inverted: false, size: 18)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Kitebase Support")
                        .font(.system(size: 15.5, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundColor(DesignTokens.ink)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(DesignTokens.online)
                            .frame(width: 7, height: 7)
                        Text("Online · Docs & Scribe help")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundColor(DesignTokens.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button(action: viewModel.startNewChat) {
                    Text("New chat")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(DesignTokens.inkSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(DesignTokens.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(DesignTokens.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isEmpty)
                .opacity(viewModel.isEmpty ? 0.45 : 1.0)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(DesignTokens.surface)

            Rectangle()
                .fill(DesignTokens.border)
                .frame(height: 1)
        }
        .background(DesignTokens.surface.ignoresSafeArea(edges: .top))
    }

    // MARK: - Middle Canvas

    private var middleCanvas: some View {
        Group {
            if viewModel.isEmpty {
                emptyState
            } else {
                conversationThread
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.canvas)
    }

    private var emptyState: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 24)

                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(DesignTokens.accent)
                            .frame(width: 48, height: 48)
                            .shadow(color: DesignTokens.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                        KiteMarkView(inverted: false, size: 25)
                    }
                    .padding(.bottom, 16)

                    Text("How can we help?")
                        .font(.system(size: 22.5, weight: .semibold))
                        .tracking(-0.4)
                        .foregroundColor(DesignTokens.ink)
                        .padding(.bottom, 8)

                    Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                        .font(.system(size: 14, weight: .regular))
                        .lineSpacing(3)
                        .foregroundColor(DesignTokens.inkSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 300)
                        .padding(.bottom, 24)

                    VStack(spacing: 10) {
                        ForEach(StarterPrompt.all) { item in
                            Button(action: { viewModel.sendStarter(item.prompt) }) {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.category)
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .tracking(0.5)
                                            .foregroundColor(DesignTokens.accent)
                                        Text(item.prompt)
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundColor(DesignTokens.ink)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 8)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(DesignTokens.inkMuted)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .frame(maxWidth: 440, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                                        .fill(DesignTokens.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                                        .stroke(DesignTokens.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
        }
    }

    private var conversationThread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Use regular VStack (not LazyVStack) so all replies remain in the accessibility tree.
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(viewModel.messages) { message in
                        if message.role == .user {
                            userRow(message.text)
                                .id(message.id)
                        } else {
                            assistantRow(message.text)
                                .id(message.id)
                        }
                    }

                    if viewModel.isLoading {
                        thinkingRow
                            .id("thinking-indicator")
                    }

                    if let error = viewModel.errorMessage {
                        errorRow(error)
                            .id("error-card")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("thread-bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }
            .onChange(of: viewModel.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.isLoading) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("thread-bottom", anchor: .bottom)
                }
            }
        }
    }

    private func userRow(_ text: String) -> some View {
        HStack {
            Spacer(minLength: 56)
            Text(text)
                .font(.system(size: 14.5, weight: .regular))
                .lineSpacing(3)
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    BubbleShape(topLeft: 18, topRight: 18, bottomRight: 4, bottomLeft: 18)
                        .fill(DesignTokens.accent)
                )
        }
    }

    private func assistantRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            assistantAvatar
                .padding(.top, 18)

            VStack(alignment: .leading, spacing: 4) {
                Text("Kitebase Support")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(DesignTokens.inkSecondary)
                    .padding(.leading, 2)

                Text(MarkdownFormatter.attributedString(from: text))
                    .font(.system(size: 14, weight: .regular))
                    .lineSpacing(3.5)
                    .foregroundColor(DesignTokens.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("assistantMessage")
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .background(
                        BubbleShape(topLeft: 18, topRight: 18, bottomRight: 18, bottomLeft: 4)
                            .fill(DesignTokens.surface)
                            .shadow(color: DesignTokens.ink.opacity(0.04), radius: 2, x: 0, y: 1)
                    )
                    .overlay(
                        BubbleShape(topLeft: 18, topRight: 18, bottomRight: 18, bottomLeft: 4)
                            .stroke(DesignTokens.border, lineWidth: 1)
                    )
            }

            Spacer(minLength: 24)
        }
    }

    private var assistantAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(DesignTokens.accentSoft)
                .frame(width: 26, height: 26)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(DesignTokens.accentBorder, lineWidth: 1)
                )
            KiteMarkView(inverted: true, size: 13)
        }
    }

    private var thinkingRow: some View {
        HStack(alignment: .center, spacing: 8) {
            assistantAvatar
            ThinkingPillView()
            Spacer(minLength: 24)
        }
    }

    private func errorRow(_ message: String) -> some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundColor(DesignTokens.errorText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            Button("Retry", action: viewModel.retryLastPrompt)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(DesignTokens.errorText)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(DesignTokens.errorBorder, lineWidth: 1)
                )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(DesignTokens.errorBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(DesignTokens.errorBorder, lineWidth: 1)
        )
    }

    // MARK: - Bottom Composer Dock

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(DesignTokens.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField("Ask about plans, billing, or your order…", text: $viewModel.draft)
                    .font(.system(size: 14.5))
                    .foregroundColor(DesignTokens.ink)
                    .submitLabel(.send)
                    .focused($isInputFocused)
                    .disabled(viewModel.isLoading)
                    .onSubmit {
                        viewModel.sendDraft()
                    }
                    .accessibilityIdentifier("chatInput")

                Button(action: viewModel.sendDraft) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(viewModel.canSend ? DesignTokens.accent : DesignTokens.disabled)
                            .frame(width: 36, height: 36)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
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
                    .fill(DesignTokens.canvas)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isInputFocused ? DesignTokens.accent : DesignTokens.border, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(DesignTokens.surface.ignoresSafeArea(edges: .bottom))
    }
}

struct ThinkingPillView: View {
    @State private var phase: Int = 0
    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(DesignTokens.inkSecondary)
                        .frame(width: 5, height: 5)
                        .opacity(phase == index ? 1.0 : 0.35)
                        .animation(.easeInOut(duration: 0.3), value: phase)
                }
            }
            Text("Thinking…")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundColor(DesignTokens.inkSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            BubbleShape(topLeft: 18, topRight: 18, bottomRight: 18, bottomLeft: 4)
                .fill(DesignTokens.surface)
                .shadow(color: DesignTokens.ink.opacity(0.04), radius: 2, x: 0, y: 1)
        )
        .overlay(
            BubbleShape(topLeft: 18, topRight: 18, bottomRight: 18, bottomLeft: 4)
                .stroke(DesignTokens.border, lineWidth: 1)
        )
        .onReceive(timer) { _ in
            phase = (phase + 1) % 3
        }
    }
}
