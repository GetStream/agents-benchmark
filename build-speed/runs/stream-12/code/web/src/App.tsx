import { useEffect, useRef, useState, type FormEvent } from "react";
import type { AgentSessionStateValue, AIMessage } from "@stream-io/stream-agents/chat";
import { useStateStore } from "@stream-io/stream-agents/react";
import { isAnswering, useAgentSessionState } from "@stream-io/stream-agents-react";
import ReactMarkdown from "react-markdown";
import remarkGfm from "remark-gfm";

import { bootStreamAgents, type AgentBoot } from "./session";

const STARTER_PROMPTS = [
  {
    eyebrow: "PLANS & BILLING",
    prompt: "Compare Kitebase Free, Team, and Business plans",
  },
  {
    eyebrow: "KITEBASE SCRIBE",
    prompt: "What comes in the box with the Kitebase Scribe?",
  },
  {
    eyebrow: "ORDER TRACKING",
    prompt: "How do I track my Scribe order?",
  },
] as const;

const selectSessionView = ({ messages, status, connection }: AgentSessionStateValue) => ({
  messages,
  status,
  connection,
});

function KiteMark({ inverted = false }: { inverted?: boolean }) {
  return (
    <svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
      <path
        d="M12 2.5L20 10.5L12 21.5L4 10.5L12 2.5Z"
        fill={inverted ? "#1F4E5F" : "#FFFFFF"}
      />
      <path
        d="M12 2.5V21.5M4 10.5H20"
        stroke={inverted ? "#E9F1F4" : "#1F4E5F"}
        strokeWidth="1.35"
        strokeOpacity={inverted ? "0.65" : "0.35"}
      />
    </svg>
  );
}

