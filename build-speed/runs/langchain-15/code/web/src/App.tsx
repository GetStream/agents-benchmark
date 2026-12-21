import { FormEvent, useEffect, useRef, useState } from 'react';
import ReactMarkdown from 'react-markdown';
import remarkGfm from 'remark-gfm';

declare global {
  interface Window {
    __KITEBASE_CONFIG__?: {
      backendUrl?: string;
    };
  }
}

interface Message {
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
  const fromWindow = window.__KITEBASE_CONFIG__?.backendUrl;
  if (fromWindow && fromWindow.trim()) {
    return fromWindow.replace(/\/+$/, '');
  }
  const fromEnv = import.meta.env.VITE_BACKEND_URL as string | undefined;
  if (fromEnv && fromEnv.trim()) {
    return fromEnv.replace(/\/+$/, '');
  }
  return 'http://localhost:8080';
}

function makeConversationId(): string {
  if (typeof crypto !== 'undefined' && 'randomUUID' in crypto) {
    return crypto.randomUUID();
  }
  return `${Date.now()}-${Math.random().toString(36).slice(2)}`;
}

/**
 * Linkify bare emails and kitebase.example domains outside markdown links and inline code.
 */
function preprocessMarkdown(text: string): string {
  // Split out inline code spans and existing markdown links so we don't double-link them.
  const tokenPattern = /(`[^`]+`|\[[^\]]+\]\([^)]+\))/g;
  return text
    .split(tokenPattern)
    .map((segment) => {
      if (segment.startsWith('`') || segment.startsWith('[')) {
        return segment;
      }
      // Bare emails
      let out = segment.replace(
        /\b([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})\b/g,
        '[$1](mailto:$1)',
      );
      // Bare kitebase.example URLs without scheme
      out = out.replace(
        /(?<![/@\w])((?:[a-z0-9-]+\.)?kitebase\.example(?:\/[^\s.,);:]*)?)/gi,
        '[$1](https://$1)',
      );
      return out;
    })
    .join('');
}

function KiteMarkPrimary({ size = 20 }: { size?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path d="M12 2.5L20 10.5L12 21.5L4 10.5L12 2.5Z" fill="#FFFFFF" />
      <path
        d="M12 2.5V21.5M4 10.5H20"
        stroke="#1F4E5F"
        strokeWidth="1.35"
        strokeOpacity="0.35"
      />
    </svg>
  );
}

function KiteMarkAvatar({ size = 16 }: { size?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path d="M12 2.5L20 10.5L12 21.5L4 10.5L12 2.5Z" fill="#1F4E5F" />
      <path
        d="M12 2.5V21.5M4 10.5H20"
        stroke="#E9F1F4"
        strokeWidth="1.35"
        strokeOpacity="0.65"
      />
    </svg>
  );
}

