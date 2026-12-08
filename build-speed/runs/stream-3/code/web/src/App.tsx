import React, { useEffect, useRef, useState } from 'react';
import { Markdown } from './Markdown';

declare global {
  interface Window {
    __KITEBASE_CONFIG__?: {
      backendUrl?: string;
    };
  }
}

interface ChatMessage {
  id: string;
  role: 'user' | 'assistant';
  content: string;
}

interface StarterPrompt {
  category: string;
  prompt: string;
}

const STARTER_PROMPTS: StarterPrompt[] = [
  {
    category: 'PLANS & BILLING',
    prompt: 'Compare Kitebase Free, Team, and Business plans',
  },
  {
    category: 'KITEBASE SCRIBE',
    prompt: 'What comes in the box with the Kitebase Scribe?',
  },
  {
    category: 'ORDER TRACKING',
    prompt: 'How do I track my Scribe order?',
  },
];

function getBackendUrl(): string {
  const configured = window.__KITEBASE_CONFIG__?.backendUrl;
  if (configured) return configured.replace(/\/+$/, '');
  const envUrl = (import.meta.env.VITE_BACKEND_URL as string | undefined) || '';
  if (envUrl) return envUrl.replace(/\/+$/, '');
  return 'http://localhost:8080';
}

function makeId(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
}

function KiteMark({ inverted = false, size = 20 }: { inverted?: boolean; size?: number }) {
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
        fill={inverted ? '#1F4E5F' : '#FFFFFF'}
      />
      <path
        d="M12 2.5V21.5M4 10.5H20"
        stroke={inverted ? '#E9F1F4' : '#1F4E5F'}
        strokeWidth="1.35"
        strokeOpacity={inverted ? '0.65' : '0.35'}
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
        strokeWidth="1.6"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function ArrowUpIcon() {
  return (
    <svg
      width="17"
      height="17"
      viewBox="0 0 20 20"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M10 15.5V4.5M10 4.5L5.25 9.25M10 4.5L14.75 9.25"
        stroke="currentColor"
        strokeWidth="2"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

export default function App() {
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [draft, setDraft] = useState('');
  const [isThinking, setIsThinking] = useState(false);
  const [errorState, setErrorState] = useState<{ message: string; prompt: string } | null>(null);
  const [conversationId, setConversationId] = useState<string>(() => makeId());

  const bottomRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const activeRequestIdRef = useRef(0);

  useEffect(() => {
    bottomRef.current?.scrollIntoView({ behavior: 'smooth', block: 'end' });
  }, [messages, isThinking, errorState]);

  async function sendPrompt(rawText: string, isRetry = false) {
    const trimmed = rawText.trim();
    if (!trimmed || isThinking) return;

    const requestId = ++activeRequestIdRef.current;
    const convId = conversationId;

    setErrorState(null);
    if (!isRetry) {
      setDraft('');
      setMessages((prev) => [
        ...prev,
        { id: makeId(), role: 'user', content: trimmed },
      ]);
    }
    setIsThinking(true);

    try {
      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          message: trimmed,
          conversation_id: convId,
        }),
      });

      if (!response.ok) {
        throw new Error(`Request failed (${response.status})`);
      }

      const data = (await response.json()) as { reply?: string; error?: string };
      if (typeof data.reply !== 'string') {
        throw new Error(data.error || 'Empty response from support agent');
      }

      if (activeRequestIdRef.current !== requestId) return;

      setMessages((prev) => [
        ...prev,
        { id: makeId(), role: 'assistant', content: data.reply! },
      ]);
    } catch {
      if (activeRequestIdRef.current !== requestId) return;
      setErrorState({
        message: 'Could not reach Kitebase Support. Please try again.',
        prompt: trimmed,
      });
    } finally {
      if (activeRequestIdRef.current === requestId) {
        setIsThinking(false);
      }
    }
  }

  function handleSubmit(event: React.FormEvent) {
    event.preventDefault();
    void sendPrompt(draft);
  }

  function handleNewChat() {
    if (messages.length === 0 && !isThinking && !errorState) return;
    activeRequestIdRef.current++;
    setMessages([]);
    setDraft('');
    setIsThinking(false);
    setErrorState(null);
    setConversationId(makeId());
    inputRef.current?.focus();
  }

  const isEmpty = messages.length === 0 && !isThinking && !errorState;
  const canSend = draft.trim().length > 0 && !isThinking;

  return (
    <div className="app-shell">
      <header className="header">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge brand-badge-sm">
              <KiteMark size={19} />
            </div>
            <div className="header-meta">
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

      <main className="canvas">
        {isEmpty ? (
          <section className="empty-state">
            <div className="brand-badge brand-badge-hero">
              <KiteMark size={28} />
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
                  onClick={() => void sendPrompt(item.prompt)}
                >
                  <div className="starter-card-text">
                    <span className="starter-eyebrow">{item.category}</span>
                    <span className="starter-prompt">{item.prompt}</span>
                  </div>
                  <span className="starter-chevron">
                    <ChevronRightIcon />
                  </span>
                </button>
              ))}
            </div>
          </section>
        ) : (
          <div className="thread">
            {messages.map((msg) =>
              msg.role === 'user' ? (
                <div key={msg.id} className="user-row">
                  <div className="user-bubble">{msg.content}</div>
                </div>
              ) : (
                <div key={msg.id} className="assistant-row">
                  <div className="assistant-avatar-spacer">
                    <div className="assistant-avatar">
                      <KiteMark inverted size={15} />
                    </div>
                  </div>
                  <div className="assistant-body">
                    <div className="sender-label">Kitebase Support</div>
                    <div className="assistant-bubble" data-testid="assistant-message">
                      <Markdown content={msg.content} />
                    </div>
                  </div>
                </div>
              ),
            )}

            {isThinking && (
              <div className="assistant-row assistant-row-thinking">
                <div className="assistant-avatar">
                  <KiteMark inverted size={15} />
                </div>
                <div className="thinking-pill" aria-live="polite">
                  <span className="thinking-dots" aria-hidden="true">
                    <span className="thinking-dot" />
                    <span className="thinking-dot" />
                    <span className="thinking-dot" />
                  </span>
                  <span className="thinking-text">Thinking…</span>
                </div>
              </div>
            )}

            {errorState && (
              <div className="assistant-row assistant-row-error">
                <div className="assistant-avatar">
                  <KiteMark inverted size={15} />
                </div>
                <div className="error-card" role="alert">
                  <span className="error-message">{errorState.message}</span>
                  <button
                    type="button"
                    className="retry-btn"
                    onClick={() => void sendPrompt(errorState.prompt, true)}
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
