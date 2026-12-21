import React, { useEffect, useRef, useState } from "react";
import { KiteLogo } from "./components/KiteLogo";
import { MarkdownMessage } from "./components/MarkdownMessage";
import "./App.css";

declare global {
  interface Window {
    __KITEBASE_CONFIG__?: {
      backendUrl?: string;
    };
  }
}

interface ChatItem {
  id: string;
  role: "user" | "assistant" | "error";
  content: string;
  retryPrompt?: string;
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

function getBackendUrl(): string {
  const configured = window.__KITEBASE_CONFIG__?.backendUrl;
  if (configured && configured.trim()) {
    return configured.replace(/\/+$/, "");
  }
  return "http://localhost:8080";
}

export function App() {
  const [messages, setMessages] = useState<ChatItem[]>([]);
  const [input, setInput] = useState("");
  const [isLoading, setIsLoading] = useState(false);

  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const requestIdRef = useRef(0);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, isLoading]);

  const sendMessage = async (rawText: string, options?: { isRetry?: boolean }) => {
    const text = rawText.trim();
    if (!text || isLoading) return;

    const currentReqId = ++requestIdRef.current;
    setInput("");
    setIsLoading(true);

    setMessages((prev) => {
      const cleaned = options?.isRetry
        ? prev.filter((m, idx) => !(idx === prev.length - 1 && m.role === "error"))
        : prev;
      if (options?.isRetry) {
        return cleaned;
      }
      return [
        ...cleaned,
        {
          id: `u-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
          role: "user",
          content: text,
        },
      ];
    });

    try {
      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: "POST",
        headers: {
          "content-type": "application/json",
        },
        body: JSON.stringify({ message: text }),
      });

      if (!response.ok) {
        let errDetail = `Request failed (${response.status})`;
        try {
          const errJson = (await response.json()) as { error?: string };
          if (errJson.error) errDetail = errJson.error;
        } catch {
          // ignore parse error
        }
        throw new Error(errDetail);
      }

      const data = (await response.json()) as { reply?: string };
      if (requestIdRef.current !== currentReqId) return;

      setMessages((prev) => [
        ...prev,
        {
          id: `a-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
          role: "assistant",
          content: data.reply ?? "",
        },
      ]);
    } catch {
      if (requestIdRef.current !== currentReqId) return;
      setMessages((prev) => [
        ...prev,
        {
          id: `e-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
          role: "error",
          content: "Couldn't reach Kitebase Support right now. Please try again.",
          retryPrompt: text,
        },
      ]);
    } finally {
      if (requestIdRef.current === currentReqId) {
        setIsLoading(false);
        inputRef.current?.focus();
      }
    }
  };

  const handleNewChat = () => {
    requestIdRef.current += 1;
    setMessages([]);
    setInput("");
    setIsLoading(false);
    inputRef.current?.focus();
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    void sendMessage(input);
  };

  const canSend = input.trim().length > 0 && !isLoading;

  return (
    <div className="kb-shell">
      <header className="kb-header">
        <div className="kb-header-inner">
          <div className="kb-brand">
            <div className="kb-header-badge">
              <KiteLogo size={20} />
            </div>
            <div className="kb-brand-text">
              <div className="kb-header-title">Kitebase Support</div>
              <div className="kb-header-status">
                <span className="kb-online-dot" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>

          <button
            type="button"
            className="kb-new-chat-btn"
            data-testid="new-chat"
            disabled={messages.length === 0 && !isLoading}
            onClick={handleNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="kb-canvas">
        {messages.length === 0 ? (
          <div className="kb-empty-state">
            <div className="kb-hero-badge">
              <KiteLogo size={28} />
            </div>
            <h1 className="kb-empty-heading">How can we help?</h1>
            <p className="kb-empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an order.
            </p>

            <div className="kb-starter-list">
              {STARTER_PROMPTS.map((item) => (
                <button
                  key={item.category}
                  type="button"
                  className="kb-starter-card"
                  data-testid="starter-prompt"
                  onClick={() => void sendMessage(item.prompt)}
                >
                  <div className="kb-starter-text">
                    <span className="kb-starter-eyebrow">{item.category}</span>
                    <span className="kb-starter-prompt">{item.prompt}</span>
                  </div>
                  <svg
                    className="kb-starter-chevron"
                    width="16"
                    height="16"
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
          <div className="kb-thread">
            {messages.map((msg) => {
              if (msg.role === "user") {
                return (
                  <div key={msg.id} className="kb-row kb-row-user">
                    <div className="kb-user-bubble">{msg.content}</div>
                  </div>
                );
              }

              if (msg.role === "error") {
                return (
                  <div key={msg.id} className="kb-row kb-row-assistant">
                    <div className="kb-assistant-stack">
                      <div className="kb-sender-label">Kitebase Support</div>
                      <div className="kb-assistant-line">
                        <div className="kb-avatar">
                          <KiteLogo inverted size={16} />
                        </div>
                        <div className="kb-error-bubble" role="alert">
                          <span>{msg.content}</span>
                          {msg.retryPrompt && (
                            <button
                              type="button"
                              className="kb-retry-btn"
                              onClick={() =>
                                void sendMessage(msg.retryPrompt!, { isRetry: true })
                              }
                            >
                              Retry
                            </button>
                          )}
                        </div>
                      </div>
                    </div>
                  </div>
                );
              }

              return (
                <div key={msg.id} className="kb-row kb-row-assistant">
                  <div className="kb-assistant-stack">
                    <div className="kb-sender-label">Kitebase Support</div>
                    <div className="kb-assistant-line">
                      <div className="kb-avatar">
                        <KiteLogo inverted size={16} />
                      </div>
                      <div
                        className="kb-assistant-bubble"
                        data-testid="assistant-message"
                      >
                        <MarkdownMessage content={msg.content} />
                      </div>
                    </div>
                  </div>
                </div>
              );
            })}

            {isLoading && (
              <div className="kb-row kb-row-assistant">
                <div className="kb-assistant-line kb-thinking-line">
                  <div className="kb-avatar">
                    <KiteLogo inverted size={16} />
                  </div>
                  <div className="kb-thinking-pill" aria-live="polite">
                    <span className="kb-dots" aria-hidden="true">
                      <span className="kb-dot" />
                      <span className="kb-dot" />
                      <span className="kb-dot" />
                    </span>
                    <span className="kb-thinking-text">Thinking…</span>
                  </div>
                </div>
              </div>
            )}

            <div ref={threadEndRef} />
          </div>
        )}
      </main>

      <footer className="kb-composer-dock">
        <div className="kb-composer-inner">
          <form className="kb-composer-box" onSubmit={handleSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="kb-composer-input"
              data-testid="chat-input"
              placeholder="Ask about plans, billing, or your order…"
              value={input}
              onChange={(e) => setInput(e.target.value)}
              disabled={isLoading}
              autoComplete="off"
            />
            <button
              type="submit"
              className="kb-send-btn"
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
                  strokeWidth="1.75"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                />
              </svg>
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

export default App;
