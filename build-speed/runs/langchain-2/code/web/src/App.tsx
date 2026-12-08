import React, { useEffect, useRef, useState } from 'react';
import { MarkdownContent } from './markdown';

interface Message {
  id: string;
  role: 'user' | 'assistant';
  content: string;
}

interface StarterPrompt {
  category: string;
  prompt: string;
}

declare global {
  interface Window {
    __KITEBASE_CONFIG__?: {
      backendUrl?: string;
    };
  }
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
  if (configured && configured.trim()) {
    return configured.replace(/\/+$/, '');
  }
  const viteUrl = (import.meta as { env?: Record<string, string> }).env?.VITE_BACKEND_URL;
  if (viteUrl && viteUrl.trim()) {
    return viteUrl.replace(/\/+$/, '');
  }
  return 'http://localhost:8080';
}

const KiteMark: React.FC<{ size: number; inverted?: boolean }> = ({ size, inverted = false }) => (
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

const ChevronRight: React.FC = () => (
  <svg
    className="starter-chevron"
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

const UpArrow: React.FC = () => (
  <svg
    width="18"
    height="18"
    viewBox="0 0 18 18"
    fill="none"
    xmlns="http://www.w3.org/2000/svg"
    aria-hidden="true"
  >
    <path
      d="M9 14V4M9 4L4.75 8.25M9 4L13.25 8.25"
      stroke="currentColor"
      strokeWidth="1.9"
      strokeLinecap="round"
      strokeLinejoin="round"
    />
  </svg>
);

export const App: React.FC = () => {
  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState('');
  const [isThinking, setIsThinking] = useState(false);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [lastPrompt, setLastPrompt] = useState<string | null>(null);

  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const abortRef = useRef<AbortController | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: 'smooth', block: 'end' });
  }, [messages, isThinking, errorMessage]);

  const sendMessage = async (rawText: string, appendUser = true) => {
    const text = rawText.trim();
    if (!text || isThinking) return;

    if (appendUser) {
      const userMsg: Message = {
        id: `u-${Date.now()}-${Math.random().toString(36).slice(2)}`,
        role: 'user',
        content: text,
      };
      setMessages((prev) => [...prev, userMsg]);
    }

    setDraft('');
    setErrorMessage(null);
    setLastPrompt(text);
    setIsThinking(true);

    const controller = new AbortController();
    abortRef.current = controller;

    try {
      const resp = await fetch(`${getBackendUrl()}/chat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ message: text }),
        signal: controller.signal,
      });

      if (!resp.ok) {
        throw new Error(`Request failed (${resp.status})`);
      }

      const data = (await resp.json()) as { reply?: string };
      if (!data.reply || typeof data.reply !== 'string') {
        throw new Error('Empty response from support server');
      }

      const assistantMsg: Message = {
        id: `a-${Date.now()}-${Math.random().toString(36).slice(2)}`,
        role: 'assistant',
        content: data.reply,
      };
      setMessages((prev) => [...prev, assistantMsg]);
    } catch (err) {
      if ((err as Error).name === 'AbortError') {
        return;
      }
      setErrorMessage('Could not reach Kitebase Support. Please try again.');
    } finally {
      if (abortRef.current === controller) {
        abortRef.current = null;
      }
      setIsThinking(false);
    }
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    void sendMessage(draft, true);
  };

  const handleNewChat = () => {
    abortRef.current?.abort();
    abortRef.current = null;
    setMessages([]);
    setDraft('');
    setIsThinking(false);
    setErrorMessage(null);
    setLastPrompt(null);
    inputRef.current?.focus();
  };

  const handleRetry = () => {
    if (lastPrompt) {
      void sendMessage(lastPrompt, false);
    }
  };

  const isEmpty = messages.length === 0 && !isThinking && !errorMessage;
  const canSend = draft.trim().length > 0 && !isThinking;

  return (
    <div className="app-shell">
      <header className="app-header">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge">
              <KiteMark size={20} />
            </div>
            <div className="header-title-group">
              <div className="header-title">Kitebase Support</div>
              <div className="header-status">
                <span className="online-dot" aria-hidden="true" />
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
          <section className="empty-state">
            <div className="hero-badge">
              <KiteMark size={30} />
            </div>
            <h1 className="empty-heading">How can we help?</h1>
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
                  <span className="starter-text">
                    <span className="starter-eyebrow">{item.category}</span>
                    <span className="starter-prompt">{item.prompt}</span>
                  </span>
                  <ChevronRight />
                </button>
              ))}
            </div>
          </section>
        ) : (
          <section className="thread-inner" aria-live="polite">
            {messages.map((msg) =>
              msg.role === 'user' ? (
                <div key={msg.id} className="user-row">
                  <div className="user-bubble">{msg.content}</div>
                </div>
              ) : (
                <div key={msg.id} className="assistant-row">
                  <div className="assistant-avatar assistant-avatar--aligned">
                    <KiteMark size={15} inverted />
                  </div>
                  <div className="assistant-col">
                    <div className="sender-label">Kitebase Support</div>
                    <div className="assistant-bubble" data-testid="assistant-message">
                      <MarkdownContent content={msg.content} />
                    </div>
                  </div>
                </div>
              ),
            )}

            {isThinking && (
              <div className="thinking-row">
                <div className="assistant-avatar">
                  <KiteMark size={15} inverted />
                </div>
                <div className="thinking-pill">
                  <span className="thinking-dots" aria-hidden="true">
                    <span />
                    <span />
                    <span />
                  </span>
                  <span>Thinking…</span>
                </div>
              </div>
            )}

            {errorMessage && (
              <div className="assistant-row">
                <div className="assistant-avatar">
                  <KiteMark size={15} inverted />
                </div>
                <div className="error-card" role="alert">
                  <span>{errorMessage}</span>
                  <button type="button" className="retry-btn" onClick={handleRetry}>
                    Retry
                  </button>
                </div>
              </div>
            )}

            <div ref={threadEndRef} />
          </section>
        )}
      </main>

      <footer className="composer-dock">
        <div className="composer-inner">
          <form className="composer-form" onSubmit={handleSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="composer-input"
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
              <UpArrow />
            </button>
          </form>
          <p className="composer-footer">
            AI support · Answers from Kitebase docs &amp; live order status
          </p>
        </div>
      </footer>
    </div>
  );
};
