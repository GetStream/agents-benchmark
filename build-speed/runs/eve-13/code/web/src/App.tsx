import React, { useEffect, useRef, useState } from "react";
import { MarkdownText } from "./MarkdownText";

declare global {
  interface Window {
    __KITEBASE_CONFIG__?: {
      backendUrl?: string;
    };
  }
}

interface ChatMessage {
  id: string;
  role: "user" | "assistant";
  content: string;
}

const STARTERS = [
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

function getBackendUrl(): string {
  const configured = window.__KITEBASE_CONFIG__?.backendUrl;
  if (configured) return configured.replace(/\/+$/, "");
  return "http://localhost:8080";
}

function BrandKite({ inverted = false }: { inverted?: boolean }) {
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

function ArrowUpIcon() {
  return (
    <svg
      width="17"
      height="17"
      viewBox="0 0 16 16"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M8 12.5V3.5M8 3.5L4 7.5M8 3.5L12 7.5"
        stroke="currentColor"
        strokeWidth="1.8"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

export default function App() {
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [input, setInput] = useState("");
  const [isLoading, setIsLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [lastFailedPrompt, setLastFailedPrompt] = useState<string | null>(null);

  const sessionIdRef = useRef<string | null>(null);
  const activeRunIdRef = useRef(0);
  const bottomRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    bottomRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, isLoading, error]);

  async function sendPrompt(rawText: string, appendUserMessage = true) {
    const trimmed = rawText.trim();
    if (!trimmed || isLoading) return;

    const runId = ++activeRunIdRef.current;
    setError(null);
    setLastFailedPrompt(null);
    if (appendUserMessage) {
      setMessages((prev) => [
        ...prev,
        { id: `u-${Date.now()}-${Math.random()}`, role: "user", content: trimmed },
      ]);
      setInput("");
    }
    setIsLoading(true);

    try {
      const headers: Record<string, string> = {
        "Content-Type": "application/json",
        "X-Keep-Session": "1",
      };
      if (sessionIdRef.current) {
        headers["X-Session-Id"] = sessionIdRef.current;
      }

      const resp = await fetch(`${getBackendUrl()}/chat`, {
        method: "POST",
        headers,
        body: JSON.stringify({ message: trimmed }),
      });

      if (activeRunIdRef.current !== runId) return;

      if (!resp.ok) {
        throw new Error(`Support service returned ${resp.status}`);
      }

      const returnedSessionId = resp.headers.get("X-Session-Id");
      if (returnedSessionId) {
        sessionIdRef.current = returnedSessionId;
      }

      const data = (await resp.json()) as { reply?: string };
      const reply = (data.reply || "").trim();
      if (!reply) {
        throw new Error("Empty response from support agent");
      }

      setMessages((prev) => [
        ...prev,
        { id: `a-${Date.now()}-${Math.random()}`, role: "assistant", content: reply },
      ]);
    } catch {
      if (activeRunIdRef.current !== runId) return;
      setError("We couldn't reach Kitebase Support. Please try again.");
      setLastFailedPrompt(trimmed);
    } finally {
      if (activeRunIdRef.current === runId) {
        setIsLoading(false);
      }
    }
  }

  function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    void sendPrompt(input, true);
  }

  function handleNewChat() {
    activeRunIdRef.current++;
    sessionIdRef.current = null;
    setMessages([]);
    setInput("");
    setIsLoading(false);
    setError(null);
    setLastFailedPrompt(null);
    inputRef.current?.focus();
  }

  function handleRetry() {
    if (!lastFailedPrompt) return;
    void sendPrompt(lastFailedPrompt, false);
  }

  const canSend = input.trim().length > 0 && !isLoading;
  const isThreadEmpty = messages.length === 0 && !isLoading && !error;

  return (
    <div className="app-shell">
      <header className="header">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge">
              <BrandKite />
            </div>
            <div className="header-text">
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
            disabled={isThreadEmpty}
            onClick={handleNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="canvas-scroll">
        {isThreadEmpty ? (
          <div className="empty-state">
            <div className="hero-badge">
              <BrandKite />
            </div>
            <h2 className="empty-heading">How can we help?</h2>
            <p className="empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an order.
            </p>
            <div className="starter-list">
              {STARTERS.map((starter) => (
                <button
                  key={starter.eyebrow}
                  type="button"
                  className="starter-card"
                  data-testid="starter-prompt"
                  onClick={() => void sendPrompt(starter.prompt, true)}
                >
                  <span className="starter-card-content">
                    <span className="starter-eyebrow">{starter.eyebrow}</span>
                    <span className="starter-prompt">{starter.prompt}</span>
                  </span>
                  <ChevronRight />
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="thread">
            {messages.map((msg) =>
              msg.role === "user" ? (
                <div key={msg.id} className="user-row">
                  <div className="user-bubble">{msg.content}</div>
                </div>
              ) : (
                <div key={msg.id} className="assistant-row">
                  <div className="sender-label">Kitebase Support</div>
                  <div className="assistant-body-row">
                    <div className="assistant-avatar">
                      <BrandKite inverted />
                    </div>
                    <div className="assistant-bubble" data-testid="assistant-message">
                      <MarkdownText content={msg.content} />
                    </div>
                  </div>
                </div>
              ),
            )}

            {isLoading && (
              <div className="thinking-row" aria-live="polite">
                <div className="assistant-avatar">
                  <BrandKite inverted />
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

            {error && (
              <div className="error-row" role="alert">
                <div className="assistant-avatar">
                  <BrandKite inverted />
                </div>
                <div className="error-card">
                  <span>{error}</span>
                  {lastFailedPrompt && (
                    <button type="button" className="retry-btn" onClick={handleRetry}>
                      Retry
                    </button>
                  )}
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
              placeholder="Ask about plans, billing, or your order…"
              value={input}
              onChange={(e) => setInput(e.target.value)}
              aria-label="Message Kitebase Support"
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
          <div className="composer-footer">
            AI support · Answers from Kitebase docs &amp; live order status
          </div>
        </div>
      </footer>
    </div>
  );
}
