import React, { useEffect, useRef, useState } from 'react';
import { MarkdownContent } from './markdown';

interface Message {
  id: string;
  role: 'user' | 'assistant';
  content: string;
}

interface StarterPrompt {
  eyebrow: string;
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
  const configured = window.__KITEBASE_CONFIG__?.backendUrl;
  if (configured && configured.trim()) {
    return configured.replace(/\/+$/, '');
  }
  return 'http://localhost:8080';
}

function createId(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return `${Date.now()}-${Math.random().toString(36).slice(2)}`;
}

function KiteMark({ inverted = false, size = 20 }: { inverted?: boolean; size?: number }) {
  const fill = inverted ? '#1F4E5F' : '#FFFFFF';
  const stroke = inverted ? '#E9F1F4' : '#1F4E5F';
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
      className="starter-chevron"
    >
      <path
        d="M6 3.75L10.25 8L6 12.25"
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
      width="18"
      height="18"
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
  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState('');
  const [isLoading, setIsLoading] = useState(false);
  const [errorText, setErrorText] = useState<string | null>(null);
  const [failedPrompt, setFailedPrompt] = useState<string | null>(null);
  const [conversationId, setConversationId] = useState<string>(() => createId());

  const bottomRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const activeConversationRef = useRef(conversationId);
  activeConversationRef.current = conversationId;

  useEffect(() => {
    bottomRef.current?.scrollIntoView({ behavior: 'smooth', block: 'end' });
  }, [messages, isLoading, errorText]);

  const sendMessage = async (text: string, isRetry = false) => {
    const trimmed = text.trim();
    if (!trimmed || isLoading) {
      return;
    }

    const requestConvId = activeConversationRef.current;
    setErrorText(null);
    setFailedPrompt(null);

    if (!isRetry) {
      setMessages((prev) => [...prev, { id: createId(), role: 'user', content: trimmed }]);
      setDraft('');
    }
    setIsLoading(true);

    try {
      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          message: trimmed,
          conversation_id: requestConvId,
        }),
      });

      if (!response.ok) {
        throw new Error(`Request failed (${response.status})`);
      }

      const data = (await response.json()) as { reply?: string };
      if (!data.reply || !data.reply.trim()) {
        throw new Error('Empty reply received');
      }

      if (activeConversationRef.current !== requestConvId) {
        return;
      }

      setMessages((prev) => [
        ...prev,
        { id: createId(), role: 'assistant', content: data.reply!.trim() },
      ]);
    } catch {
      if (activeConversationRef.current !== requestConvId) {
        return;
      }
      setErrorText('Something went wrong while contacting Kitebase Support. Please try again.');
      setFailedPrompt(trimmed);
    } finally {
      if (activeConversationRef.current === requestConvId) {
        setIsLoading(false);
      }
    }
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    void sendMessage(draft);
  };

  const handleNewChat = () => {
    const nextId = createId();
    activeConversationRef.current = nextId;
    setConversationId(nextId);
    setMessages([]);
    setDraft('');
    setIsLoading(false);
    setErrorText(null);
    setFailedPrompt(null);
    inputRef.current?.focus();
  };

  const isEmpty = messages.length === 0 && !isLoading && !errorText;
  const canSend = draft.trim().length > 0 && !isLoading;

  return (
    <div className="app-shell">
      <header className="header">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge">
              <KiteMark size={19} />
            </div>
            <div className="header-text">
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
          <div className="empty-state">
            <div className="hero-badge">
              <KiteMark size={28} />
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
                  <ChevronRight />
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="thread">
            {messages.map((msg) =>
              msg.role === 'user' ? (
                <div key={msg.id} className="user-row">
                  <div className="user-bubble">{msg.content}</div>
                </div>
              ) : (
                <div key={msg.id} className="assistant-group">
                  <div className="sender-label">Kitebase Support</div>
                  <div className="assistant-row">
                    <div className="assistant-avatar">
                      <KiteMark inverted size={14} />
                    </div>
                    <div className="assistant-bubble" data-testid="assistant-message">
                      <MarkdownContent text={msg.content} />
                    </div>
                  </div>
                </div>
              )
            )}

            {isLoading && (
              <div className="thinking-row">
                <div className="assistant-avatar">
                  <KiteMark inverted size={14} />
                </div>
                <div className="thinking-pill" aria-live="polite">
                  <span className="thinking-dots" aria-hidden="true">
                    <span className="dot" />
                    <span className="dot" />
                    <span className="dot" />
                  </span>
                  <span className="thinking-label">Thinking…</span>
                </div>
              </div>
            )}

            {errorText && (
              <div className="error-row" role="alert">
                <div className="error-card">
                  <p className="error-message">{errorText}</p>
                  {failedPrompt && (
                    <button
                      type="button"
                      className="retry-btn"
                      onClick={() => void sendMessage(failedPrompt, true)}
                    >
                      Retry
                    </button>
                  )}
                </div>
              </div>
            )}

            <div ref={bottomRef} />
          </div>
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
              placeholder="Ask about plans, billing, or your order…"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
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
