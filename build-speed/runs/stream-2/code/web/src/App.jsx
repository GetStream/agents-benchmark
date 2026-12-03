import { useEffect, useRef, useState } from "react";

async function askAgent(message) {
  const response = await fetch("/api/chat", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ message }),
  });
  const body = await response.json().catch(() => ({}));
  if (!response.ok || typeof body.reply !== "string") {
    throw new Error(body.error || `The support agent answered ${response.status}`);
  }
  return body.reply;
}

export function App() {
  const [messages, setMessages] = useState([]);
  const [draft, setDraft] = useState("");
  const [pending, setPending] = useState(0);
  const endRef = useRef(null);

  useEffect(() => {
    endRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, pending]);

  async function send(event) {
    event.preventDefault();
    const text = draft.trim();
    if (!text) return;
    setDraft("");
    setMessages((m) => [...m, { role: "user", text }]);
    setPending((n) => n + 1);
    try {
      const reply = await askAgent(text);
      setMessages((m) => [...m, { role: "assistant", text: reply }]);
    } catch (error) {
      setMessages((m) => [...m, { role: "error", text: `Sorry, something went wrong: ${error.message}` }]);
    } finally {
      setPending((n) => n - 1);
    }
  }

  return (
    <div className="chat">
      <header className="chat-header">Kitebase Support</header>
      <main className="chat-log">
        {messages.length === 0 && (
          <p className="chat-empty">Ask about plans, billing, integrations, the Scribe or your order.</p>
        )}
        {messages.map((message, i) => (
          <div
            key={i}
            className={`bubble bubble-${message.role}`}
            data-testid={message.role === "assistant" ? "assistant-message" : message.role === "user" ? "user-message" : "error-message"}
          >
            {message.text}
          </div>
        ))}
        {pending > 0 && <div className="bubble bubble-typing">Thinking…</div>}
        <div ref={endRef} />
      </main>
      <form className="chat-composer" onSubmit={send}>
        <input
          data-testid="chat-input"
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          placeholder="Type your question…"
          aria-label="Message"
          autoFocus
        />
        <button data-testid="chat-send" type="submit">
          Send
        </button>
      </form>
    </div>
  );
}
