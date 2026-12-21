import { FormEvent, KeyboardEvent, useEffect, useRef, useState } from "react";
import { MarkdownMessage } from "./MarkdownMessage";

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

interface StarterPrompt {
  category: string;
  prompt: string;
}

const STARTER_PROMPTS: StarterPrompt[] = [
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
  const runtimeUrl = window.__KITEBASE_CONFIG__?.backendUrl;
  if (runtimeUrl && runtimeUrl.trim().length > 0) {
    return runtimeUrl.replace(/\/+$/, "");
  }
  const envUrl = import.meta.env.VITE_BACKEND_URL as string | undefined;
  if (envUrl && envUrl.trim().length > 0) {
    return envUrl.replace(/\/+$/, "");
  }
  return "http://localhost:8080";
}

function createId(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
}

function BrandKiteIcon({ inverted = false }: { inverted?: boolean }) {
  const fill = inverted ? "#1F4E5F" : "#FFFFFF";
  const stroke = inverted ? "#E9F1F4" : "#1F4E5F";
  const strokeOpacity = inverted ? 0.65 : 0.35;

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

function SendArrowIcon() {
  return (
    <svg
      width="18"
      height="18"
      viewBox="0 0 18 18"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M9 14.25V3.75M9 3.75L4.5 8.25M9 3.75L13.5 8.25"
        stroke="currentColor"
        strokeWidth="1.85"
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
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [failedPrompt, setFailedPrompt] = useState<string | null>(null);
  const [conversationId, setConversationId] = useState<string>(() => createId());

  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const activeConversationRef = useRef<string>(conversationId);

  useEffect(() => {
    activeConversationRef.current = conversationId;
  }, [conversationId]);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth", block: "end" });
  }, [messages, isThinking, errorMessage]);

  const sendMessage = async (rawText: string, appendUserMessage = true) => {
    const text = rawText.trim();
    if (!text || isThinking) return;

    const currentConvId = activeConversationRef.current;

    setErrorMessage(null);
    setFailedPrompt(null);

    if (appendUserMessage) {
      setMessages((prev) => [
        ...prev,
        {
          id: createId(),
          role: "user",
          content: text,
        },
      ]);
      setDraft("");
    }

    setIsThinking(true);

    try {
      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          message: text,
          conversation_id: currentConvId,
        }),
      });

      if (!response.ok) {
        throw new Error(`Request failed (${response.status})`);
      }

      const data = (await response.json()) as { reply?: string };
      if (typeof data.reply !== "string" || !data.reply.trim()) {
        throw new Error("Empty reply received from support service.");
      }

      // Ignore stale responses if the user started a New chat while in flight
      if (activeConversationRef.current !== currentConvId) {
        return;
      }

      setMessages((prev) => [
        ...prev,
        {
          id: createId(),
          role: "assistant",
          content: data.reply!,
        },
      ]);
    } catch {
      if (activeConversationRef.current !== currentConvId) {
        return;
      }
      setErrorMessage("Couldn't reach Kitebase Support. Please check your connection and try again.");
      setFailedPrompt(text);
    } finally {
      if (activeConversationRef.current === currentConvId) {
        setIsThinking(false);
        inputRef.current?.focus();
      }
    }
  };

  const handleSubmit = (event: FormEvent) => {
    event.preventDefault();
    void sendMessage(draft, true);
  };

  const handleKeyDown = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.key === "Enter" && !event.shiftKey) {
      event.preventDefault();
      void sendMessage(draft, true);
    }
  };

  const handleNewChat = () => {
    const nextConvId = createId();
    activeConversationRef.current = nextConvId;
    setConversationId(nextConvId);
    setMessages([]);
    setDraft("");
    setIsThinking(false);
    setErrorMessage(null);
    setFailedPrompt(null);
    inputRef.current?.focus();
  };

  const handleRetry = () => {
    if (!failedPrompt || isThinking) return;
    void sendMessage(failedPrompt, false);
  };

  const hasMessages = messages.length > 0;
  const canSend = draft.trim().length > 0 && !isThinking;

  return (
    <div className="app-shell">
      <header className="header">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge brand-badge-sm">
              <BrandKiteIcon />
            </div>
            <div className="header-brand-text">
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
            disabled={!hasMessages && !isThinking && !errorMessage}
            onClick={handleNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="canvas">
        <div className={`canvas-inner ${hasMessages ? "canvas-thread" : "canvas-empty"}`}>
          {!hasMessages ? (
            <section className="empty-state" aria-label="Welcome">
              <div className="brand-badge brand-badge-hero">
                <BrandKiteIcon />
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
                    onClick={() => void sendMessage(item.prompt, true)}
                  >
                    <div className="starter-card-copy">
                      <span className="starter-eyebrow">{item.category}</span>
                      <span className="starter-prompt-text">{item.prompt}</span>
                    </div>
                    <span className="starter-chevron">
                      <ChevronRightIcon />
                    </span>
                  </button>
                ))}
              </div>
            </section>
          ) : (
            <div className="thread" role="log" aria-live="polite">
              {messages.map((msg) =>
                msg.role === "user" ? (
                  <div key={msg.id} className="message-row message-row-user">
                    <div className="user-bubble">{msg.content}</div>
                  </div>
                ) : (
                  <div key={msg.id} className="message-row message-row-assistant">
                    <div className="assistant-avatar-spacer">
                      <div className="assistant-avatar">
                        <BrandKiteIcon inverted />
                      </div>
                    </div>
                    <div className="assistant-column">
                      <div className="sender-label">Kitebase Support</div>
                      <div className="assistant-bubble" data-testid="assistant-message">
                        <MarkdownMessage content={msg.content} />
                      </div>
                    </div>
                  </div>
                )
              )}

              {isThinking && (
                <div className="message-row message-row-thinking" aria-label="Kitebase Support is thinking">
                  <div className="assistant-avatar">
                    <BrandKiteIcon inverted />
                  </div>
                  <div className="thinking-pill">
                    <span className="thinking-dots" aria-hidden="true">
                      <span className="thinking-dot" />
                      <span className="thinking-dot" />
                      <span className="thinking-dot" />
                    </span>
                    <span className="thinking-text">Thinking…</span>
                  </div>
                </div>
              )}

              {errorMessage && (
                <div className="message-row message-row-error" role="alert">
                  <div className="assistant-avatar">
                    <BrandKiteIcon inverted />
                  </div>
                  <div className="error-card">
                    <p className="error-text">{errorMessage}</p>
                    <button type="button" className="retry-btn" onClick={handleRetry}>
                      Retry
                    </button>
                  </div>
                </div>
              )}

              <div ref={threadEndRef} />
            </div>
          )}
        </div>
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
              onKeyDown={handleKeyDown}
              aria-label="Message Kitebase Support"
            />
            <button
              type="submit"
              className="send-btn"
              data-testid="chat-send"
              disabled={!canSend}
              aria-label="Send message"
            >
              <SendArrowIcon />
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
