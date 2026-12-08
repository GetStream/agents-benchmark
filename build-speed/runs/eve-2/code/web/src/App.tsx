import React, { useEffect, useRef, useState } from "react";
import { MarkdownMessage } from "./markdown";

declare global {
  interface Window {
    __BACKEND_URL__?: string;
  }
}

interface ChatMessage {
  id: string;
  role: "user" | "assistant";
  content: string;
}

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
];

function createSessionId(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return `sess-${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
}

function getBackendUrl(): string {
  const configured = window.__BACKEND_URL__ || import.meta.env.VITE_BACKEND_URL || "http://localhost:8080";
  return configured.replace(/\/+$/, "");
}

function KiteMark({ inverted = false }: { inverted?: boolean }) {
  const fill = inverted ? "#1F4E5F" : "#FFFFFF";
  const stroke = inverted ? "#E9F1F4" : "#1F4E5F";
  const strokeOpacity = inverted ? "0.65" : "0.35";

  return (
    <svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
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

function ChevronRightIcon() {
  return (
    <svg width="16" height="16" viewBox="0 0 16 16" fill="none" aria-hidden="true">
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

function ArrowUpIcon() {
  return (
    <svg width="18" height="18" viewBox="0 0 20 20" fill="none" aria-hidden="true">
      <path
        d="M10 15.5V4.5M10 4.5L5.5 9M10 4.5L14.5 9"
        stroke="currentColor"
        strokeWidth="2"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

export default function App() {
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [draft, setDraft] = useState("");
  const [isLoading, setIsLoading] = useState(false);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [lastPrompt, setLastPrompt] = useState<string | null>(null);

  const sessionIdRef = useRef<string>(createSessionId());
  const requestCounterRef = useRef(0);
  const bottomRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    bottomRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, isLoading, errorMessage]);

  async function sendMessage(text: string, isRetry = false) {
    const trimmed = text.trim();
    if (!trimmed || isLoading) return;

    const reqId = ++requestCounterRef.current;
    setErrorMessage(null);
    setLastPrompt(trimmed);
    setIsLoading(true);

    if (!isRetry) {
      setDraft("");
      setMessages((prev) => [
        ...prev,
        {
          id: `u-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
          role: "user",
          content: trimmed,
        },
      ]);
    }

    try {
      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Session-Id": sessionIdRef.current,
        },
        body: JSON.stringify({ message: trimmed }),
      });

      if (reqId !== requestCounterRef.current) return;

      if (!response.ok) {
        let detail = `Request failed (${response.status})`;
        try {
          const data = await response.json();
          if (data?.error) detail = String(data.error);
        } catch {
          // ignore json parse error
        }
        throw new Error(detail);
      }

      const data = (await response.json()) as { reply?: string };
      if (reqId !== requestCounterRef.current) return;

      const replyText = typeof data.reply === "string" ? data.reply : "";
      setMessages((prev) => [
        ...prev,
        {
          id: `a-${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
          role: "assistant",
          content: replyText,
        },
      ]);
    } catch (err) {
      if (reqId !== requestCounterRef.current) return;
      const msg =
        err instanceof Error && err.message
          ? err.message
          : "Unable to reach Kitebase Support right now.";
      setErrorMessage(msg);
    } finally {
      if (reqId === requestCounterRef.current) {
        setIsLoading(false);
        inputRef.current?.focus();
      }
    }
  }

  function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    void sendMessage(draft);
  }

  function handleNewChat() {
    requestCounterRef.current++;
    sessionIdRef.current = createSessionId();
    setMessages([]);
    setDraft("");
    setIsLoading(false);
    setErrorMessage(null);
    setLastPrompt(null);
    inputRef.current?.focus();
  }

  const canSend = draft.trim().length > 0 && !isLoading;
  const isThreadEmpty = messages.length === 0 && !isLoading && !errorMessage;

  return (
    <div className="app-shell">
      <header className="header">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge">
              <KiteMark />
            </div>
            <div className="header-text">
              <h1 className="header-title">Kitebase Support</h1>
              <div className="header-status">
                <span className="status-dot" aria-hidden="true" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>

          <button
            type="button"
            className="new-chat-btn"
            data-testid="new-chat"
            onClick={handleNewChat}
            disabled={isThreadEmpty}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="canvas">
        {isThreadEmpty ? (
          <section className="empty-state" aria-label="Welcome">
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
                  onClick={() => void sendMessage(item.prompt)}
                >
                  <div className="starter-card-copy">
                    <span className="starter-eyebrow">{item.eyebrow}</span>
                    <span className="starter-prompt">{item.prompt}</span>
                  </div>
                  <span className="starter-chevron">
                    <ChevronRightIcon />
                  </span>
                </button>
              ))}
            </div>
          </section>
        ) : (
          <div className="thread">
            {messages.map((msg) =>
              msg.role === "user" ? (
                <div key={msg.id} className="user-row">
                  <div className="user-bubble">{msg.content}</div>
                </div>
              ) : (
                <div key={msg.id} className="assistant-row">
                  <div className="assistant-avatar assistant-avatar--below-label">
                    <KiteMark inverted />
                  </div>
                  <div className="assistant-content">
                    <div className="sender-label">Kitebase Support</div>
                    <div className="assistant-bubble" data-testid="assistant-message">
                      <MarkdownMessage text={msg.content} />
                    </div>
                  </div>
                </div>
              ),
            )}

            {isLoading && (
              <div className="thinking-row" aria-live="polite">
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
              <div className="assistant-row">
                <div className="assistant-avatar">
                  <KiteMark inverted />
                </div>
                <div className="assistant-content">
                  <div className="error-card" role="alert">
                    <span>{errorMessage}</span>
                    {lastPrompt && (
                      <button
                        type="button"
                        className="retry-btn"
                        onClick={() => void sendMessage(lastPrompt, true)}
                      >
                        Retry
                      </button>
                    )}
                  </div>
                </div>
              </div>
            )}

            <div ref={bottomRef} />
          </div>
        )}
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
              <ArrowUpIcon />
            </button>
          </form>
          <p className="composer-caption">
            AI support · Answers from Kitebase docs &amp; live order status
          </p>
        </div>
      </footer>
    </div>
  );
}