function ChevronRightIcon() {
  return (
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
        strokeWidth="1.6"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function UpArrowIcon() {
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
  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState('');
  const [isLoading, setIsLoading] = useState(false);
  const [errorInfo, setErrorInfo] = useState<{ message: string; lastPrompt: string } | null>(null);
  const [conversationId, setConversationId] = useState<string>(() => makeConversationId());

  const bottomRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);
  const abortRef = useRef<AbortController | null>(null);

  useEffect(() => {
    bottomRef.current?.scrollIntoView({ behavior: 'smooth', block: 'end' });
  }, [messages, isLoading, errorInfo]);

  async function sendMessage(rawText: string, isRetry = false) {
    const trimmed = rawText.trim();
    if (!trimmed || isLoading) return;

    setErrorInfo(null);
    if (!isRetry) {
      setMessages((prev) => [
        ...prev,
        { id: `user-${Date.now()}-${Math.random()}`, role: 'user', content: trimmed },
      ]);
      setDraft('');
    }
    setIsLoading(true);

    const controller = new AbortController();
    abortRef.current = controller;

    try {
      const response = await fetch(`${getBackendUrl()}/chat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ message: trimmed, conversation_id: conversationId }),
        signal: controller.signal,
      });

      if (!response.ok) {
        throw new Error(`Request failed (${response.status})`);
      }

      const data = (await response.json()) as { reply?: string };
      const replyText = (data.reply ?? '').trim();
      if (!replyText) {
        throw new Error('Empty response from support agent');
      }

      setMessages((prev) => [
        ...prev,
        {
          id: `assistant-${Date.now()}-${Math.random()}`,
          role: 'assistant',
          content: replyText,
        },
      ]);
    } catch (err) {
      if ((err as Error).name === 'AbortError') {
        return;
      }
      setErrorInfo({
        message: 'Could not reach Kitebase Support. Please try again.',
        lastPrompt: trimmed,
      });
    } finally {
      if (abortRef.current === controller) {
        abortRef.current = null;
      }
      setIsLoading(false);
    }
  }

  function handleSubmit(event: FormEvent) {
    event.preventDefault();
    void sendMessage(draft);
  }

  function handleNewChat() {
    abortRef.current?.abort();
    abortRef.current = null;
    setMessages([]);
    setDraft('');
    setIsLoading(false);
    setErrorInfo(null);
    setConversationId(makeConversationId());
    inputRef.current?.focus();
  }

  const canSend = draft.trim().length > 0 && !isLoading;
  const hasConversation = messages.length > 0 || isLoading || errorInfo !== null;

  return (
    <div className="app-shell">
      <header className="header">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge-sm">
              <KiteMarkPrimary size={20} />
            </div>
            <div className="header-titles">
              <div className="header-title">Kitebase Support</div>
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
            disabled={!hasConversation}
            onClick={handleNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="canvas">
        {!hasConversation ? (
          <section className="empty-state">
            <div className="hero-badge">
              <KiteMarkPrimary size={30} />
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
                  disabled={isLoading}
                  onClick={() => void sendMessage(item.prompt)}
                >
                  <span className="starter-text">
                    <span className="starter-eyebrow">{item.category}</span>
                    <span className="starter-prompt">{item.prompt}</span>
                  </span>
                  <ChevronRightIcon />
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
                <div key={msg.id} className="assistant-group">
                  <div className="sender-label">Kitebase Support</div>
                  <div className="assistant-row">
                    <div className="assistant-avatar">
                      <KiteMarkAvatar size={16} />
                    </div>
                    <div className="assistant-bubble" data-testid="assistant-message">
                      <ReactMarkdown
                        remarkPlugins={[remarkGfm]}
                        components={{
                          a: ({ href, children }) => (
                            <a
                              href={href}
                              target={href?.startsWith('mailto:') ? undefined : '_blank'}
                              rel={href?.startsWith('mailto:') ? undefined : 'noopener noreferrer'}
                            >
                              {children}
                            </a>
                          ),
                        }}
                      >
                        {preprocessMarkdown(msg.content)}
                      </ReactMarkdown>
                    </div>
                  </div>
                </div>
              ),
            )}

            {isLoading && (
              <div className="thinking-row" aria-live="polite">
                <div className="assistant-avatar">
                  <KiteMarkAvatar size={16} />
                </div>
                <div className="thinking-pill">
                  <span className="thinking-dots" aria-hidden="true">
                    <span className="thinking-dot" />
                    <span className="thinking-dot" />
                    <span className="thinking-dot" />
                  </span>
                  <span>Thinking…</span>
                </div>
              </div>
            )}

            {errorInfo && !isLoading && (
              <div className="error-row" role="alert">
                <div className="assistant-avatar">
                  <KiteMarkAvatar size={16} />
                </div>
                <div className="error-card">
                  <span>{errorInfo.message}</span>
                  <button
                    type="button"
                    className="retry-btn"
                    onClick={() => void sendMessage(errorInfo.lastPrompt, true)}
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
              <UpArrowIcon />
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
