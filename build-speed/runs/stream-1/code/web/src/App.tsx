import React, { useEffect, useRef, useState } from "react";
import { MarkdownText } from "./MarkdownText";

declare global {
  interface Window {
    __BACKEND_URL__?: string;
  }
}

interface Message {
  id: string;
  role: "user" | "assistant";
  text: string;
}

interface StarterPrompt {
  category: string;
  prompt: string;
}

const STARTER_PROMPTS: StarterPrompt[] = [
  {
    category: "PLANS & BILLING",
    prompt: "Compare Kitebase Free, Team, and Business plans",
  },
  {
    category: "KITEBASE SCRIBE",
    prompt: "What comes in the box with the Kitebase Scribe?",
  },
  {
    category: "ORDER TRACKING",
    prompt: "How do I track my Scribe order?",
  },
];

function getBackendUrl(): string {
  const runtimeUrl =
    typeof window !== "undefined" ? window.__BACKEND_URL__ : undefined;
  return (runtimeUrl || "http://localhost:8080").replace(/\/+$/, "");
}

function makeSessionId(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return `web-${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
}

const KiteMark: React.FC<{ inverted?: boolean; size?: number }> = ({
  inverted = false,
  size = 20,
}) => (
  <svg
    width={size}
    height={size}
    viewBox="0 0 24 24"
    fill="none"
    xmlns="http://www.w3.org/2000/svg"
    aria-hidden="true"
  >
    <path
      d="M12 2.5L20 10.5L12 21.5L4 10.5L12 2.5Z"
      fill={inverted ? "#1F4E5F" : "#FFFFFF"}
    />
    <path
      d="M12 2.5V21.5M4 10.5H20"
      stroke={inverted ? "#E9F1F4" : "#1F4E5F"}
      strokeWidth="1.35"
      strokeOpacity={inverted ? 0.65 : 0.35}
    />
  </svg>
);

const ChevronRight: React.FC = () => (
  <svg
    width="15"
    height="15"
    viewBox="0 0 24 24"
    fill="none"
    stroke="currentColor"
    strokeWidth="2"
    strokeLinecap="round"
    strokeLinejoin="round"
    aria-hidden="true"
  >
    <path d="M9 18l6-6-6-6" />
  </svg>
);

const ArrowUp: React.FC = () => (
  <svg
    width="17"
    height="17"
    viewBox="0 0 24 24"
    fill="none"
    stroke="currentColor"
    strokeWidth="2.4"
    strokeLinecap="round"
    strokeLinejoin="round"
    aria-hidden="true"
  >
    <path d="M12 19V5" />
    <path d="M5 12l7-7 7 7" />
  </svg>
);

export default function App() {
  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState("");
  const [isThinking, setIsThinking] = useState(false);
  const [errorState, setErrorState] = useState<{
    message: string;
    lastPrompt: string;
  } | null>(null);
  const [sessionId, setSessionId] = useState<string>(() => makeSessionId());

  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const activeRequestRef = useRef(0);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, isThinking, errorState]);

  const sendMessage = async (rawText: string, isRetry = false) => {
    const trimmed = rawText.trim();
    if (!trimmed || isThinking) return;

    const reqId = ++activeRequestRef.current;
    setErrorState(null);
    if (!isRetry) {
      setMessages((prev) => [
        ...prev,
        { id: `u-${Date.now()}-${Math.random()}`, role: "user", text: trimmed },
      ]);
      setDraft("");
    }
    setIsThinking(true);

    try {
      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          message: trimmed,
          session_id: sessionId,
        }),
      });

      if (!response.ok) {
        let detail = `Request failed (${response.status})`;
        try {
          const data = await response.json();
          if (data?.error) detail = data.error;
        } catch {
          // ignore parse failure
        }
        throw new Error(detail);
      }

      const data = (await response.json()) as { reply?: string };
      const replyText = (data.reply || "").trim();
      if (!replyText) {
        throw new Error("Received an empty response from Kitebase Support.");
      }

      if (activeRequestRef.current !== reqId) return;

      setMessages((prev) => [
        ...prev,
        {
          id: `a-${Date.now()}-${Math.random()}`,
          role: "assistant",
          text: replyText,
        },
      ]);
    } catch (err) {
      if (activeRequestRef.current !== reqId) return;
      const msg =
        err instanceof Error && err.message
          ? err.message
          : "Something went wrong while reaching Kitebase Support.";
      setErrorState({
        message: msg,
        lastPrompt: trimmed,
      });
    } finally {
      if (activeRequestRef.current === reqId) {
        setIsThinking(false);
        inputRef.current?.focus();
      }
    }
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    void sendMessage(draft);
  };

  const handleNewChat = () => {
    const previousSessionId = sessionId;
    activeRequestRef.current++;
    setMessages([]);
    setDraft("");
    setIsThinking(false);
    setErrorState(null);
    setSessionId(makeSessionId());
    inputRef.current?.focus();

    void fetch(`${getBackendUrl()}/chat/${encodeURIComponent(previousSessionId)}`, {
      method: "DELETE",
    }).catch(() => {});
  };

  const isEmpty = messages.length === 0 && !isThinking && !errorState;
  const canSend = draft.trim().length > 0 && !isThinking;

  return (
    <div className="app-shell">
      <header className="header-bar">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge-sm">
              <KiteMark size={19} />
            </div>
            <div className="header-title-group">
              <div className="header-title">Kitebase Support</div>
              <div className="header-status">
                <span className="online-dot" aria-hidden="true" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>

          <button
            type="button"
            className="new-chat-btn"
            data-testid="new-chat"
            disabled={isEmpty}
            onClick={handleNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="canvas-scroll">
        <div className="canvas-inner">
          {isEmpty ? (
            <section className="empty-state">
              <div className="hero-badge">
                <KiteMark size={28} />
              </div>
              <h1 className="empty-heading">How can we help?</h1>
              <p className="empty-subtitle">
                Ask about Kitebase plans, billing, your Scribe tablet, or check
                an order.
              </p>

              <div className="starter-list">
                {STARTER_PROMPTS.map((item) => (
                  <button
                    key={item.category}
                    type="button"
                    className="starter-card"
                    data-testid="starter-prompt"
                    onClick={() => void sendMessage(item.prompt)}
                  >
                    <span className="starter-text">
                      <span className="starter-eyebrow">{item.category}</span>
                      <span className="starter-prompt">{item.prompt}</span>
                    </span>
                    <span className="starter-chevron">
                      <ChevronRight />
                    </span>
                  </button>
                ))}
              </div>
            </section>
          ) : (
            <section className="thread" aria-live="polite">
              {messages.map((msg) =>
                msg.role === "user" ? (
                  <div key={msg.id} className="user-row">
                    <div className="user-bubble">{msg.text}</div>
                  </div>
                ) : (
                  <div key={msg.id} className="assistant-row">
                    <div className="assistant-avatar">
                      <KiteMark inverted size={14} />
                    </div>
                    <div className="assistant-body">
                      <div className="sender-label">Kitebase Support</div>
                      <div
                        className="assistant-bubble"
                        data-testid="assistant-message"
                      >
                        <MarkdownText text={msg.text} />
                      </div>
                    </div>
                  </div>
                ),
              )}

              {isThinking && (
                <div className="thinking-row">
                  <div className="assistant-avatar assistant-avatar-inline">
                    <KiteMark inverted size={14} />
                  </div>
                  <div className="thinking-pill" role="status">
                    <span className="thinking-dots" aria-hidden="true">
                      <span className="dot" />
                      <span className="dot" />
                      <span className="dot" />
                    </span>
                    <span>Thinking…</span>
                  </div>
                </div>
              )}

              {errorState && (
                <div className="error-row" role="alert">
                  <div className="error-card">
                    <div className="error-text">
                      Could not get a reply: {errorState.message}
                    </div>
                    <button
                      type="button"
                      className="retry-btn"
                      onClick={() => void sendMessage(errorState.lastPrompt, true)}
                    >
                      Retry
                    </button>
                  </div>
                </div>
              )}

              <div ref={threadEndRef} />
            </section>
          )}
        </div>
      </main>

      <footer className="composer-dock">
        <div className="composer-inner">
          <form className="composer-box" onSubmit={handleSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="composer-input"
              data-testid="chat-input"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              placeholder="Ask about plans, billing, or your order…"
              aria-label="Message Kitebase Support"
              autoComplete="off"
            />
            <button
              type="submit"
              className="send-btn"
              data-testid="chat-send"
              disabled={!canSend}
              aria-label="Send message"
            >
              <ArrowUp />
            </button>
          </form>
          <div className="footer-caption">
            AI support · Answers from Kitebase docs &amp; live order status
          </div>
        </div>
      </footer>
    </div>
  );
}
