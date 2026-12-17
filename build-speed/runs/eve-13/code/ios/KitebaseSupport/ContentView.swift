import SwiftUI

struct ContentView: View {
    @StateObject private var vm = ChatViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            if vm.isThreadEmpty {
                emptyState
            } else {
                conversationThread
            }

            composerDock
        }
        .background(KiteTheme.canvas.ignoresSafeArea())
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(KiteTheme.accent)
                        .frame(width: 32, height: 32)
                    KiteMarkView(inverted: false)
                        .frame(width: 19, height: 19)
                }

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
                            .font(.system(size: 12))
                            .foregroundColor(KiteTheme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                Button(action: {
                    vm.resetChat()
                }) {
                    Text("New chat")
                        .font(.system(size: 13, weight: .medium))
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
                .disabled(vm.isThreadEmpty)
                .opacity(vm.isThreadEmpty ? 0.45 : 1.0)
                .accessibilityIdentifier("newChatButton")
            }
            .padding(.horizontal, 16)
            .frame(height: 56)

            Rectangle()
                .fill(KiteTheme.border)
                .frame(height: 1)
        }
        .background(KiteTheme.surface.ignoresSafeArea(edges: .top))
    }

    // MARK: - Empty State

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 48)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KiteTheme.accent)
                        .frame(width: 48, height: 48)
                        .shadow(color: KiteTheme.accent.opacity(0.18), radius: 10, x: 0, y: 6)
                    KiteMarkView(inverted: false)
                        .frame(width: 27, height: 27)
                }
                .padding(.bottom, 16)

                Text("How can we help?")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundColor(KiteTheme.ink)
                    .padding(.bottom, 8)

                Text("Ask about Kitebase plans, billing, your Scribe tablet, or check an order.")
                    .font(.system(size: 14))
                    .foregroundColor(KiteTheme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 310)
                    .padding(.bottom, 26)

                VStack(spacing: 10) {
                    ForEach(StarterPrompt.all) { starter in
                        Button(action: {
                            isInputFocused = false
                            vm.sendStarter(starter)
                        }) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(starter.eyebrow)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.5)
                                        .foregroundColor(KiteTheme.accent)
                                    Text(starter.prompt)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundColor(KiteTheme.ink)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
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
                    }
                }
                .padding(.horizontal, 16)

                Spacer(minLength: 40)
            }
            .frame(maxWidth: .infinity)
        }
        .background(KiteTheme.canvas)
    }

    // MARK: - Conversation Thread

    private var conversationThread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Regular VStack (not LazyVStack) so all replies remain accessible in the accessibility tree
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(vm.messages) { msg in
                        if msg.role == .user {
                            userBubble(msg.content)
                                .id(msg.id)
                        } else {
                            assistantRow(msg.content)
                                .id(msg.id)
                        }
                    }

                    if vm.isLoading {
                        thinkingRow
                            .id("thinking")
                    }

                    if let errorText = vm.errorMessage {
                        errorRow(errorText)
                            .id("error")
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }
            .background(KiteTheme.canvas)
            .onChange(of: vm.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: vm.isLoading) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: vm.errorMessage) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
        }
    }

    private func userBubble(_ text: String) -> some View {
        HStack {
            Spacer(minLength: 56)
            Text(text)
                .font(.system(size: 14.5))
                .foregroundColor(.white)
                .lineSpacing(3)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(KiteTheme.accent)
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

    private func assistantRow(_ markdown: String) -> some View {
        let rendered = MarkdownBuilder.render(markdown)
        let bubbleShape = UnevenRoundedRectangle(
            topLeadingRadius: 18,
            bottomLeadingRadius: 4,
            bottomTrailingRadius: 18,
            topTrailingRadius: 18,
            style: .continuous
        )

        return VStack(alignment: .leading, spacing: 5) {
            Text("Kitebase Support")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(KiteTheme.inkSecondary)
                .padding(.leading, 34)

            HStack(alignment: .top, spacing: 8) {
                assistantAvatar

                Text(rendered.attributed)
                    .lineSpacing(3.5)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(rendered.plainText)
                    .accessibilityIdentifier("assistantMessage")
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .background(KiteTheme.surface)
                    .clipShape(bubbleShape)
                    .overlay(
                        bubbleShape.stroke(KiteTheme.border, lineWidth: 1)
                    )
                    .shadow(color: KiteTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)

                Spacer(minLength: 20)
            }
        }
    }

    private var assistantAvatar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(KiteTheme.accentSoft)
                .frame(width: 26, height: 26)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(KiteTheme.accentBorder, lineWidth: 1)
                )
            KiteMarkView(inverted: true)
                .frame(width: 15, height: 15)
        }
    }

    private var thinkingRow: some View {
        let pillShape = UnevenRoundedRectangle(
            topLeadingRadius: 18,
            bottomLeadingRadius: 4,
            bottomTrailingRadius: 18,
            topTrailingRadius: 18,
            style: .continuous
        )

        return HStack(alignment: .center, spacing: 8) {
            assistantAvatar

            HStack(spacing: 8) {
                PulsingDotsView()
                Text("Thinking…")
                    .font(.system(size: 13.5))
                    .foregroundColor(KiteTheme.inkSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(KiteTheme.surface)
            .clipShape(pillShape)
            .overlay(
                pillShape.stroke(KiteTheme.border, lineWidth: 1)
            )
            .shadow(color: KiteTheme.ink.opacity(0.04), radius: 2, x: 0, y: 1)

            Spacer()
        }
    }

    private func errorRow(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            assistantAvatar

            HStack(spacing: 10) {
                Text(message)
                    .font(.system(size: 13.5))
                    .foregroundColor(KiteTheme.errorText)
                    .fixedSize(horizontal: false, vertical: true)

                if vm.lastFailedPrompt != nil {
                    Button(action: {
                        vm.retryLast()
                    }) {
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
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(KiteTheme.errorBg)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KiteTheme.errorBorder, lineWidth: 1)
            )
            .cornerRadius(14)

            Spacer(minLength: 20)
        }
    }

    // MARK: - Bottom Composer Dock

    private var composerDock: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(KiteTheme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $vm.draft,
                    prompt: Text("Ask about plans, billing, or your order…")
                        .foregroundColor(KiteTheme.inkMuted)
                )
                .font(.system(size: 14.5))
                .foregroundColor(KiteTheme.ink)
                .focused($isInputFocused)
                .submitLabel(.send)
                .onSubmit {
                    if vm.canSend {
                        vm.sendDraft()
                    }
                }
                .accessibilityIdentifier("chatInput")

                Button(action: {
                    vm.sendDraft()
                }) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(vm.canSend ? KiteTheme.accent : KiteTheme.disabled)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .disabled(!vm.canSend)
                .accessibilityIdentifier("sendButton")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(KiteTheme.canvas)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isInputFocused ? KiteTheme.accent : KiteTheme.border, lineWidth: 1)
            )
            .cornerRadius(14)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(KiteTheme.surface.ignoresSafeArea(edges: .bottom))
    }
}

private struct PulsingDotsView: View {
    @State private var animate = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(KiteTheme.inkSecondary)
                    .frame(width: 5, height: 5)
                    .opacity(animate ? 0.95 : 0.3)
                    .animation(
                        .easeInOut(duration: 0.6)
                            .repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.18),
                        value: animate
                    )
            }
        }
        .onAppear {
            animate = true
        }
    }
}
