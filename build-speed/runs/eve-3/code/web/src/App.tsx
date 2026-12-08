import React, { useEffect, useRef, useState } from "react";
import { MarkdownBody } from "./Markdown";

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
  const fromConfig = window.__KITEBASE_CONFIG__?.backendUrl?.trim();
  if (fromConfig) {
    return fromConfig.replace(/\/+$/, "");
  }
  return "";
}

function KiteMark({ inverted = false, size = 18 }: { inverted?: boolean; size?: number }) {
  return (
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
    >
      <path
        d="M6.25 3.75L10.5 8L6.25 12.25"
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
      width="16"
      height="16"
      viewBox="0 0 16 16"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M8 12.75V3.5M8 3.5L3.75 7.75M8 3.5L12.25 7.75"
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
  const [draft, setDraft] = useState("");
  const [isThinking, setIsThinking] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [lastPrompt, setLastPrompt] = useState<string | null>(null);

  const sessionIdRef = useRef<string | null>(null);
  const requestSeqRef = useRef(0);
  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, isThinking, errorMsg]);

  async function dispatchPrompt(promptText: string, appendUserBubble: boolean) {
    const trimmed = promptText.trim();
    if (!trimmed || isThinking) return;

    const seq = ++requestSeqRef.current;
    setErrorMsg(null);
    setLastPrompt(trimmed);
    setIsThinking(true);

    if (appendUserBubble) {
      setMessages((prev) => [
        ...prev,
        { id: `u-${Date.now()}-${seq}`, role: "user", content: trimmed },
      ]);
    }

    try {
      const headers: Record<string, string> = {
        "Content-Type": "application/json",
        "X-Keep-Session": "1",
      };
      if (sessionIdRef.current) {
        headers["X-Session-Id"] = sessionIdRef.current;
      }

      const res = await fetch(`${getBackendUrl()}/chat`, {
        method: "POST",
        headers,
        body: JSON.stringify({ message: trimmed }),
      });

      if (seq !== requestSeqRef.current) return;

      const returnedSessionId = res.headers.get("X-Session-Id");
      if (returnedSessionId) {
        sessionIdRef.current = returnedSessionId;
      }

      if (!res.ok) {
        throw new Error(`Request failed (${res.status})`);
      }

      const data = (await res.json()) as { reply?: string };
      if (typeof data.reply !== "string" || !data.reply.trim()) {
        throw new Error("Empty reply from support agent");
      }

      setMessages((prev) => [
        ...prev,
        { id: `a-${Date.now()}-${seq}`, role: "assistant", content: data.reply! },
      ]);
    } catch {
      if (seq !== requestSeqRef.current) return;
      setErrorMsg("We couldn't reach Kitebase Support. Please try again.");
    } finally {
      if (seq === requestSeqRef.current) {
        setIsThinking(false);
      }
    }
  }

  function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    const text = draft.trim();
    if (!text || isThinking) return;
    setDraft("");
    void dispatchPrompt(text, true);
  }

  function handleStarterClick(prompt: string) {
    if (isThinking) return;
    setDraft("");
    void dispatchPrompt(prompt, true);
  }

  function handleNewChat() {
    if (messages.length === 0 && !isThinking && !errorMsg) return;
    requestSeqRef.current++;
    sessionIdRef.current = null;
    setMessages([]);
    setDraft("");
    setIsThinking(false);
    setErrorMsg(null);
    setLastPrompt(null);
    inputRef.current?.focus();
  }

  function handleRetry() {
    if (!lastPrompt || isThinking) return;
    void dispatchPrompt(lastPrompt, false);
  }

  const isEmpty = messages.length === 0 && !isThinking && !errorMsg;
  const canSend = draft.trim().length > 0 && !isThinking;

  return (
    <div className="kb-shell">
      <header className="kb-header">
        <div className="kb-header-inner">
          <div className="kb-brand">
            <div className="kb-badge-header">
              <KiteMark size={19} />
            </div>
            <div className="kb-brand-text">
              <h1 className="kb-title">Kitebase Support</h1>
              <div className="kb-status">
                <span className="kb-online-dot" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>

          <button
            type="button"
            className="kb-new-chat"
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
              <KiteMark size={28} />
            </div>
            <h2 className="kb-empty-heading">How can we help?</h2>
            <p className="kb-empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an
              order.
            </p>
            <div className="kb-starters">
              {STARTER_PROMPTS.map((item) => (
                <button
                  key={item.category}
                  type="button"
                  className="kb-starter-card"
                  data-testid="starter-prompt"
                  onClick={() => handleStarterClick(item.prompt)}
                >
                  <div className="kb-starter-copy">
                    <span className="kb-starter-eyebrow">{item.category}</span>
                    <span className="kb-starter-prompt">{item.prompt}</span>
                  </div>
                  <span className="kb-starter-chevron">
                    <ChevronRight />
                  </span>
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="kb-thread">
            {messages.map((msg) =>
              msg.role === "user" ? (
                <div key={msg.id} className="kb-row-user">
                  <div className="kb-bubble-user">{msg.content}</div>
                </div>
              ) : (
                <div key={msg.id} className="kb-row-assistant">
                  <div className="kb-avatar">
                    <KiteMark inverted size={14} />
                  </div>
                  <div className="kb-assistant-col">
                    <div className="kb-sender-label">Kitebase Support</div>
                    <div
                      className="kb-bubble-assistant"
                      data-testid="assistant-message"
                    >
                      <MarkdownBody content={msg.content} />
                    </div>
                  </div>
                </div>
              ),
            )}

            {isThinking && (
              <div className="kb-row-assistant kb-row-thinking">
                <div className="kb-avatar kb-avatar-thinking">
                  <KiteMark inverted size={14} />
                </div>
                <div className="kb-thinking-pill" role="status" aria-live="polite">
                  <span className="kb-dots" aria-hidden="true">
                    <span className="kb-dot" />
                    <span className="kb-dot" />
                    <span className="kb-dot" />
                  </span>
                  <span className="kb-thinking-text">Thinking…</span>
                </div>
              </div>
            )}

            {errorMsg && (
              <div className="kb-row-assistant">
                <div className="kb-avatar kb-avatar-thinking">
                  <KiteMark inverted size={14} />
                </div>
                <div className="kb-error-card" role="alert">
                  <span className="kb-error-text">{errorMsg}</span>
                  <button
                    type="button"
                    className="kb-retry-btn"
                    onClick={handleRetry}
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

      <footer className="kb-dock">
        <div className="kb-dock-inner">
          <form className="kb-composer" onSubmit={handleSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="kb-input"
              data-testid="chat-input"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              placeholder="Ask about plans, billing, or your order…"
              autoComplete="off"
            />
            <button
              type="submit"
              className="kb-send-btn"
              data-testid="chat-send"
              disabled={!canSend}
              aria-label="Send message"
            >
              <SendArrowIcon />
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
