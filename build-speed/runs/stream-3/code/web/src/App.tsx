import { useEffect, useRef, useState, type FormEvent } from 'react'

declare global {
  interface Window {
    KITEBASE_CONFIG?: { backendUrl?: string }
  }
}

type Message = { id: number; role: 'user' | 'assistant' | 'error'; text: string }

const backendUrl = (
  window.KITEBASE_CONFIG?.backendUrl ||
  import.meta.env.VITE_BACKEND_URL ||
  'http://localhost:8080'
).replace(/\/$/, '')

let nextId = 1

export default function App() {
  const [messages, setMessages] = useState<Message[]>([])
  const [input, setInput] = useState('')
  const [pending, setPending] = useState(0)
  const endRef = useRef<HTMLDivElement>(null)

  useEffect(() => {
    endRef.current?.scrollIntoView({ behavior: 'smooth' })
  }, [messages, pending])

  async function send(event?: FormEvent) {
    event?.preventDefault()
    const text = input.trim()
    if (!text) return
    setInput('')
    setMessages((m) => [...m, { id: nextId++, role: 'user', text }])
    setPending((p) => p + 1)
    try {
      const res = await fetch(`${backendUrl}/chat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ message: text }),
      })
      const data = await res.json().catch(() => ({}))
      if (!res.ok || typeof data.reply !== 'string') {
        throw new Error(data.error || `The support service answered ${res.status}`)
      }
      setMessages((m) => [...m, { id: nextId++, role: 'assistant', text: data.reply }])
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err)
      setMessages((m) => [...m, { id: nextId++, role: 'error', text: `Sorry, something went wrong: ${message}` }])
    } finally {
      setPending((p) => p - 1)
    }
  }

  return (
    <div className="chat">
      <header className="chat-header">
        <h1>Kitebase Support</h1>
        <p>Ask about plans, billing, your account, the Scribe, or an order.</p>
      </header>
      <main className="chat-log" aria-live="polite">
        {messages.length === 0 && (
          <div className="chat-empty">Hi! How can we help you today?</div>
        )}
        {messages.map((m) => (
          <div key={m.id} className={`bubble-row ${m.role}`}>
            {m.role === 'assistant' ? (
              <div className="bubble assistant" data-testid="assistant-message">
                {m.text}
              </div>
            ) : (
              <div className={`bubble ${m.role}`} data-testid={m.role === 'user' ? 'user-message' : 'error-message'}>
                {m.text}
              </div>
            )}
          </div>
        ))}
        {pending > 0 && (
          <div className="bubble-row assistant">
            <div className="bubble typing" aria-label="Agent is typing">
              <span />
              <span />
              <span />
            </div>
          </div>
        )}
        <div ref={endRef} />
      </main>
      <form className="chat-composer" onSubmit={send}>
        <input
          data-testid="chat-input"
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder="Type your question…"
          aria-label="Message"
          autoFocus
        />
        <button data-testid="chat-send" type="submit" disabled={!input.trim()}>
          Send
        </button>
      </form>
    </div>
  )
}
