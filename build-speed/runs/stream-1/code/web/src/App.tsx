import { useEffect, useRef, useState, type FormEvent } from 'react'

type Message = { role: 'user' | 'assistant'; text: string; failed?: boolean }

// The page's own server forwards /api/chat to the Go backend at BACKEND_URL.
const CHAT_URL = '/api/chat'

export default function App() {
  const [messages, setMessages] = useState<Message[]>([])
  const [draft, setDraft] = useState('')
  const [sending, setSending] = useState(false)
  const bottom = useRef<HTMLDivElement>(null)

  useEffect(() => {
    bottom.current?.scrollIntoView({ behavior: 'smooth' })
  }, [messages, sending])

  async function send(event?: FormEvent) {
    event?.preventDefault()
    const text = draft.trim()
    if (!text || sending) return
    const history = messages
      .filter((message) => !message.failed)
      .map(({ role, text }) => ({ role, text }))
    setMessages((current) => [...current, { role: 'user', text }])
    setDraft('')
    setSending(true)
    try {
      const response = await fetch(CHAT_URL, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ message: text, history }),
      })
      const body = await response.json().catch(() => ({}))
      if (!response.ok || typeof body.reply !== 'string') {
        throw new Error(body.error ?? `HTTP ${response.status}`)
      }
      setMessages((current) => [...current, { role: 'assistant', text: body.reply }])
    } catch {
      setMessages((current) => [
        ...current,
        { role: 'assistant', text: 'Sorry, something went wrong. Please try again.', failed: true },
      ])
    } finally {
      setSending(false)
    }
  }

  return (
    <div className="chat">
      <header className="chat-header">
        <h1>Kitebase Support</h1>
        <p>Ask about plans, billing, the Scribe tablet or your order.</p>
      </header>
      <main className="chat-messages">
        {messages.length === 0 && (
          <p className="chat-empty">Hi! How can we help you today?</p>
        )}
        {messages.map((message, index) =>
          message.role === 'assistant' ? (
            <div key={index} className="bubble assistant" data-testid="assistant-message">
              {message.text}
            </div>
          ) : (
            <div key={index} className="bubble user" data-testid="user-message">
              {message.text}
            </div>
          ),
        )}
        {sending && <div className="bubble assistant typing">Typing…</div>}
        <div ref={bottom} />
      </main>
      <form className="chat-form" onSubmit={send}>
        <input
          data-testid="chat-input"
          value={draft}
          onChange={(event) => setDraft(event.target.value)}
          placeholder="Type your question…"
          aria-label="Message"
          autoFocus
        />
        <button data-testid="chat-send" type="submit" disabled={sending || !draft.trim()}>
          Send
        </button>
      </form>
    </div>
  )
}
