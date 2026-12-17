import React, { useEffect, useRef, useState } from 'react'
import ReactMarkdown from 'react-markdown'
import remarkGfm from 'remark-gfm'

declare global {
  interface Window {
    __KITEBASE_CONFIG__?: {
      backendUrl?: string
    }
  }
}

interface Message {
  id: string
  role: 'user' | 'assistant'
  content: string
}

interface StarterPrompt {
  eyebrow: string
  prompt: string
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
]

function makeId(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID()
  }
  return `${Date.now()}-${Math.random().toString(36).slice(2)}`
}

function getBackendUrl(): string {
  const fromWindow = window.__KITEBASE_CONFIG__?.backendUrl?.trim()
  if (fromWindow) return fromWindow.replace(/\/+$/, '')
  const fromEnv = (import.meta.env.VITE_BACKEND_URL as string | undefined)?.trim()
  if (fromEnv) return fromEnv.replace(/\/+$/, '')
  return 'http://localhost:8080'
}

/**
 * Autolink bare emails and kitebase.example/... paths that are not already inside
 * markdown links or inline code spans, so support prose renders crisp clickable links.
 */
function preprocessMarkdown(raw: string): string {
  // Split by inline code spans (`...`) and existing markdown links ([...](...)) so we don't touch them.
  const parts = raw.split(/(`[^`]+`|\[[^\]]+\]\([^)]+\))/g)
  return parts
    .map((part, idx) => {
      if (idx % 2 === 1) return part
      // Bare email addresses (not preceded by mailto: or /)
      let out = part.replace(
        /(?<![:/\w.-])([a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,})(?!\))/g,
        '[$1](mailto:$1)',
      )
      // Bare kitebase.example/... links not already prefixed with http(s)://
      out = out.replace(
        /(?<![/@\w.-])(kitebase\.example(?:\/[a-zA-Z0-9._~:/?#[\]@!$&'()*+,;=-]*)?)/g,
        (match) => {
          const trimmed = match.replace(/[.,;:!?)]+$/, '')
          const trailing = match.slice(trimmed.length)
          return `[${trimmed}](https://${trimmed})${trailing}`
        },
      )
      return out
    })
    .join('')
}

function KiteMark({ inverted = false, size = 20 }: { inverted?: boolean; size?: number }) {
  const fill = inverted ? '#1F4E5F' : '#FFFFFF'
  const stroke = inverted ? '#E9F1F4' : '#1F4E5F'
  const strokeOpacity = inverted ? 0.65 : 0.35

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
  )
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
  )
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
  )
}

