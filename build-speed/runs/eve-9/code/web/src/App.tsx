import React, { useEffect, useRef, useState } from "react";
import { MarkdownContent } from "./markdown";

declare global {
  interface Window {
    __KITEBASE_CONFIG__?: {
      backendUrl?: string;
    };
  }
}

interface ChatMessage {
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

function createId(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
}

function getBackendUrl(): string {
  const configured = window.__KITEBASE_CONFIG__?.backendUrl;
  if (configured && configured.trim().length > 0) {
    return configured.replace(/\/+$/, "");
  }
  return "";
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

function ChevronRightIcon() {
  return (
    <svg
      width="16"
      height="16"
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
      width="16"
      height="16"
      viewBox="0 0 16 16"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M8 12.5V3.5M8 3.5L4 7.5M8 3.5L12 7.5"
        stroke="currentColor"
        strokeWidth="1.9"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

export function App() {
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [input, setInput] = useState("");
  const [isSending, setIsSending] = useState(false);
  const [conversationId, setConversationId] = useState<string>(() => createId());
  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const activeConversationRef = useRef<string>(conversationId);

  useEffect(() => {
    activeConversationRef.current = conversationId;
  }, [conversationId]);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth", block: "end" });
  }, [messages, isSending]);

  async function sendPrompt(rawText: string, { isRetry = false } = {}) {
    const text = rawText.trim();
    if (!text || isSending) return;

    const currentConv = activeConversationRef.current;

    setMessages((prev) => {
      const cleaned = isRetry ? prev.filter((m) => m.role !== "error") : prev;
      if (isRetry) return cleaned;
      return [...cleaned, { id: createId(), role: "user", content: text }];
    });
    if (!isRetry) {
      setInput("");
    }
    setIsSending(true);

    try {
      const base = getBackendUrl();
      const resp = await fetch(`${base}/chat`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          message: text,
          conversation_id: currentConv,
        }),
      });

      if (!resp.ok) {
        let errDetail = `Request failed (${resp.status})`;
        try {
          const errJson = (await resp.json()) as { error?: string };
          if (errJson.error) errDetail = errJson.error;
        } catch {
          // ignore
        }
        throw new Error(errDetail);
      }

      const data = (await resp.json()) as { reply?: string };
      if (activeConversationRef.current !== currentConv) {
        return;
      }

      setMessages((prev) => [
        ...prev,
        {
          id: createId(),
          role: "assistant",
          content: data.reply ?? "",
        },
      ]);
    } catch (err) {
      if (activeConversationRef.current !== currentConv) {
        return;
      }
      const message =
        err instanceof Error && err.message
          ? `Couldn't reach Kitebase Support. ${err.message}`
          : "Couldn't reach Kitebase Support. Please try again.";
      setMessages((prev) => [
        ...prev,
        {
          id: createId(),
          role: "error",
          content: message,
          retryPrompt: text,
        },
      ]);
    } finally {
      if (activeConversationRef.current === currentConv) {
        setIsSending(false);
      }
    }
  }

  function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    void sendPrompt(input);
  }

  function handleNewChat() {
    if (messages.length === 0) return;
    const nextConv = createId();
    activeConversationRef.current = nextConv;
    setConversationId(nextConv);
    setMessages([]);
    setInput("");
    setIsSending(false);
    inputRef.current?.focus();
  }

  const canSend = input.trim().length > 0 && !isSending;
  const isEmpty = messages.length === 0;

  return (
    <div className="kb-shell">
      <header className="kb-header">
        <div className="kb-header-inner">
          <div className="kb-brand">
            <div className="kb-brand-badge">
              <KiteMark size={20} />
            </div>
            <div className="kb-brand-meta">
              <h1 className="kb-brand-title">Kitebase Support</h1>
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

      <main className="kb-main">
        {isEmpty ? (
          <div className="kb-empty">
            <div className="kb-hero-badge">
              <KiteMark size={30} />
            </div>
            <h2 className="kb-empty-heading">How can we help?</h2>
            <p className="kb-empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an order.
            </p>
            <div className="kb-starters">
              {STARTER_PROMPTS.map((item) => (
                <button
                  key={item.category}
                  type="button"
                  className="kb-starter-card"
                  data-testid="starter-prompt"
                  onClick={() => void sendPrompt(item.prompt)}
                  disabled={isSending}
                >
                  <div className="kb-starter-text">
                    <span className="kb-starter-eyebrow">{item.category}</span>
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
            {messages.map((msg) => {
              if (msg.role === "user") {
                return (
                  <div className="kb-row kb-row-user" key={msg.id}>
                    <div className="kb-user-bubble">{msg.content}</div>
                  </div>
                );
              }
              if (msg.role === "error") {
                return (
                  <div className="kb-row kb-row-assistant" key={msg.id}>
                    <div className="kb-error-card" role="alert">
                      <p className="kb-error-text">{msg.content}</p>
                      {msg.retryPrompt && (
                        <button
                          type="button"
                          className="kb-retry-btn"
                          onClick={() =>
                            void sendPrompt(msg.retryPrompt!, { isRetry: true })
                          }
                          disabled={isSending}
                        >
                          Retry
                        </button>
                      )}
                    </div>
                  </div>
                );
              }
              return (
                <div className="kb-row kb-row-assistant" key={msg.id}>
                  <div className="kb-assistant-avatar">
                    <KiteMark inverted size={16} />
                  </div>
                  <div className="kb-assistant-col">
                    <div className="kb-sender-label">Kitebase Support</div>
                    <div className="kb-assistant-bubble" data-testid="assistant-message">
                      <MarkdownContent content={msg.content} />
                    </div>
                  </div>
                </div>
              );
            })}

            {isSending && (
              <div className="kb-row kb-row-assistant" aria-live="polite">
                <div className="kb-assistant-avatar kb-avatar-thinking">
                  <KiteMark inverted size={16} />
                </div>
                <div className="kb-thinking-pill">
                  <span className="kb-dots" aria-hidden="true">
                    <span className="kb-dot" />
                    <span className="kb-dot" />
                    <span className="kb-dot" />
                  </span>
                  <span className="kb-thinking-text">Thinking…</span>
                </div>
              </div>
            )}

            <div ref={threadEndRef} />
          </div>
        )}
      </main>

      <footer className="kb-composer-dock">
        <div className="kb-composer-inner">
          <form className="kb-composer-form" onSubmit={handleSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="kb-composer-input"
              data-testid="chat-input"
              value={input}
              onChange={(e) => setInput(e.target.value)}
              placeholder="Ask about plans, billing, or your order…"
              aria-label="Message Kitebase Support"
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
          <p className="kb-footer-caption">
            AI support · Answers from Kitebase docs &amp; live order status
          </p>
        </div>
      </footer>
    </div>
  );
}
