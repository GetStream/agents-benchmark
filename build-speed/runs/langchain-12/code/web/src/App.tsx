import { FormEvent, KeyboardEvent, useEffect, useRef, useState } from 'react';
import { MarkdownMessage } from './MarkdownMessage';

declare global {
  interface Window {
    __KITEBASE_BACKEND_URL__?: string;
  }
}

interface Message {
  id: string;
  role: 'user' | 'assistant';
  content: string;
}

interface StarterPrompt {
  eyebrow: string;
  prompt: string;
}

const STARTER_PROMPTS: StarterPrompt[] = [
  {
    eyebrow: 'PLANS & BILLING',
    prompt: 'Compare Kitebase Free, Team, and Business plans',
  },
  {
    eyebrow: 'KITEBASE SCRIBE',
    prompt: 'What comes in the box with the Kitebase Scribe?',
  },
  {
    eyebrow: 'ORDER TRACKING',
    prompt: 'How do I track my Scribe order?',
  },
];

function getBackendUrl(): string {
  const fromWindow = window.__KITEBASE_BACKEND_URL__;
  if (fromWindow && fromWindow.trim()) {
    return fromWindow.trim().replace(/\/+$/, '');
  }
  const fromEnv = import.meta.env.VITE_BACKEND_URL as string | undefined;
  if (fromEnv && fromEnv.trim()) {
    return fromEnv.trim().replace(/\/+$/, '');
  }
  return 'http://localhost:8080';
}

function makeId(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
}

function BrandKiteIcon({ size = 20, inverted = false }: { size?: number; inverted?: boolean }) {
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
      className="starter-chevron"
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
}

export default function App() {
  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState('');
  const [isThinking, setIsThinking] = useState(false);
  const [errorInfo, setErrorInfo] = useState<{ message: string; retryPrompt: string } | null>(null);
  const [sessionId, setSessionId] = useState<string>(() => makeId());

  const sessionRef = useRef(sessionId);
  sessionRef.current = sessionId;

  const abortRef = useRef<AbortController | null>(null);
  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: 'smooth', block: 'end' });
  }, [messages, isThinking, errorInfo]);

  async function sendMessage(rawText: string, options?: { isRetry?: boolean }) {
    const text = rawText.trim();
    if (!text || isThinking) return;

    const currentSession = sessionRef.current;
    setErrorInfo(null);

    if (!options?.isRetry) {
      setMessages((prev) => [...prev, { id: makeId(), role: 'user', content: text }]);
      setDraft('');
    }

    setIsThinking(true);
    const controller = new AbortController();
    abortRef.current = controller;

    try {
      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ message: text, session_id: currentSession }),
        signal: controller.signal,
      });

      if (!response.ok) {
        throw new Error(`Request failed (${response.status})`);
      }

      const data = (await response.json()) as { reply?: string };
      if (sessionRef.current !== currentSession) return;

      const replyText = (data.reply ?? '').trim();
      if (!replyText) {
        throw new Error('Empty response from support agent');
      }

      setMessages((prev) => [
        ...prev,
        { id: makeId(), role: 'assistant', content: replyText },
      ]);
    } catch (err) {
      if ((err as Error)?.name === 'AbortError') return;
      if (sessionRef.current !== currentSession) return;
      setErrorInfo({
        message: 'Could not reach Kitebase Support. Please try again.',
        retryPrompt: text,
      });
    } finally {
      if (sessionRef.current === currentSession) {
        setIsThinking(false);
        abortRef.current = null;
      }
    }
  }

  function handleSubmit(e: FormEvent) {
    e.preventDefault();
    void sendMessage(draft);
  }

  function handleKeyDown(e: KeyboardEvent<HTMLInputElement>) {
    if (e.key === 'Enter' && !e.shiftKey) {
      e.preventDefault();
      void sendMessage(draft);
    }
  }

  function handleNewChat() {
    abortRef.current?.abort();
    abortRef.current = null;
    const nextSession = makeId();
    sessionRef.current = nextSession;
    setSessionId(nextSession);
    setMessages([]);
    setDraft('');
    setIsThinking(false);
    setErrorInfo(null);
    inputRef.current?.focus();
  }

  const isEmpty = messages.length === 0 && !isThinking && !errorInfo;
  const canSend = draft.trim().length > 0 && !isThinking;

  return (
    <div className="app-shell">
      <header className="header-bar">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge-sm">
              <BrandKiteIcon size={19} />
            </div>
            <div className="header-titles">
              <h1 className="header-title">Kitebase Support</h1>
              <div className="header-status">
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

      <main className="canvas-scroll">
        <div className={`canvas-inner ${isEmpty ? 'canvas-inner--empty' : ''}`}>
          {isEmpty ? (
            <section className="empty-state" aria-label="Welcome">
              <div className="brand-badge-hero">
                <BrandKiteIcon size={29} />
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
                    <ChevronRightIcon />
                  </button>
                ))}
              </div>
            </section>
          ) : (
            <div className="thread">
              {messages.map((msg) =>
                msg.role === 'user' ? (
                  <div key={msg.id} className="message-row message-row--user">
                    <div className="user-bubble">{msg.content}</div>
                  </div>
                ) : (
                  <div key={msg.id} className="message-row message-row--assistant">
                    <div className="assistant-avatar" aria-hidden="true">
                      <BrandKiteIcon size={15} inverted />
                    </div>
                    <div className="assistant-column">
                      <span className="sender-label">Kitebase Support</span>
                      <div className="assistant-bubble" data-testid="assistant-message">
                        <MarkdownMessage content={msg.content} />
                      </div>
                    </div>
                  </div>
                )
              )}

              {isThinking && (
                <div className="message-row message-row--thinking" aria-live="polite">
                  <div className="assistant-avatar assistant-avatar--inline" aria-hidden="true">
                    <BrandKiteIcon size={15} inverted />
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

              {errorInfo && (
                <div className="message-row message-row--assistant">
                  <div className="assistant-avatar assistant-avatar--inline" aria-hidden="true">
                    <BrandKiteIcon size={15} inverted />
                  </div>
                  <div className="error-card" role="alert">
                    <p className="error-text">{errorInfo.message}</p>
                    <button
                      type="button"
                      className="retry-btn"
                      onClick={() => void sendMessage(errorInfo.retryPrompt, { isRetry: true })}
                    >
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
