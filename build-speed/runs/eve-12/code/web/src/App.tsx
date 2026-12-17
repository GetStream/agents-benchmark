import React, { useEffect, useRef, useState } from "react";
import { Markdown } from "./Markdown";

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

function getChatEndpoint(): string {
  // When served by web/serve.mjs, use same-origin /api/chat (which forwards to BACKEND_URL/chat).
  if (window.__KITEBASE_CONFIG__?.backendUrl) {
    return "/api/chat";
  }
  return "http://localhost:8080/chat";
}

function BrandKiteIcon({ size = 20 }: { size?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path d="M12 2.5L20 10.5L12 21.5L4 10.5L12 2.5Z" fill="#FFFFFF" />
      <path
        d="M12 2.5V21.5M4 10.5H20"
        stroke="#1F4E5F"
        strokeWidth="1.35"
        strokeOpacity="0.35"
      />
    </svg>
  );
}

function AssistantAvatarIcon() {
  return (
    <svg
      width={16}
      height={16}
      viewBox="0 0 24 24"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path d="M12 2.5L20 10.5L12 21.5L4 10.5L12 2.5Z" fill="#1F4E5F" />
      <path
        d="M12 2.5V21.5M4 10.5H20"
        stroke="#E9F1F4"
        strokeWidth="1.35"
        strokeOpacity="0.65"
      />
    </svg>
  );
}

function ChevronRightIcon() {
  return (
    <svg
      width={15}
      height={15}
      viewBox="0 0 24 24"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M9.5 6.5L15 12L9.5 17.5"
        stroke="currentColor"
        strokeWidth="1.8"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function ArrowUpIcon() {
  return (
    <svg
      width={16}
      height={16}
      viewBox="0 0 24 24"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M12 18V6M12 6L6.75 11.25M12 6L17.25 11.25"
        stroke="#FFFFFF"
        strokeWidth="2.15"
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
  const [errorInfo, setErrorInfo] = useState<{
    message: string;
    failedPrompt: string;
  } | null>(null);

  const sessionIdRef = useRef<string>("new");
  const requestSeqRef = useRef<number>(0);
  const bottomRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    bottomRef.current?.scrollIntoView({ behavior: "smooth", block: "end" });
  }, [messages, isLoading, errorInfo]);

  async function sendPrompt(rawText: string, appendUserMessage = true) {
    const text = rawText.trim();
    if (!text || isLoading) return;

    const seq = ++requestSeqRef.current;
    setErrorInfo(null);
    setDraft("");

    if (appendUserMessage) {
      setMessages((prev) => [
        ...prev,
        {
          id: `u-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
          role: "user",
          content: text,
        },
      ]);
    }

    setIsLoading(true);

    try {
      const response = await fetch(getChatEndpoint(), {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Session-Id": sessionIdRef.current,
        },
        body: JSON.stringify({ message: text }),
      });

      if (seq !== requestSeqRef.current) return;

      if (!response.ok) {
        throw new Error(`Request failed (${response.status})`);
      }

      const nextSessionId = response.headers.get("X-Session-Id");
      if (nextSessionId) {
        sessionIdRef.current = nextSessionId;
      }

      const data = (await response.json()) as { reply?: string };
      const reply = (data.reply ?? "").trim();
      if (!reply) {
        throw new Error("Received an empty response from Kitebase Support.");
      }

      setMessages((prev) => [
        ...prev,
        {
          id: `a-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
          role: "assistant",
          content: reply,
        },
      ]);
    } catch (err) {
      if (seq !== requestSeqRef.current) return;
      const msg =
        err instanceof Error && err.message
          ? err.message
          : "Something went wrong reaching Kitebase Support.";
      setErrorInfo({
        message: `Couldn’t reach Kitebase Support (${msg}). Please try again.`,
        failedPrompt: text,
      });
    } finally {
      if (seq === requestSeqRef.current) {
        setIsLoading(false);
      }
    }
  }

  function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    void sendPrompt(draft, true);
  }

  function handleNewChat() {
    if (messages.length === 0 && !errorInfo) return;
    requestSeqRef.current++;
    sessionIdRef.current = "new";
    setMessages([]);
    setDraft("");
    setIsLoading(false);
    setErrorInfo(null);
    inputRef.current?.focus();
  }

  function handleRetry() {
    if (!errorInfo || isLoading) return;
    const prompt = errorInfo.failedPrompt;
    void sendPrompt(prompt, false);
  }

  const isEmpty = messages.length === 0 && !isLoading && !errorInfo;
  const canSend = draft.trim().length > 0 && !isLoading;

  return (
    <div className="app-shell">
      <header className="app-header">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge-sm">
              <BrandKiteIcon size={20} />
            </div>
            <div className="header-title-group">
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
              <BrandKiteIcon size={30} />
            </div>
            <h2 className="empty-heading">How can we help?</h2>
            <p className="empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an
              order.
            </p>
            <div className="starter-list">
              {STARTER_PROMPTS.map((item) => (
                <button
                  key={item.eyebrow}
                  type="button"
                  className="starter-card"
                  data-testid="starter-prompt"
                  onClick={() => void sendPrompt(item.prompt, true)}
                >
                  <span className="starter-card-text">
                    <span className="starter-eyebrow">{item.eyebrow}</span>
                    <span className="starter-prompt">{item.prompt}</span>
                  </span>
                  <span className="starter-chevron">
                    <ChevronRightIcon />
                  </span>
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="thread-container">
            {messages.map((msg) =>
              msg.role === "user" ? (
                <div key={msg.id} className="user-row">
                  <div className="user-bubble">{msg.content}</div>
                </div>
              ) : (
                <div key={msg.id} className="assistant-row">
                  <div className="assistant-avatar">
                    <AssistantAvatarIcon />
                  </div>
                  <div className="assistant-column">
                    <div className="sender-label">Kitebase Support</div>
                    <div
                      className="assistant-bubble"
                      data-testid="assistant-message"
                    >
                      <Markdown content={msg.content} />
                    </div>
                  </div>
                </div>
              ),
            )}

            {isLoading && (
              <div className="assistant-row thinking-row" aria-live="polite">
                <div className="assistant-avatar thinking-avatar">
                  <AssistantAvatarIcon />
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

            {errorInfo && (
              <div className="error-row" role="alert">
                <div className="error-card">
                  <span className="error-text">{errorInfo.message}</span>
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
          <p className="footer-caption">
            AI support · Answers from Kitebase docs &amp; live order status
          </p>
        </div>
      </footer>
    </div>
  );
}
