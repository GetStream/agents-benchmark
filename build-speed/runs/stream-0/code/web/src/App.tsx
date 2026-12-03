import { useState, type FormEvent } from 'react'

declare global {
  interface Window {
    BACKEND_URL?: string
  }
}

type Message = { role: 'user' | 'assistant' | 'error'; text: string }

const backendURL = (window.BACKEND_URL || import.meta.env.VITE_BACKEND_URL || 'http://localhost:8080').replace(/\/$/, '')

export default function App() {
  const [messages, setMessages] = useState<Message[]>([])
  const [input, setInput] = useState('')
  const [pending, setPending] = useState(false)

  async function send(event?: FormEvent) {
    event?.preventDefault()
    const text = input.trim()
    if (!text || pending) return
    setInput('')
    setMessages((m) => [...m, { role: 'user', text }])
    setPending(true)
    try {
      const response = await fetch(`${backendURL}/chat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ message: text }),
      })
      const body = await response.json()
      if (!response.ok) throw new Error(body.error || `HTTP ${response.status}`)
      setMessages((m) => [...m, { role: 'assistant', text: body.reply }])
    } catch (error) {
      setMessages((m) => [...m, { role: 'error', text: `Something went wrong: ${(error as Error).message}` }])
    } finally {
      setPending(false)
    }
  }

  return (
    <div className="chat">
      <header>Kitebase Support</header>
      <main className="messages">
        {messages.map((m, i) => (
          <div
            key={i}
            className={`message ${m.role}`}
            data-testid={m.role === 'assistant' ? 'assistant-message' : m.role === 'user' ? 'user-message' : 'error-message'}
          >
            {m.text}
          </div>
        ))}
        {pending && <div className="message thinking">Thinking…</div>}
      </main>
      <form className="composer" onSubmit={send}>
        <input
          data-testid="chat-input"
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder="Ask about Kitebase, the Scribe, or an order…"
          autoFocus
        />
        <button data-testid="chat-send" type="submit" disabled={pending || !input.trim()}>
          Send
        </button>
      </form>
    </div>
  )
}
