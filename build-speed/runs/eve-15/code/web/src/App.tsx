import React, { useEffect, useRef, useState } from "react";
import { MarkdownText } from "./MarkdownText";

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
] as const;

function getBackendUrl(): string {
  const configured =
    window.__BACKEND_URL__ ||
    (import.meta.env.VITE_BACKEND_URL as string | undefined) ||
    "http://localhost:8080";
  return configured.replace(/\/+$/, "");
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

const UpArrowIcon: React.FC = () => (
  <svg
    width="16"
    height="16"
    viewBox="0 0 16 16"
    fill="none"
    xmlns="http://www.w3.org/2000/svg"
    aria-hidden="true"
  >
    <path
      d="M8 12.5V3.5M8 3.5L4 7.5M8 3.5L12 7.5"
      stroke="#FFFFFF"
      strokeWidth="1.8"
      strokeLinecap="round"
      strokeLinejoin="round"
    />
  </svg>
);

export default function App() {
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [draft, setDraft] = useState("");
  const [isLoading, setIsLoading] = useState(false);
  const [errorInfo, setErrorInfo] = useState<{
    message: string;
    lastPrompt: string;
  } | null>(null);

  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const requestSeqRef = useRef(0);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, isLoading, errorInfo]);

  const sendMessage = async (rawText: string, appendUserMessage = true) => {
    const text = rawText.trim();
    if (!text || isLoading) return;

    const seq = ++requestSeqRef.current;
    setErrorInfo(null);
    if (appendUserMessage) {
      setMessages((prev) => [
        ...prev,
        {
          id: `u-${Date.now()}-${seq}`,
          role: "user",
          content: text,
        },
      ]);
    }
    setDraft("");
    setIsLoading(true);

    try {
      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ message: text }),
      });

      if (!response.ok) {
        let errDetail = `Request failed (${response.status})`;
        try {
          const data = (await response.json()) as { error?: string };
          if (data?.error) errDetail = data.error;
        } catch {
          // keep status message
        }
        throw new Error(errDetail);
      }

      const data = (await response.json()) as { reply?: string };
      if (requestSeqRef.current !== seq) return;

      const replyText = (data.reply || "").trim();
      setMessages((prev) => [
        ...prev,
        {
          id: `a-${Date.now()}-${seq}`,
          role: "assistant",
          content: replyText || "Sorry, I did not receive a response.",
        },
      ]);
    } catch (err) {
      if (requestSeqRef.current !== seq) return;
      const errMsg =
        err instanceof Error
          ? err.message
          : "Something went wrong while contacting Kitebase Support.";
      setErrorInfo({
        message: errMsg,
        lastPrompt: text,
      });
    } finally {
      if (requestSeqRef.current === seq) {
        setIsLoading(false);
      }
    }
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    void sendMessage(draft);
  };

  const handleNewChat = () => {
    requestSeqRef.current++;
    setMessages([]);
    setDraft("");
    setIsLoading(false);
    setErrorInfo(null);
    inputRef.current?.focus();
  };

  const handleRetry = () => {
    if (!errorInfo) return;
    void sendMessage(errorInfo.lastPrompt, false);
  };

  const isEmpty = messages.length === 0 && !isLoading && !errorInfo;
  const canSend = draft.trim().length > 0 && !isLoading;

  return (
    <div className="app-shell">
      <header className="header-bar">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge">
              <KiteMark size={19} />
            </div>
            <div className="header-titles">
              <div className="header-title">Kitebase Support</div>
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
                    key={item.eyebrow}
                    type="button"
                    className="starter-card"
                    data-testid="starter-prompt"
                    onClick={() => void sendMessage(item.prompt)}
                  >
                    <div className="starter-copy">
                      <span className="starter-eyebrow">{item.eyebrow}</span>
                      <span className="starter-text">{item.prompt}</span>
                    </div>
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
                    <div className="user-bubble">{msg.content}</div>
                  </div>
                ) : (
                  <div key={msg.id} className="assistant-row">
                    <div className="assistant-avatar assistant-avatar-aligned">
                      <KiteMark inverted size={15} />
                    </div>
                    <div className="assistant-content">
                      <div className="sender-label">Kitebase Support</div>
                      <div
                        className="assistant-bubble"
                        data-testid="assistant-message"
                      >
                        <MarkdownText text={msg.content} />
                      </div>
                    </div>
                  </div>
                ),
              )}

              {isLoading && (
                <div className="assistant-row thinking-row">
                  <div className="assistant-avatar">
                    <KiteMark inverted size={15} />
                  </div>
                  <div className="thinking-pill" aria-label="Thinking">
                    <span className="thinking-dots" aria-hidden="true">
                      <span className="dot" />
                      <span className="dot" />
                      <span className="dot" />
                    </span>
                    <span className="thinking-text">Thinking…</span>
                  </div>
                </div>
              )}

              {errorInfo && (
                <div className="assistant-row">
                  <div className="assistant-avatar">
                    <KiteMark inverted size={15} />
                  </div>
                  <div className="error-card" role="alert">
                    <div className="error-text">
                      Couldn&apos;t get a reply: {errorInfo.message}
                    </div>
                    <button
                      type="button"
                      className="retry-btn"
                      onClick={handleRetry}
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
          <form className="input-container" onSubmit={handleSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="chat-input"
              data-testid="chat-input"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              placeholder="Ask about plans, billing, or your order…"
              aria-label="Ask about plans, billing, or your order"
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
          <p className="footer-caption">
            AI support · Answers from Kitebase docs &amp; live order status
          </p>
        </div>
      </footer>
    </div>
  );
}
