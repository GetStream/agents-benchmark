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

function getBackendUrl(): string {
  const configured = window.__BACKEND_URL__;
  if (configured && configured.trim() !== "") {
    return configured.replace(/\/+$/, "");
  }
  return "http://localhost:8080";
}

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
        strokeOpacity={inverted ? 0.65 : 0.35}
      />
    </svg>
  );
}

function ChevronRight() {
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

function UpArrowIcon() {
  return (
    <svg width="17" height="17" viewBox="0 0 18 18" fill="none" aria-hidden="true">
      <path
        d="M9 14V4M9 4L4.75 8.25M9 4L13.25 8.25"
        stroke="currentColor"
        strokeWidth="1.9"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

export default function App() {
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [draft, setDraft] = useState("");
  const [isThinking, setIsThinking] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [lastPrompt, setLastPrompt] = useState<string | null>(null);
  const sessionIdRef = useRef<string | null>(null);
  const conversationEpochRef = useRef<number>(0);
  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, isThinking, errorMsg]);

  const sendMessage = async (text: string, isRetry = false) => {
    const trimmed = text.trim();
    if (!trimmed || isThinking) return;

    const epoch = conversationEpochRef.current;
    setErrorMsg(null);
    setLastPrompt(trimmed);

    if (!isRetry) {
      setDraft("");
      setMessages((prev) => [
        ...prev,
        { id: `user-${Date.now()}-${Math.random()}`, role: "user", content: trimmed },
      ]);
    }

    setIsThinking(true);

    try {
      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          message: trimmed,
          session_id: sessionIdRef.current ?? "new",
        }),
      });

      if (!response.ok) {
        throw new Error(`Request failed (${response.status})`);
      }

      const data = (await response.json()) as { reply?: string; session_id?: string };
      if (epoch !== conversationEpochRef.current) {
        return;
      }

      if (data.session_id) {
        sessionIdRef.current = data.session_id;
      }

      const reply = (data.reply || "").trim();
      if (!reply) {
        throw new Error("Empty response from support agent");
      }

      setMessages((prev) => [
        ...prev,
        { id: `assistant-${Date.now()}-${Math.random()}`, role: "assistant", content: reply },
      ]);
      setLastPrompt(null);
    } catch {
      if (epoch !== conversationEpochRef.current) {
        return;
      }
      setErrorMsg("Something went wrong reaching Kitebase Support. Please try again.");
    } finally {
      if (epoch === conversationEpochRef.current) {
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
    const oldSessionId = sessionIdRef.current;
    conversationEpochRef.current += 1;
    sessionIdRef.current = null;
    setMessages([]);
    setDraft("");
    setIsThinking(false);
    setErrorMsg(null);
    setLastPrompt(null);
    inputRef.current?.focus();

    if (oldSessionId) {
      void fetch(`${getBackendUrl()}/sessions/${encodeURIComponent(oldSessionId)}`, {
        method: "DELETE",
      }).catch(() => {});
    }
  };

  const canSend = draft.trim().length > 0 && !isThinking;
  const hasMessages = messages.length > 0 || isThinking || errorMsg !== null;

  return (
    <div className="app-shell">
      <header className="header-bar">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge">
              <KiteMark />
            </div>
            <div className="header-meta">
              <div className="header-title">Kitebase Support</div>
              <div className="header-status">
                <span className="online-dot" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>
          <button
            type="button"
            className="new-chat-btn"
            data-testid="new-chat"
            disabled={!hasMessages}
            onClick={handleNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="canvas-scroll">
        {!hasMessages ? (
          <div className="empty-state">
            <div className="hero-badge">
              <KiteMark />
            </div>
            <h1 className="empty-heading">How can we help?</h1>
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
                  <span className="starter-text">
                    <span className="starter-eyebrow">{item.eyebrow}</span>
                    <span className="starter-prompt">{item.prompt}</span>
                  </span>
                  <span className="starter-chevron">
                    <ChevronRight />
                  </span>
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
                  <div className="assistant-sender">Kitebase Support</div>
                  <div className="assistant-content-row">
                    <div className="assistant-avatar">
                      <KiteMark inverted />
                    </div>
                    <div className="assistant-bubble" data-testid="assistant-message">
                      <MarkdownMessage content={msg.content} />
                    </div>
                  </div>
                </div>
              ),
            )}

            {isThinking && (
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
                  <span className="thinking-label">Thinking…</span>
                </div>
              </div>
            )}

            {errorMsg && (
              <div className="error-card" role="alert">
                <span>{errorMsg}</span>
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
            )}

            <div ref={threadEndRef} />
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
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              disabled={isThinking}
              autoComplete="off"
            />
            <button
              type="submit"
              className="send-btn"
              data-testid="chat-send"
              disabled={!canSend}
              aria-label="Send message"
            >
              <UpArrowIcon />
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
