import { StrictMode, useState } from "react";
import { createRoot } from "react-dom/client";
import "./styles.css";

const backendURL = (window.BACKEND_URL || "http://localhost:8080").replace(/\/+$/, "");

function App() {
  const [messages, setMessages] = useState([]);
  const [input, setInput] = useState("");
  const [pending, setPending] = useState(false);

  async function send(e) {
    e.preventDefault();
    const text = input.trim();
    if (!text || pending) return;
    setInput("");
    setMessages((m) => [...m, { role: "user", text }]);
    setPending(true);
    try {
      const res = await fetch(`${backendURL}/chat`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ message: text }),
      });
      const data = await res.json();
      const reply = res.ok ? data.reply : "Sorry, something went wrong. Please try again.";
      setMessages((m) => [...m, { role: "assistant", text: reply }]);
    } catch {
      setMessages((m) => [...m, { role: "error", text: "Could not reach Kitebase Support." }]);
    } finally {
      setPending(false);
    }
  }

  return (
    <div className="app">
      <header>Kitebase Support</header>
      <main className="messages">
        {messages.map((m, i) => (
          <div
            key={i}
            className={`message ${m.role}`}
            data-testid={m.role === "assistant" ? "assistant-message" : m.role === "user" ? "user-message" : "error-message"}
          >
            {m.text}
          </div>
        ))}
        {pending && <div className="message typing">Thinking…</div>}
      </main>
      <form onSubmit={send}>
        <input
          data-testid="chat-input"
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder="Ask a question…"
          autoFocus
        />
        <button data-testid="chat-send" type="submit" disabled={pending}>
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
