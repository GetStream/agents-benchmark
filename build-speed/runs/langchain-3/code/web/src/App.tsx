import { useState, type FormEvent } from 'react'

declare global {
  interface Window {
    KITEBASE_CONFIG?: { backendUrl?: string }
  }
}

type Message = { role: 'user' | 'assistant'; text: string }

const backendUrl = (window.KITEBASE_CONFIG?.backendUrl || 'http://localhost:8080').replace(/\/$/, '')

export default function App() {
  const [messages, setMessages] = useState<Message[]>([])
  const [input, setInput] = useState('')
  const [pending, setPending] = useState(false)

  async function send(e?: FormEvent) {
    e?.preventDefault()
    const text = input.trim()
    if (!text || pending) return
    setInput('')
    setMessages((m) => [...m, { role: 'user', text }])
    setPending(true)
    let reply: string
    try {
      const res = await fetch(`${backendUrl}/chat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ message: text }),
      })
      const data = await res.json()
      reply = res.ok ? data.reply : `Sorry, something went wrong (${data.error ?? res.status}).`
    } catch {
      reply = 'Sorry, I could not reach the support service.'
    }
    setMessages((m) => [...m, { role: 'assistant', text: reply }])
    setPending(false)
  }

  return (
    <div className="chat">
      <header>Kitebase Support</header>
      <main>
        {messages.map((m, i) =>
          m.role === 'assistant' ? (
            <div key={i} className="msg assistant" data-testid="assistant-message">
              {m.text}
            </div>
          ) : (
            <div key={i} className="msg user" data-testid="user-message">
              {m.text}
            </div>
          ),
        )}
        {pending && <div className="msg typing">Thinking...</div>}
      </main>
      <form onSubmit={send}>
        <input
          data-testid="chat-input"
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder="Ask a question..."
          autoFocus
        />
        <button data-testid="chat-send" type="submit" disabled={pending}>
          Send
        </button>
      </form>
    </div>
  )
}
