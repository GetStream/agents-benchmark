import { useState, type FormEvent } from "react";
import "./App.css";

declare global {
  interface Window {
    BACKEND_URL?: string;
  }
}

type Message = { role: "user" | "assistant"; text: string };

const backendUrl = (window.BACKEND_URL || "").replace(/\/+$/, "");

export default function App() {
  const [messages, setMessages] = useState<Message[]>([]);
  const [input, setInput] = useState("");
  const [busy, setBusy] = useState(false);

  async function send(e?: FormEvent) {
    e?.preventDefault();
    const text = input.trim();
    if (!text || busy) return;
    setInput("");
    setMessages((m) => [...m, { role: "user", text }]);
    setBusy(true);
    let reply: string;
    try {
      const res = await fetch(`${backendUrl}/chat`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ message: text }),
      });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      reply = (await res.json()).reply;
    } catch (err) {
      reply = `Sorry, something went wrong (${(err as Error).message}). Please try again.`;
    }
    setMessages((m) => [...m, { role: "assistant", text: reply }]);
    setBusy(false);
  }

  return (
    <div className="chat">
      <header>Kitebase Support</header>
      <main>
        {messages.map((m, i) =>
          m.role === "assistant" ? (
            <div key={i} className="msg assistant" data-testid="assistant-message">
              {m.text}
            </div>
          ) : (
            <div key={i} className="msg user" data-testid="user-message">
              {m.text}
            </div>
          )
        )}
        {busy && <div className="msg typing">Thinking…</div>}
      </main>
      <form onSubmit={send}>
        <input
          data-testid="chat-input"
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder="Ask a question…"
          autoFocus
        />
        <button type="submit" data-testid="chat-send" disabled={busy || !input.trim()}>
          Send
        </button>
      </form>
    </div>
  );
}
