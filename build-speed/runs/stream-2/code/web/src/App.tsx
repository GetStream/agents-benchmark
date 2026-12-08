import { FormEvent, useEffect, useRef, useState } from "react";
import { MarkdownContent } from "./markdown";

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
  text: string;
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
  const configured = window.__KITEBASE_CONFIG__?.backendUrl;
  if (configured) {
    return configured.replace(/\/+$/, "");
  }
  const envUrl = import.meta.env.VITE_BACKEND_URL as string | undefined;
  if (envUrl) {
    return envUrl.replace(/\/+$/, "");
  }
  return "http://localhost:21023";
}

function makeId(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID();
  }
  return `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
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

function ChevronRight() {
  return (
    <svg
      width="16"
      height="16"
      viewBox="0 0 16 16"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
      className="kb-card-chevron"
    >
      <path
        d="M6 3.75L10.25 8L6 12.25"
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
        d="M8 12.5V3.5M8 3.5L4.25 7.25M8 3.5L11.75 7.25"
        stroke="currentColor"
        strokeWidth="1.8"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

export function App() {
  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState("");
  const [isLoading, setIsLoading] = useState(false);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [lastFailedPrompt, setLastFailedPrompt] = useState<string | null>(null);

  const sessionIdRef = useRef<string>(makeId());
  const abortRef = useRef<AbortController | null>(null);
  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, isLoading, errorMessage]);

  const sendMessage = async (rawText: string, isRetry = false) => {
    const text = rawText.trim();
    if (!text || isLoading) return;

    setErrorMessage(null);
    setLastFailedPrompt(null);

    if (!isRetry) {
      setDraft("");
      setMessages((prev) => [...prev, { id: makeId(), role: "user", text }]);
    }

    setIsLoading(true);
    const controller = new AbortController();
    abortRef.current = controller;

    try {
      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          message: text,
          session_id: sessionIdRef.current,
        }),
        signal: controller.signal,
      });

      if (!response.ok) {
        let detail = `Request failed (${response.status})`;
        try {
          const payload = (await response.json()) as { error?: string };
          if (payload.error) detail = payload.error;
        } catch {
          // ignore body parse failure
        }
        throw new Error(detail);
      }

      const data = (await response.json()) as { reply?: string };
      const reply = (data.reply || "").trim();
      if (!reply) {
        throw new Error("Received an empty reply from support.");
      }

      setMessages((prev) => [
        ...prev,
        { id: makeId(), role: "assistant", text: reply },
      ]);
    } catch (err) {
      if ((err as Error).name === "AbortError") {
        return;
      }
      setErrorMessage("Could not reach Kitebase Support. Please try again.");
      setLastFailedPrompt(text);
    } finally {
      if (abortRef.current === controller) {
        abortRef.current = null;
      }
      setIsLoading(false);
    }
  };

  const handleSubmit = (e: FormEvent) => {
    e.preventDefault();
    void sendMessage(draft);
  };

  const handleNewChat = () => {
    if (messages.length === 0 && !isLoading && !errorMessage) return;
    abortRef.current?.abort();
    abortRef.current = null;
    sessionIdRef.current = makeId();
    setMessages([]);
    setDraft("");
    setIsLoading(false);
    setErrorMessage(null);
    setLastFailedPrompt(null);
    inputRef.current?.focus();
  };

  const canSend = draft.trim().length > 0 && !isLoading;
  const hasConversation = messages.length > 0 || isLoading || Boolean(errorMessage);

  return (
    <div className="kb-app">
      <header className="kb-header">
        <div className="kb-header-inner">
          <div className="kb-header-brand">
            <div className="kb-badge-sm">
              <KiteMark size={19} />
            </div>
            <div className="kb-header-meta">
              <h1 className="kb-header-title">Kitebase Support</h1>
              <div className="kb-header-status">
                <span className="kb-online-dot" aria-hidden="true" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>

          <button
            type="button"
            data-testid="new-chat"
            className="kb-new-chat-btn"
            disabled={!hasConversation}
            onClick={handleNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="kb-main">
        {!hasConversation ? (
          <section className="kb-empty">
            <div className="kb-empty-inner">
              <div className="kb-badge-hero">
                <KiteMark size={30} />
              </div>
              <h2 className="kb-empty-heading">How can we help?</h2>
              <p className="kb-empty-subtitle">
                Ask about Kitebase plans, billing, your Scribe tablet, or check an order.
              </p>

              <div className="kb-starter-list">
                {STARTER_PROMPTS.map((item) => (
                  <button
                    key={item.eyebrow}
                    type="button"
                    data-testid="starter-prompt"
                    className="kb-starter-card"
                    onClick={() => void sendMessage(item.prompt)}
                  >
                    <div className="kb-starter-copy">
                      <span className="kb-starter-eyebrow">{item.eyebrow}</span>
                      <span className="kb-starter-text">{item.prompt}</span>
                    </div>
                    <ChevronRight />
                  </button>
                ))}
              </div>
            </div>
          </section>
        ) : (
          <div className="kb-thread" role="log" aria-live="polite">
            {messages.map((msg) =>
              msg.role === "user" ? (
                <div key={msg.id} className="kb-user-row">
                  <div className="kb-user-bubble">{msg.text}</div>
                </div>
              ) : (
                <div key={msg.id} className="kb-assistant-row">
                  <div className="kb-assistant-avatar kb-avatar-with-label">
                    <KiteMark inverted size={15} />
                  </div>
                  <div className="kb-assistant-column">
                    <span className="kb-sender-label">Kitebase Support</span>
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
              <div className="kb-assistant-row kb-thinking-row">
                <div className="kb-assistant-avatar">
                  <KiteMark inverted size={15} />
                </div>
                <div className="kb-thinking-pill" aria-label="Thinking">
                  <span className="kb-thinking-dots" aria-hidden="true">
                    <span className="kb-dot" />
                    <span className="kb-dot" />
                    <span className="kb-dot" />
                  </span>
                  <span className="kb-thinking-text">Thinking…</span>
                </div>
              </div>
            )}

            {errorMessage && (
              <div className="kb-assistant-row">
                <div className="kb-assistant-avatar">
                  <KiteMark inverted size={15} />
                </div>
                <div className="kb-error-card" role="alert">
                  <span className="kb-error-text">{errorMessage}</span>
                  {lastFailedPrompt && (
                    <button
                      type="button"
                      className="kb-retry-btn"
                      onClick={() => void sendMessage(lastFailedPrompt, true)}
                    >
                      Retry
                    </button>
                  )}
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
              data-testid="chat-input"
              className="kb-input"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              placeholder="Ask about plans, billing, or your order…"
              aria-label="Message Kitebase Support"
              autoComplete="off"
            />
            <button
              type="submit"
              data-testid="chat-send"
              className="kb-send-btn"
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