export default function App() {
  const [messages, setMessages] = useState<Message[]>([])
  const [draft, setDraft] = useState('')
  const [isLoading, setIsLoading] = useState(false)
  const [errorState, setErrorState] = useState<{ message: string; lastPrompt: string } | null>(null)
  const [sessionId, setSessionId] = useState<string>(() => makeId())

  const backendUrlRef = useRef<string>(getBackendUrl())
  const threadEndRef = useRef<HTMLDivElement | null>(null)
  const inputRef = useRef<HTMLInputElement | null>(null)
  const requestGenRef = useRef<number>(0)

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: 'smooth', block: 'end' })
  }, [messages, isLoading, errorState])

  async function sendMessage(rawText: string, isRetry = false) {
    const trimmed = rawText.trim()
    if (!trimmed || isLoading) return

    const currentGen = ++requestGenRef.current
    setErrorState(null)

    if (!isRetry) {
      const userMsg: Message = { id: makeId(), role: 'user', content: trimmed }
      setMessages((prev) => [...prev, userMsg])
      setDraft('')
    }

    setIsLoading(true)

    try {
      const resp = await fetch(`${backendUrlRef.current}/chat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          message: trimmed,
          session_id: sessionId,
        }),
      })

      if (!resp.ok) {
        throw new Error(`Support service returned ${resp.status}. Please try again.`)
      }

      const data = (await resp.json()) as { reply?: string }
      const replyText = (data.reply ?? '').trim()
      if (!replyText) {
        throw new Error('Received an empty response. Please try again.')
      }

      // Ignore response if user started a new chat while request was in flight
      if (requestGenRef.current !== currentGen) return

      const assistantMsg: Message = {
        id: makeId(),
        role: 'assistant',
        content: replyText,
      }
      setMessages((prev) => [...prev, assistantMsg])
    } catch (err) {
      if (requestGenRef.current !== currentGen) return
      const errMsg =
        err instanceof Error && err.message
          ? err.message
          : 'Something went wrong reaching Kitebase Support.'
      setErrorState({ message: errMsg, lastPrompt: trimmed })
    } finally {
      if (requestGenRef.current === currentGen) {
        setIsLoading(false)
      }
    }
  }

  function handleFormSubmit(e: React.FormEvent) {
    e.preventDefault()
    void sendMessage(draft)
  }

  function handleNewChat() {
    if (messages.length === 0 && !errorState && !isLoading) return
    requestGenRef.current += 1
    setMessages([])
    setDraft('')
    setIsLoading(false)
    setErrorState(null)
    setSessionId(makeId())
    inputRef.current?.focus()
  }

  const canSend = draft.trim().length > 0 && !isLoading
  const isThreadEmpty = messages.length === 0 && !isLoading && !errorState

  return (
    <div className="app-shell">
      <header className="header-bar">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge">
              <KiteMark size={19} />
            </div>
            <div className="brand-text">
              <h1 className="brand-title">Kitebase Support</h1>
              <div className="brand-status">
                <span className="status-dot" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>

          <button
            type="button"
            className="new-chat-btn"
            data-testid="new-chat"
            disabled={isThreadEmpty}
            onClick={handleNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="chat-canvas">
        {isThreadEmpty ? (
          <section className="empty-state" aria-label="Welcome">
            <div className="hero-badge">
              <KiteMark size={29} />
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
                  <span className="starter-card-copy">
                    <span className="starter-eyebrow">{item.eyebrow}</span>
                    <span className="starter-prompt">{item.prompt}</span>
                  </span>
                  <span className="starter-chevron">
                    <ChevronRightIcon />
                  </span>
                </button>
              ))}
            </div>
          </section>
        ) : (
          <section className="thread-container" aria-label="Conversation">
            {messages.map((msg) =>
              msg.role === 'user' ? (
                <div key={msg.id} className="message-row user-row">
                  <div className="user-bubble">{msg.content}</div>
                </div>
              ) : (
                <div key={msg.id} className="message-row assistant-row">
                  <div className="assistant-grid">
                    <div className="assistant-sender">Kitebase Support</div>
                    <div className="assistant-avatar">
                      <KiteMark inverted size={15} />
                    </div>
                    <div className="assistant-bubble" data-testid="assistant-message">
                      <ReactMarkdown
                        remarkPlugins={[remarkGfm]}
                        components={{
                          a: ({ href, children }) => (
                            <a href={href} target="_blank" rel="noopener noreferrer">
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
              <div className="message-row assistant-row" aria-live="polite">
                <div className="thinking-row">
                  <div className="assistant-avatar">
                    <KiteMark inverted size={15} />
                  </div>
                  <div className="thinking-pill">
                    <span className="thinking-dots" aria-hidden="true">
                      <span className="dot" />
                      <span className="dot" />
                      <span className="dot" />
                    </span>
                    <span className="thinking-label">Thinking…</span>
                  </div>
                </div>
              </div>
            )}

            {errorState && (
              <div className="message-row assistant-row" role="alert">
                <div className="error-card">
                  <p className="error-text">{errorState.message}</p>
                  <button
                    type="button"
                    className="retry-btn"
                    onClick={() => void sendMessage(errorState.lastPrompt, true)}
                  >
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
          <form className="composer-box" onSubmit={handleFormSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="composer-input"
              data-testid="chat-input"
              placeholder="Ask about plans, billing, or your order…"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              disabled={isLoading}
              aria-label="Ask about plans, billing, or your order"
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
  )
}
