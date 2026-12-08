import React, { useEffect, useRef, useState } from "react";
import { MarkdownContent } from "./MarkdownContent";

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

const KiteIcon: React.FC<{ inverted?: boolean; size?: number }> = ({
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
      strokeOpacity={inverted ? "0.65" : "0.35"}
    />
  </svg>
);

const ArrowUpIcon: React.FC = () => (
  <svg
    width="17"
    height="17"
    viewBox="0 0 24 24"
    fill="none"
    stroke="currentColor"
    strokeWidth="2.3"
    strokeLinecap="round"
    strokeLinejoin="round"
    aria-hidden="true"
  >
    <path d="M12 19V5" />
    <path d="M5 12l7-7 7 7" />
  </svg>
);

const ChevronRightIcon: React.FC = () => (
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

const AssistantAvatar: React.FC<{ alignWithLabel?: boolean }> = ({
  alignWithLabel = false,
}) => (
  <div
    className={`kb-assistant-avatar${alignWithLabel ? " kb-assistant-avatar--labeled" : ""}`}
  >
    <KiteIcon inverted size={16} />
  </div>
);

export default function App() {
  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState("");
  const [isLoading, setIsLoading] = useState(false);
  const [error, setError] = useState<{ message: string; retryPrompt: string } | null>(
    null,
  );
  const [sessionId, setSessionId] = useState<string | null>(null);

  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const requestSeqRef = useRef(0);

  const isEmpty = messages.length === 0 && !isLoading && !error;
  const canSend = draft.trim().length > 0 && !isLoading;

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, isLoading, error]);

  async function sendMessage(rawText: string, isRetry = false) {
    const text = rawText.trim();
    if (!text || isLoading) return;

    const seq = ++requestSeqRef.current;
    setError(null);
    if (!isRetry) {
      setDraft("");
      setMessages((prev) => [
        ...prev,
        { id: `user-${Date.now()}-${seq}`, role: "user", text },
      ]);
    }
    setIsLoading(true);

    try {
      const headers: Record<string, string> = {
        "Content-Type": "application/json",
      };
      if (sessionId) {
        headers["X-Session-Id"] = sessionId;
      }

      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: "POST",
        headers,
        body: JSON.stringify({ message: text }),
      });

      if (seq !== requestSeqRef.current) return;

      if (!response.ok) {
        let errText = "Could not reach Kitebase Support. Please try again.";
        try {
          const errJson = (await response.json()) as { error?: string };
          if (errJson.error) errText = errJson.error;
        } catch {
          // keep default message
        }
        throw new Error(errText);
      }

      const nextSessionId = response.headers.get("X-Session-Id");
      if (nextSessionId) {
        setSessionId(nextSessionId);
      }

      const data = (await response.json()) as { reply?: string };
      const reply = (data.reply || "").trim();
      if (!reply) {
        throw new Error("Empty response from Kitebase Support.");
      }

      setMessages((prev) => [
        ...prev,
        { id: `assistant-${Date.now()}-${seq}`, role: "assistant", text: reply },
      ]);
    } catch (err) {
      if (seq !== requestSeqRef.current) return;
      const message =
        err instanceof Error && err.message
          ? err.message
          : "Something went wrong. Please try again.";
      setError({ message, retryPrompt: text });
    } finally {
      if (seq === requestSeqRef.current) {
        setIsLoading(false);
      }
    }
  }

  function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    void sendMessage(draft);
  }

  function handleNewChat() {
    if (isEmpty) return;
    requestSeqRef.current += 1;
    setMessages([]);
    setDraft("");
    setIsLoading(false);
    setError(null);
    setSessionId(null);
    inputRef.current?.focus();
  }

  return (
    <div className="kb-shell">
      <header className="kb-header">
        <div className="kb-header-inner">
          <div className="kb-brand">
            <div className="kb-brand-badge">
              <KiteIcon size={20} />
            </div>
            <div className="kb-brand-text">
              <div className="kb-brand-title">Kitebase Support</div>
              <div className="kb-brand-status">
                <span className="kb-online-dot" aria-hidden="true" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>

          <button
            type="button"
            className="kb-new-chat-btn"
            data-testid="new-chat"
            disabled={isEmpty}
            onClick={handleNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="kb-canvas">
        {isEmpty ? (
          <div className="kb-empty">
            <div className="kb-hero-badge">
              <KiteIcon size={30} />
            </div>
            <h1 className="kb-empty-heading">How can we help?</h1>
            <p className="kb-empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an
              order.
            </p>
            <div className="kb-starters">
              {STARTER_PROMPTS.map((item) => (
                <button
                  key={item.eyebrow}
                  type="button"
                  className="kb-starter-card"
                  data-testid="starter-prompt"
                  onClick={() => void sendMessage(item.prompt)}
                >
                  <div className="kb-starter-content">
                    <span className="kb-starter-eyebrow">{item.eyebrow}</span>
                    <span className="kb-starter-prompt">{item.prompt}</span>
                  </div>
                  <span className="kb-starter-chevron">
                    <ChevronRightIcon />
                  </span>
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="kb-thread">
            {messages.map((msg) =>
              msg.role === "user" ? (
                <div key={msg.id} className="kb-user-row">
                  <div className="kb-user-bubble">{msg.text}</div>
                </div>
              ) : (
                <div key={msg.id} className="kb-assistant-row">
                  <AssistantAvatar alignWithLabel />
                  <div className="kb-assistant-col">
                    <div className="kb-sender-label">Kitebase Support</div>
                    <div
                      className="kb-assistant-bubble"
                      data-testid="assistant-message"
                    >
                      <MarkdownContent text={msg.text} />
                    </div>
                  </div>
                </div>
              ),
            )}

            {isLoading && (
              <div className="kb-thinking-row" aria-live="polite">
                <AssistantAvatar />
                <div className="kb-thinking-pill">
                  <span className="kb-thinking-dots" aria-hidden="true">
                    <span className="kb-dot" />
                    <span className="kb-dot" />
                    <span className="kb-dot" />
                  </span>
                  <span className="kb-thinking-text">Thinking…</span>
                </div>
              </div>
            )}

            {error && (
              <div className="kb-assistant-row">
                <AssistantAvatar />
                <div className="kb-error-card" role="alert">
                  <span className="kb-error-text">{error.message}</span>
                  <button
                    type="button"
                    className="kb-retry-btn"
                    onClick={() => void sendMessage(error.retryPrompt, true)}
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

      <footer className="kb-composer-dock">
        <div className="kb-composer-inner">
          <form className="kb-input-box" onSubmit={handleSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="kb-input"
              data-testid="chat-input"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              placeholder="Ask about plans, billing, or your order…"
              aria-label="Ask about plans, billing, or your order"
              autoComplete="off"
            />
            <button
              type="submit"
              className="kb-send-btn"
              data-testid="chat-send"
              disabled={!canSend}
              aria-label="Send message"
            >
              <ArrowUpIcon />
            </button>
          </form>
          <div className="kb-footer-caption">
            AI support · Answers from Kitebase docs &amp; live order status
          </div>
        </div>
      </footer>
    </div>
  );
}