function ChevronRight() {
  return (
    <svg
      className="starter-chevron"
      viewBox="0 0 16 16"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M6 3.5L10.5 8L6 12.5"
        stroke="currentColor"
        strokeWidth="1.5"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function UpArrow() {
  return (
    <svg viewBox="0 0 20 20" fill="none" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
      <path
        d="M10 15.5V4.5M10 4.5L5.5 9M10 4.5L14.5 9"
        stroke="currentColor"
        strokeWidth="1.9"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

/** Auto-link bare kitebase.example/... paths and email addresses when not already markdown links or inside backticks. */
function preprocessMarkdown(text: string): string {
  // Split around inline code spans so we don't mutate code blocks/pills
  const parts = text.split(/(`[^`]*`)/g);
  return parts
    .map((part, idx) => {
      if (idx % 2 === 1) return part;
      // Convert bare kitebase.example/path (not preceded by :// or ]( or @)
      return part.replace(
        /(?<![@/\w(])(kitebase\.example(?:\/[\w\-./?%&=+]*)?)/g,
        "[$1](https://$1)",
      );
    })
    .join("");
}

function AssistantMarkdown({ text }: { text: string }) {
  const prepared = preprocessMarkdown(text);
  return (
    <ReactMarkdown
      remarkPlugins={[remarkGfm]}
      components={{
        a: ({ href, children }) => (
          <a href={href} target="_blank" rel="noreferrer">
            {children}
          </a>
        ),
      }}
    >
      {prepared}
    </ReactMarkdown>
  );
}

interface ChatSessionProps {
  boot: AgentBoot;
  initialPrompt: string | null;
  onInitialPromptConsumed: () => void;
  onNewChat: () => void;
}

function ChatSession({
  boot,
  initialPrompt,
  onInitialPromptConsumed,
  onNewChat,
}: ChatSessionProps) {
  const state = useAgentSessionState(boot.client.agent(boot.agentName), {
    tools: boot.tools,
    session: { incognito: true },
    closeOnDispose: true,
  });
  const view = useStateStore(state?.state, selectSessionView);

  const [draft, setDraft] = useState("");
  const [queuedPrompt, setQueuedPrompt] = useState<string | null>(initialPrompt);
  const scrollEndRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    if (initialPrompt) {
      setQueuedPrompt(initialPrompt);
      onInitialPromptConsumed();
    }
  }, [initialPrompt, onInitialPromptConsumed]);

  useEffect(() => {
    if (state && queuedPrompt) {
      const prompt = queuedPrompt;
      setQueuedPrompt(null);
      state.createResponse(prompt);
    }
  }, [state, queuedPrompt]);

  const messages: readonly AIMessage[] = view?.messages ?? [];
  const status = view?.status ?? { kind: "idle" as const };
  const connection = view?.connection ?? { kind: "connecting" as const };

  const lastMessage = messages[messages.length - 1];
  const anyGenerating = messages.some((m) => m.role === "assistant" && m.isGenerating);
  const busy = Boolean(queuedPrompt) || isAnswering(status) || anyGenerating;

  const hasVisibleAssistantStreaming =
    lastMessage?.role === "assistant" && lastMessage.text.trim().length > 0;
  const showThinking =
    Boolean(queuedPrompt) ||
    status.kind === "thinking" ||
    (status.kind === "streaming" && !hasVisibleAssistantStreaming);

  const hasConversation = messages.length > 0 || Boolean(queuedPrompt) || showThinking;

  const errorMessage =
    connection.kind === "failed"
      ? connection.message || "Could not connect to Kitebase Support."
      : status.kind === "error"
        ? status.message || "Something went wrong while getting a reply."
        : null;

  useEffect(() => {
    scrollEndRef.current?.scrollIntoView({ behavior: "smooth", block: "end" });
  }, [messages.length, lastMessage?.text, showThinking, errorMessage]);

  const sendMessage = (text: string) => {
    const trimmed = text.trim();
    if (!trimmed || busy) return;
    setDraft("");
    if (state) {
      state.createResponse(trimmed);
    } else {
      setQueuedPrompt(trimmed);
    }
  };

  const handleSubmit = (event: FormEvent) => {
    event.preventDefault();
    sendMessage(draft);
  };

  return (
    <div className="app-shell">
      <header className="header-bar">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge">
              <KiteMark />
            </div>
            <div className="header-titles">
              <h1 className="header-title">Kitebase Support</h1>
              <div className="header-status">
                <span className="status-dot" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>
          <button
            type="button"
            className="new-chat-btn"
            data-testid="new-chat"
            disabled={!hasConversation}
            onClick={onNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="canvas-scroll">
        {!hasConversation && !errorMessage ? (
          <div className="empty-state">
            <div className="hero-badge">
              <KiteMark />
            </div>
            <h2 className="empty-heading">How can we help?</h2>
            <p className="empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an order.
            </p>
            <div className="starter-list">
              {STARTER_PROMPTS.map((item) => (
                <button
                  key={item.eyebrow}
                  type="button"
                  className="starter-card"
                  data-testid="starter-prompt"
                  disabled={busy}
                  onClick={() => sendMessage(item.prompt)}
                >
                  <span className="starter-card-text">
                    <span className="starter-eyebrow">{item.eyebrow}</span>
                    <span className="starter-prompt">{item.prompt}</span>
                  </span>
                  <ChevronRight />
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="thread-inner">
            {messages.map((message) => {
              if (message.role === "user") {
                return (
                  <div key={message.id} className="user-row">
                    <div className="user-bubble">{message.text}</div>
                  </div>
                );
              }
              if (!message.text.trim()) {
                return null;
              }
              return (
                <div key={message.id} className="assistant-row">
                  <div className="assistant-avatar assistant-avatar--with-label">
                    <KiteMark inverted />
                  </div>
                  <div className="assistant-column">
                    <div className="sender-label">Kitebase Support</div>
                    <div
                      className="assistant-bubble"
                      data-testid={message.isGenerating ? undefined : "assistant-message"}
                    >
                      <AssistantMarkdown text={message.text} />
                    </div>
                  </div>
                </div>
              );
            })}

            {queuedPrompt && (
              <div className="user-row">
                <div className="user-bubble">{queuedPrompt}</div>
              </div>
            )}

            {showThinking && (
              <div className="thinking-row">
                <div className="assistant-avatar">
                  <KiteMark inverted />
                </div>
                <div className="thinking-pill">
                  <span className="thinking-dots" aria-hidden="true">
                    <span className="thinking-dot" />
                    <span className="thinking-dot" />
                    <span className="thinking-dot" />
                  </span>
                  <span>Thinking…</span>
                </div>
              </div>
            )}

            {errorMessage && (
              <div className="error-row">
                <div className="assistant-avatar">
                  <KiteMark inverted />
                </div>
                <div className="error-card" role="alert">
                  <span>{errorMessage}</span>
                  {state && (
                    <button
                      type="button"
                      className="retry-btn"
                      onClick={() => state.retry()}
                    >
                      Retry
                    </button>
                  )}
                </div>
              </div>
            )}
            <div ref={scrollEndRef} />
          </div>
        )}
      </main>

      <footer className="composer-dock">
        <div className="composer-inner">
          <form className="composer-form" onSubmit={handleSubmit}>
            <input
              type="text"
              className="composer-input"
              data-testid="chat-input"
              placeholder="Ask about plans, billing, or your order…"
              value={draft}
              onChange={(event) => setDraft(event.target.value)}
              aria-label="Message Kitebase Support"
            />
            <button
              type="submit"
              className="send-btn"
              data-testid="chat-send"
              disabled={!draft.trim() || busy}
              aria-label="Send message"
            >
              <UpArrow />
            </button>
          </form>
          <p className="footer-caption">
            AI support · Answers from Kitebase docs &amp; live order status
          </p>
        </div>
      </footer>
    </div>
  );
}

export function App() {
  const [boot, setBoot] = useState<AgentBoot | null>(null);
  const [bootError, setBootError] = useState<string | null>(null);
  const [chatEpoch, setChatEpoch] = useState(0);
  const [earlyDraft, setEarlyDraft] = useState("");
  const [pendingPrompt, setPendingPrompt] = useState<string | null>(null);

  const runBoot = () => {
    setBootError(null);
    bootStreamAgents()
      .then((res) => setBoot(res))
      .catch((err: unknown) => {
        setBootError(err instanceof Error ? err.message : "Could not initialize support chat.");
      });
  };

  useEffect(() => {
    runBoot();
  }, []);

  if (boot) {
    return (
      <ChatSession
        key={chatEpoch}
        boot={boot}
        initialPrompt={pendingPrompt}
        onInitialPromptConsumed={() => setPendingPrompt(null)}
        onNewChat={() => setChatEpoch((n) => n + 1)}
      />
    );
  }

  // Render full shell immediately while token/client boots (usually <50ms) so UI & testids are always present.
  const handleEarlySubmit = (event: FormEvent) => {
    event.preventDefault();
    const trimmed = earlyDraft.trim();
    if (!trimmed || pendingPrompt) return;
    setEarlyDraft("");
    setPendingPrompt(trimmed);
  };

  return (
    <div className="app-shell">
      <header className="header-bar">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge">
              <KiteMark />
            </div>
            <div className="header-titles">
              <h1 className="header-title">Kitebase Support</h1>
              <div className="header-status">
                <span className="status-dot" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>
          <button type="button" className="new-chat-btn" data-testid="new-chat" disabled>
            New chat
          </button>
        </div>
      </header>

      <main className="canvas-scroll">
        {pendingPrompt ? (
          <div className="thread-inner">
            <div className="user-row">
              <div className="user-bubble">{pendingPrompt}</div>
            </div>
            <div className="thinking-row">
              <div className="assistant-avatar">
                <KiteMark inverted />
              </div>
              <div className="thinking-pill">
                <span className="thinking-dots" aria-hidden="true">
                  <span className="thinking-dot" />
                  <span className="thinking-dot" />
                  <span className="thinking-dot" />
                </span>
                <span>Thinking…</span>
              </div>
            </div>
          </div>
        ) : bootError ? (
          <div className="thread-inner">
            <div className="error-row">
              <div className="assistant-avatar">
                <KiteMark inverted />
              </div>
              <div className="error-card" role="alert">
                <span>{bootError}</span>
                <button type="button" className="retry-btn" onClick={runBoot}>
                  Retry
                </button>
              </div>
            </div>
          </div>
        ) : (
          <div className="empty-state">
            <div className="hero-badge">
              <KiteMark />
            </div>
            <h2 className="empty-heading">How can we help?</h2>
            <p className="empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an order.
            </p>
            <div className="starter-list">
              {STARTER_PROMPTS.map((item) => (
                <button
                  key={item.eyebrow}
                  type="button"
                  className="starter-card"
                  data-testid="starter-prompt"
                  onClick={() => setPendingPrompt(item.prompt)}
                >
                  <span className="starter-card-text">
                    <span className="starter-eyebrow">{item.eyebrow}</span>
                    <span className="starter-prompt">{item.prompt}</span>
                  </span>
                  <ChevronRight />
                </button>
              ))}
            </div>
          </div>
        )}
      </main>

      <footer className="composer-dock">
        <div className="composer-inner">
          <form className="composer-form" onSubmit={handleEarlySubmit}>
            <input
              type="text"
              className="composer-input"
              data-testid="chat-input"
              placeholder="Ask about plans, billing, or your order…"
              value={earlyDraft}
              onChange={(event) => setEarlyDraft(event.target.value)}
              aria-label="Message Kitebase Support"
            />
            <button
              type="submit"
              className="send-btn"
              data-testid="chat-send"
              disabled={!earlyDraft.trim() || Boolean(pendingPrompt)}
              aria-label="Send message"
            >
              <UpArrow />
            </button>
          </form>
          <p className="footer-caption">
            AI support · Answers from Kitebase docs &amp; live order status
          </p>
        </div>
      </footer>
    </div>
  );
}
