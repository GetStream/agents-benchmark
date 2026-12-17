import React, { useEffect, useRef, useState } from "react";
import { Markdown } from "./Markdown";

interface Message {
  id: string;
  role: "user" | "assistant";
  text: string;
}

const STARTER_PROMPTS = [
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

function makeId(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return `${Date.now()}-${Math.random().toString(36).slice(2)}`;
}

function KiteMark({ inverted = false, size = 20 }: { inverted?: boolean; size?: number }) {
  const fill = inverted ? "#1F4E5F" : "#FFFFFF";
  const stroke = inverted ? "#E9F1F4" : "#1F4E5F";
  const strokeOpacity = inverted ? 0.65 : 0.35;

  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path d="M12 2.5L20 10.5L12 21.5L4 10.5L12 2.5Z" fill={fill} />
      <path
        d="M12 2.5V21.5M4 10.5H20"
        stroke={stroke}
        strokeWidth="1.35"
        strokeOpacity={strokeOpacity}
      />
    </svg>
  );
}

function ChevronRight() {
  return (
    <svg
      width="15"
      height="15"
      viewBox="0 0 16 16"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
      className="starter-chevron"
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
    <svg
      width="17"
      height="17"
      viewBox="0 0 18 18"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M9 14V4M9 4L4.75 8.25M9 4L13.25 8.25"
        stroke="#FFFFFF"
        strokeWidth="1.8"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

export default function App() {
  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState("");
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [lastPrompt, setLastPrompt] = useState<string | null>(null);
  const [conversationId, setConversationId] = useState<string>(() => makeId());

  const bottomRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const activeConversationRef = useRef<string>(conversationId);

  useEffect(() => {
    activeConversationRef.current = conversationId;
  }, [conversationId]);

  useEffect(() => {
    bottomRef.current?.scrollIntoView({ behavior: "smooth", block: "end" });
  }, [messages, loading, error]);

  async function sendPrompt(text: string, isRetry = false) {
    const trimmed = text.trim();
    if (!trimmed || loading) return;

    const currentConv = activeConversationRef.current;
    setError(null);
    setLastPrompt(trimmed);

    if (!isRetry) {
      setMessages((prev) => [
        ...prev,
        { id: makeId(), role: "user", text: trimmed },
      ]);
      setDraft("");
    }

    setLoading(true);

    try {
      const response = await fetch("/api/chat", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          message: trimmed,
          conversation_id: currentConv,
        }),
      });

      if (!response.ok) {
        throw new Error(`Request failed (${response.status})`);
      }

      const data = (await response.json()) as { reply?: string };
      if (activeConversationRef.current !== currentConv) {
        return;
      }

      const replyText = (data.reply || "").trim();
      if (!replyText) {
        throw new Error("Empty response from support agent");
      }

      setMessages((prev) => [
        ...prev,
        { id: makeId(), role: "assistant", text: replyText },
      ]);
      setLastPrompt(null);
    } catch {
      if (activeConversationRef.current === currentConv) {
        setError("We couldn't reach Kitebase Support right now. Please try again.");
      }
    } finally {
      if (activeConversationRef.current === currentConv) {
        setLoading(false);
      }
    }
  }

  function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    void sendPrompt(draft);
  }

  function handleNewChat() {
    if (messages.length === 0 && !error) return;
    const nextId = makeId();
    activeConversationRef.current = nextId;
    setConversationId(nextId);
    setMessages([]);
    setDraft("");
    setLoading(false);
    setError(null);
    setLastPrompt(null);
    inputRef.current?.focus();
  }

  const canSend = draft.trim().length > 0 && !loading;
  const isEmpty = messages.length === 0 && !loading && !error;

  return (
    <div className="app-shell">
      <header className="app-header">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge">
              <KiteMark size={19} />
            </div>
            <div className="brand-copy">
              <h1 className="brand-title">Kitebase Support</h1>
              <div className="brand-status">
                <span className="status-dot" aria-hidden="true" />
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

      <main className="app-main">
        {isEmpty ? (
          <section className="empty-state" aria-label="Welcome">
            <div className="empty-content">
              <div className="hero-badge">
                <KiteMark size={28} />
              </div>
              <h2 className="empty-heading">How can we help?</h2>
              <p className="empty-subtitle">
                Ask about Kitebase plans, billing, your Scribe tablet, or check an order.
              </p>

              <div className="starter-list">
                {STARTER_PROMPTS.map((item) => (
                  <button
                    key={item.category}
                    type="button"
                    className="starter-card"
                    data-testid="starter-prompt"
                    onClick={() => void sendPrompt(item.prompt)}
                  >
                    <div className="starter-copy">
                      <span className="starter-eyebrow">{item.category}</span>
                      <span className="starter-text">{item.prompt}</span>
                    </div>
                    <ChevronRight />
                  </button>
                ))}
              </div>
            </div>
          </section>
        ) : (
          <div className="thread-container">
            <div className="thread-list">
              {messages.map((msg) =>
                msg.role === "user" ? (
                  <div key={msg.id} className="message-row user-row">
                    <div className="user-bubble">{msg.text}</div>
                  </div>
                ) : (
                  <div key={msg.id} className="message-row assistant-row">
                    <div className="assistant-avatar" aria-hidden="true">
                      <KiteMark inverted size={14} />
                    </div>
                    <div className="assistant-column">
                      <div className="sender-label">Kitebase Support</div>
                      <div
                        className="assistant-bubble"
                        data-testid="assistant-message"
                      >
                        <Markdown content={msg.text} />
                      </div>
                    </div>
                  </div>
                ),
              )}

              {loading && (
                <div className="message-row thinking-row" aria-live="polite">
                  <div className="assistant-avatar thinking-avatar" aria-hidden="true">
                    <KiteMark inverted size={14} />
                  </div>
                  <div className="thinking-pill">
                    <span className="thinking-dots" aria-hidden="true">
                      <span className="dot" />
                      <span className="dot" />
                      <span className="dot" />
                    </span>
                    <span className="thinking-text">Thinking…</span>
                  </div>
                </div>
              )}

              {error && (
                <div className="message-row error-row" role="alert">
                  <div className="error-card">
                    <span className="error-message">{error}</span>
                    {lastPrompt && (
                      <button
                        type="button"
                        className="retry-btn"
                        onClick={() => void sendPrompt(lastPrompt, true)}
                      >
                        Retry
                      </button>
                    )}
                  </div>
                </div>
              )}

              <div ref={bottomRef} />
            </div>
          </div>
        )}
      </main>

      <footer className="composer-dock">
        <div className="composer-inner">
          <form className="composer-form" onSubmit={handleSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="composer-input"
              data-testid="chat-input"
              placeholder="Ask about plans, billing, or your order…"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              disabled={loading}
              autoComplete="off"
              aria-label="Message Kitebase Support"
            />
            <button
              type="submit"
              className="send-btn"
              data-testid="chat-send"
              disabled={!canSend}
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
