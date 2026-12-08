import React, { useEffect, useRef, useState } from "react";
import { KiteMark } from "./components/KiteMark";
import { MarkdownMessage } from "./components/MarkdownMessage";

declare global {
  interface Window {
    __KITEBASE_CONFIG__?: {
      backendUrl?: string;
    };
  }
}

interface Message {
  id: string;
  role: "user" | "assistant";
  content: string;
}

interface StarterPrompt {
  eyebrow: string;
  prompt: string;
}

const STARTER_PROMPTS: StarterPrompt[] = [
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
  const fromWindow = window.__KITEBASE_CONFIG__?.backendUrl;
  if (fromWindow) {
    return fromWindow.replace(/\/+$/, "");
  }
  const fromEnv = import.meta.env.VITE_BACKEND_URL as string | undefined;
  if (fromEnv) {
    return fromEnv.replace(/\/+$/, "");
  }
  return "http://localhost:8080";
}

export default function App() {
  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState("");
  const [isSending, setIsSending] = useState(false);
  const [errorInfo, setErrorInfo] = useState<{ message: string; lastPrompt: string } | null>(null);

  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const abortControllerRef = useRef<AbortController | null>(null);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, isSending, errorInfo]);

  const sendMessage = async (rawText: string, isRetry = false) => {
    const text = rawText.trim();
    if (!text || isSending) return;

    const priorHistory = messages.map((m) => ({
      role: m.role,
      content: m.content,
    }));

    if (!isRetry) {
      const userMsg: Message = {
        id: `u-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
        role: "user",
        content: text,
      };
      setMessages((prev) => [...prev, userMsg]);
      setDraft("");
    }

    setErrorInfo(null);
    setIsSending(true);

    const controller = new AbortController();
    abortControllerRef.current = controller;

    try {
      const historyToSend = isRetry
        ? priorHistory.slice(0, -1)
        : priorHistory;

      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: text,
          history: historyToSend.length > 0 ? historyToSend : undefined,
        }),
        signal: controller.signal,
      });

      if (!response.ok) {
        throw new Error(`Request failed with status ${response.status}`);
      }

      const data = (await response.json()) as { reply?: string };
      if (!data.reply || typeof data.reply !== "string") {
        throw new Error("Received an empty reply from support.");
      }

      const assistantMsg: Message = {
        id: `a-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
        role: "assistant",
        content: data.reply,
      };
      setMessages((prev) => [...prev, assistantMsg]);
    } catch (err) {
      if ((err as Error).name === "AbortError") {
        return;
      }
      setErrorInfo({
        message: "We couldn't reach Kitebase Support right now. Please try again.",
        lastPrompt: text,
      });
    } finally {
      if (abortControllerRef.current === controller) {
        abortControllerRef.current = null;
      }
      setIsSending(false);
    }
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    void sendMessage(draft);
  };

  const handleNewChat = () => {
    if (abortControllerRef.current) {
      abortControllerRef.current.abort();
      abortControllerRef.current = null;
    }
    setMessages([]);
    setDraft("");
    setIsSending(false);
    setErrorInfo(null);
    inputRef.current?.focus();
  };

  const isEmpty = messages.length === 0 && !isSending && !errorInfo;
  const canSend = draft.trim().length > 0 && !isSending;

  return (
    <div className="app-shell">
      <header className="app-header">
        <div className="header-inner">
          <div className="brand-group">
            <div className="brand-badge">
              <KiteMark size={19} />
            </div>
            <div className="brand-text">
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

      <main className="chat-canvas">
        {isEmpty ? (
          <div className="empty-state">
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
                  key={item.eyebrow}
                  type="button"
                  className="starter-card"
                  data-testid="starter-prompt"
                  onClick={() => void sendMessage(item.prompt)}
                >
                  <div className="starter-card-text">
                    <span className="starter-eyebrow">{item.eyebrow}</span>
                    <span className="starter-prompt">{item.prompt}</span>
                  </div>
                  <svg
                    className="starter-chevron"
                    width="15"
                    height="15"
                    viewBox="0 0 16 16"
                    fill="none"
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
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="thread-inner">
            {messages.map((msg) =>
              msg.role === "user" ? (
                <div key={msg.id} className="user-row">
                  <div className="user-bubble">{msg.content}</div>
                </div>
              ) : (
                <div key={msg.id} className="assistant-group">
                  <div className="assistant-sender">Kitebase Support</div>
                  <div className="assistant-row">
                    <div className="assistant-avatar" aria-hidden="true">
                      <KiteMark size={15} inverted />
                    </div>
                    <div className="assistant-bubble" data-testid="assistant-message">
                      <MarkdownMessage content={msg.content} />
                    </div>
                  </div>
                </div>
              )
            )}

            {isSending && (
              <div className="thinking-row" aria-live="polite">
                <div className="assistant-avatar" aria-hidden="true">
                  <KiteMark size={15} inverted />
                </div>
                <div className="thinking-pill">
                  <span className="thinking-dots" aria-hidden="true">
                    <span />
                    <span />
                    <span />
                  </span>
                  <span className="thinking-label">Thinking…</span>
                </div>
              </div>
            )}

            {errorInfo && (
              <div className="assistant-row" role="alert">
                <div className="assistant-avatar" aria-hidden="true">
                  <KiteMark size={15} inverted />
                </div>
                <div className="error-card">
                  <p className="error-text">{errorInfo.message}</p>
                  <button
                    type="button"
                    className="retry-btn"
                    onClick={() => void sendMessage(errorInfo.lastPrompt, true)}
                  >
                    Retry
                  </button>
                </div>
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
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              placeholder="Ask about plans, billing, or your order…"
              aria-label="Message Kitebase Support"
            />
            <button
              type="submit"
              className="send-btn"
              data-testid="chat-send"
              disabled={!canSend}
              aria-label="Send message"
            >
              <svg
                width="16"
                height="16"
                viewBox="0 0 16 16"
                fill="none"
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
