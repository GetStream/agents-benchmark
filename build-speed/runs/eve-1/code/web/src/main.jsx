import { StrictMode, useEffect, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import "./styles.css";

const BACKEND_URL = (window.KITEBASE_CONFIG?.backendUrl || __BACKEND_URL__).replace(/\/+$/, "");

function App() {
  const [messages, setMessages] = useState([]);
  const [input, setInput] = useState("");
  const [pending, setPending] = useState(false);
  const bottomRef = useRef(null);

  useEffect(() => {
    bottomRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [messages, pending]);

  async function send(event) {
    event.preventDefault();
    const text = input.trim();
    if (!text || pending) return;
    setInput("");
    setMessages((m) => [...m, { role: "user", text }]);
    setPending(true);
    try {
      const response = await fetch(`${BACKEND_URL}/chat`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ message: text }),
      });
      const data = await response.json().catch(() => ({}));
      const reply = response.ok && data.reply ? data.reply : `Sorry, something went wrong (${data.error ?? response.status}).`;
      setMessages((m) => [...m, { role: "assistant", text: reply }]);
    } catch (error) {
      setMessages((m) => [...m, { role: "assistant", text: `Sorry, I couldn't reach support (${error.message}).` }]);
    } finally {
      setPending(false);
    }
  }

  return (
    <div className="app">
      <header>Kitebase Support</header>
      <main>
        {messages.length === 0 && <p className="hint">Ask about plans, billing, the Scribe tablet, or an order.</p>}
        {messages.map((m, i) =>
          m.role === "assistant" ? (
            <div key={i} className="bubble assistant" data-testid="assistant-message">
              {m.text}
            </div>
          ) : (
            <div key={i} className="bubble user" data-testid="user-message">
              {m.text}
            </div>
          ),
        )}
        {pending && <div className="typing">Kitebase is typing…</div>}
        <div ref={bottomRef} />
      </main>
      <form onSubmit={send}>
        <input
          data-testid="chat-input"
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder="Type your question…"
          autoFocus
        />
        <button type="submit" data-testid="chat-send" disabled={pending}>
          Send
        </button>
      </form>
    </div>
  );
}

createRoot(document.getElementById("root")).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
