import React, { useEffect, useRef, useState } from 'react';
import { MarkdownContent } from './markdown';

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
  const fromConfig = window.__KITEBASE_CONFIG__?.backendUrl;
  if (fromConfig) {
    return fromConfig.replace(/\/+$/, '');
  }
  return 'http://localhost:8080';
}

function KiteMark({ size, inverted = false }: { size: number; inverted?: boolean }) {
  const fill = inverted ? '#1F4E5F' : '#FFFFFF';
  const stroke = inverted ? '#E9F1F4' : '#1F4E5F';
  const strokeOpacity = inverted ? '0.65' : '0.35';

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
        d="M8 12.75V3.25M8 3.25L4 7.25M8 3.25L12 7.25"
        stroke="#FFFFFF"
        strokeWidth="1.85"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

export default function App() {
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [draft, setDraft] = useState('');
  const [isLoading, setIsLoading] = useState(false);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [lastFailedPrompt, setLastFailedPrompt] = useState<string | null>(null);

  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const abortRef = useRef<AbortController | null>(null);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: 'smooth' });
  }, [messages, isLoading, errorMessage]);

  const sendMessage = async (rawText: string, appendUser = true) => {
    const text = rawText.trim();
    if (!text || isLoading) return;

    setErrorMessage(null);
    setLastFailedPrompt(null);

    if (appendUser) {
      const userMsg: ChatMessage = {
        id: `user-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
        role: 'user',
        content: text,
      };
      setMessages((prev) => [...prev, userMsg]);
      setDraft('');
    }

    setIsLoading(true);
    const controller = new AbortController();
    abortRef.current = controller;

    try {
      const res = await fetch(`${getBackendUrl()}/chat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ message: text }),
        signal: controller.signal,
      });

      if (!res.ok) {
        throw new Error(`Request failed (${res.status})`);
      }

      const data = (await res.json()) as { reply?: string };
      const replyText = (data.reply ?? '').trim();
      if (!replyText) {
        throw new Error('Empty response from support agent');
      }

      const assistantMsg: ChatMessage = {
        id: `asst-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
        role: 'assistant',
        content: replyText,
      };
      setMessages((prev) => [...prev, assistantMsg]);
    } catch (err) {
      if ((err as Error).name === 'AbortError') {
        return;
      }
      setErrorMessage('Could not reach Kitebase Support. Please try again.');
      setLastFailedPrompt(text);
    } finally {
      setIsLoading(false);
      abortRef.current = null;
    }
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    void sendMessage(draft, true);
  };

  const handleNewChat = () => {
    abortRef.current?.abort();
    setMessages([]);
    setDraft('');
    setIsLoading(false);
    setErrorMessage(null);
    setLastFailedPrompt(null);
    inputRef.current?.focus();
  };

  const canSend = draft.trim().length > 0 && !isLoading;
  const isEmpty = messages.length === 0 && !isLoading && !errorMessage;

  return (
    <div className="app-shell">
      <header className="header">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge">
              <KiteMark size={20} />
            </div>
            <div className="header-meta">
              <span className="header-title">Kitebase Support</span>
              <span className="header-status">
                <span className="status-dot" />
                <span>Online · Docs &amp; Scribe help</span>
              </span>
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
        {isEmpty ? (
          <div className="empty-state">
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
                  key={item.eyebrow}
                  type="button"
                  className="starter-card"
                  data-testid="starter-prompt"
                  onClick={() => void sendMessage(item.prompt, true)}
                >
                  <span className="starter-text">
                    <span className="starter-eyebrow">{item.eyebrow}</span>
                    <span className="starter-prompt">{item.prompt}</span>
                  </span>
                  <span className="starter-chevron">
                    <ChevronRight />
                  </span>
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="thread-container">
            {messages.map((msg) =>
              msg.role === 'user' ? (
                <div key={msg.id} className="message-row-user">
                  <div className="user-bubble">{msg.content}</div>
                </div>
              ) : (
                <div key={msg.id} className="message-row-assistant">
                  <div className="assistant-avatar">
                    <KiteMark size={16} inverted />
                  </div>
                  <div className="assistant-col">
                    <span className="sender-label">Kitebase Support</span>
                    <div className="assistant-bubble" data-testid="assistant-message">
                      <MarkdownContent content={msg.content} />
                    </div>
                  </div>
                </div>
              ),
            )}

            {isLoading && (
              <div className="thinking-row">
                <div className="assistant-avatar">
                  <KiteMark size={16} inverted />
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
              <div className="error-card" role="alert">
                <span>{errorMessage}</span>
                {lastFailedPrompt && (
                  <button
                    type="button"
                    className="retry-btn"
                    onClick={() => void sendMessage(lastFailedPrompt, false)}
                  >
                    Retry
                  </button>
                )}
              </div>
            )}

            <div ref={threadEndRef} />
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
              placeholder="Ask about plans, billing, or your order…"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              disabled={isLoading}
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
          <div className="footer-caption">
            AI support · Answers from Kitebase docs &amp; live order status
          </div>
        </div>
      </footer>
    </div>
  );
}
