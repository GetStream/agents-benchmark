import { useEffect, useRef, useState, type FormEvent } from 'react'
import './App.css'

declare global {
  interface Window {
    KITEBASE_BACKEND_URL?: string
  }
}

type Message = { id: number; role: 'user' | 'assistant' | 'error'; text: string }

const backendURL = (window.KITEBASE_BACKEND_URL || import.meta.env.VITE_BACKEND_URL || '').replace(/\/+$/, '')

let nextId = 0

export default function App() {
  const [messages, setMessages] = useState<Message[]>([])
  const [input, setInput] = useState('')
  const [pending, setPending] = useState(false)
  const endRef = useRef<HTMLDivElement>(null)

  useEffect(() => {
    endRef.current?.scrollIntoView({ behavior: 'smooth' })
  }, [messages, pending])

  async function send(event?: FormEvent) {
    event?.preventDefault()
    const text = input.trim()
    if (!text || pending) return
    setInput('')
    setMessages((m) => [...m, { id: nextId++, role: 'user', text }])
    setPending(true)
    try {
      const response = await fetch(`${backendURL}/chat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ message: text }),
      })
      const body = await response.json().catch(() => ({}))
      if (!response.ok || typeof body.reply !== 'string') {
        throw new Error(body.error || `HTTP ${response.status}`)
      }
      setMessages((m) => [...m, { id: nextId++, role: 'assistant', text: body.reply }])
    } catch (err) {
      const reason = err instanceof Error ? err.message : String(err)
      setMessages((m) => [...m, { id: nextId++, role: 'error', text: `Sorry, something went wrong (${reason}).` }])
    } finally {
      setPending(false)
    }
  }

  return (
    <div className="app">
      <header>
        <h1>Kitebase Support</h1>
        <p>Ask about plans, billing, integrations, the Scribe, or your order.</p>
      </header>
      <main className="messages">
        {messages.map((m) => (
          <div key={m.id} className={`message ${m.role}`}>
            {m.role === 'assistant' ? (
              <div data-testid="assistant-message">{m.text}</div>
            ) : (
              <div data-testid={m.role === 'user' ? 'user-message' : 'error-message'}>{m.text}</div>
            )}
          </div>
        ))}
        {pending && <div className="message assistant typing">Thinking…</div>}
        <div ref={endRef} />
      </main>
      <form className="composer" onSubmit={send}>
        <input
          data-testid="chat-input"
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder="Type your question…"
          aria-label="Message"
          autoFocus
        />
        <button data-testid="chat-send" type="submit" disabled={pending || !input.trim()}>
          Send
        </button>
      </form>
    </div>
  )
}
