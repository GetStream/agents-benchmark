import { StrictMode, useState } from "react";
import { createRoot } from "react-dom/client";
import "./styles.css";

const backendUrl = (window.KITEBASE_CONFIG?.backendUrl ?? "http://localhost:8080").replace(/\/+$/, "");

function App() {
  const [messages, setMessages] = useState([]);
  const [input, setInput] = useState("");
  const [pending, setPending] = useState(false);

  async function send(event) {
    event.preventDefault();
    const text = input.trim();
    if (!text || pending) return;
    setInput("");
    setMessages((m) => [...m, { role: "user", text }]);
    setPending(true);
    try {
      const response = await fetch(`${backendUrl}/chat`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ message: text }),
      });
      const data = await response.json();
      const reply = response.ok ? data.reply : `Sorry, something went wrong: ${data.error ?? response.status}`;
      setMessages((m) => [...m, { role: "assistant", text: reply }]);
    } catch (error) {
      setMessages((m) => [...m, { role: "assistant", text: `Sorry, I couldn't reach support: ${error.message}` }]);
    } finally {
      setPending(false);
    }
  }

  return (
    <main className="chat">
      <header>Kitebase Support</header>
      <ol className="messages">
        {messages.map((message, i) => (
          <li key={i} className={message.role}>
            {message.role === "assistant" ? (
              <div data-testid="assistant-message">{message.text}</div>
            ) : (
              <div data-testid="user-message">{message.text}</div>
            )}
          </li>
        ))}
        {pending && <li className="typing">Thinking…</li>}
      </ol>
      <form onSubmit={send}>
        <input
          data-testid="chat-input"
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder="Ask Kitebase support…"
          autoFocus
        />
        <button data-testid="chat-send" type="submit" disabled={pending}>
          Send
        </button>
      </form>
    </main>
  );
}

createRoot(document.getElementById("root")).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
