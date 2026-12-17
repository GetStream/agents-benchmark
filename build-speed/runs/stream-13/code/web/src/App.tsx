import { FormEvent, useEffect, useMemo, useRef, useState } from "react";
import type { StreamAgents } from "@stream-io/stream-agents";
import type {
  AgentSessionState,
  AgentSessionStateValue,
} from "@stream-io/stream-agents/chat";
import { useStateStore } from "@stream-io/stream-agents/react";
import { isAnswering, useAgentSessionState } from "@stream-io/stream-agents-react";
import { KiteMark } from "./components/KiteMark";
import { MarkdownBody } from "./components/MarkdownBody";
import { bootStreamAgents, type SessionBoot } from "./session";

const STARTER_PROMPTS = [
  {
    eyebrow: "PLANS & BILLING",
    prompt: "Compare Kitebase Free, Team, and Business plans",
  },
  {
    eyebrow: "KITEBASE SCRIBE",
    prompt: "What comes in the box with the Kitebase Scribe?",
  },
  {
    eyebrow: "ORDER TRACKING",
    prompt: "How do I track my Scribe order?",
  },
] as const;

const SESSION_OPTIONS = {
  startsImmediately: true,
} as const;

const selectView = ({
  messages,
  status,
  connection,
}: AgentSessionStateValue) => ({
  messages,
  status,
  connection,
});

function ChevronRight() {
  return (
    <svg width="16" height="16" viewBox="0 0 16 16" fill="none" aria-hidden="true">
      <path
        d="M6 3.5L10.5 8L6 12.5"
        stroke="currentColor"
        strokeWidth="1.6"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function ArrowUp() {
  return (
    <svg width="17" height="17" viewBox="0 0 18 18" fill="none" aria-hidden="true">
      <path
        d="M9 14.25V3.75M9 3.75L4.5 8.25M9 3.75L13.5 8.25"
        stroke="currentColor"
        strokeWidth="2"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function SessionOwner({
  client,
  agentName,
  onState,
}: {
  client: StreamAgents;
  agentName: string;
  onState: (state: AgentSessionState | null) => void;
}) {
  const agent = useMemo(() => client.agent(agentName), [client, agentName]);
  const state = useAgentSessionState(agent, SESSION_OPTIONS);

  useEffect(() => {
    onState(state ?? null);
    return () => onState(null);
  }, [state, onState]);

  return null;
}

export function App() {
  const [boot, setBoot] = useState<SessionBoot | null>(null);
  const [bootError, setBootError] = useState<string | null>(null);
  const [conversationKey, setConversationKey] = useState(0);
  const [state, setState] = useState<AgentSessionState | null>(null);
  const [draft, setDraft] = useState("");

  const view = useStateStore(state?.state, selectView);
  const endRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    bootStreamAgents()
      .then((res) => setBoot(res))
      .catch((err: unknown) => {
        setBootError(err instanceof Error ? err.message : String(err));
      });
  }, []);

  const messages = view?.messages ?? [];
  const status = view?.status ?? { kind: "idle" as const };
  const connection = view?.connection ?? { kind: "connecting" as const };

  const answering = isAnswering(status);
  const hasConversation = messages.length > 0 || answering;

  const visibleMessages = messages.filter(
    (m) => m.role === "user" || m.text.trim().length > 0,
  );
  const lastVisible = visibleMessages[visibleMessages.length - 1];
  const showThinking =
    status.kind === "thinking" ||
    (status.kind === "streaming" &&
      !(lastVisible && lastVisible.role === "assistant" && lastVisible.text.trim().length > 0));

  const errorMessage =
    bootError ??
    (status.kind === "error"
      ? status.message
      : connection.kind === "failed"
        ? connection.message
        : null);
  const canRetry =
    Boolean(bootError) ||
    (status.kind === "error" ? status.canRetry : connection.kind === "failed");

  useEffect(() => {
    endRef.current?.scrollIntoView({ behavior: "smooth", block: "end" });
  }, [visibleMessages.length, lastVisible?.text, showThinking, errorMessage]);

  const sendText = (raw: string) => {
    const trimmed = raw.trim();
    if (!trimmed || !state || answering || connection.kind === "failed") return;
    state.createResponse(trimmed);
    setDraft("");
  };

  const handleSubmit = (event: FormEvent) => {
    event.preventDefault();
    sendText(draft);
  };

  const handleRetry = () => {
    if (bootError) {
      window.location.reload();
      return;
    }
    state?.retry();
  };

  const canSend =
    Boolean(state) &&
    draft.trim().length > 0 &&
    !answering &&
    connection.kind !== "failed";

  return (
    <div className="kb-shell">
      {boot && (
        <SessionOwner
          key={conversationKey}
          client={boot.api}
          agentName={boot.agentName}
          onState={setState}
        />
      )}

      <header className="kb-header">
        <div className="kb-header-inner">
          <div className="kb-brand">
            <div className="kb-brand-badge">
              <KiteMark size={19} />
            </div>
            <div className="kb-brand-copy">
              <div className="kb-brand-title">Kitebase Support</div>
              <div className="kb-brand-status">
                <span className="kb-online-dot" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>

          <button
            type="button"
            className="kb-new-chat"
            data-testid="new-chat"
            disabled={!hasConversation}
            onClick={() => {
              setConversationKey((k) => k + 1);
              setDraft("");
              inputRef.current?.focus();
            }}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="kb-main">
        {!hasConversation && !errorMessage ? (
          <div className="kb-empty">
            <div className="kb-hero-badge">
              <KiteMark size={29} />
            </div>
            <h1 className="kb-empty-title">How can we help?</h1>
            <p className="kb-empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an
              order.
            </p>
            <div className="kb-starters">
              {STARTER_PROMPTS.map((item) => (
                <button
                  key={item.prompt}
                  type="button"
                  className="kb-starter-card"
                  data-testid="starter-prompt"
                  disabled={!state || answering || connection.kind === "failed"}
                  onClick={() => sendText(item.prompt)}
                >
                  <div className="kb-starter-copy">
                    <span className="kb-starter-eyebrow">{item.eyebrow}</span>
                    <span className="kb-starter-prompt">{item.prompt}</span>
                  </div>
                  <span className="kb-starter-chevron">
                    <ChevronRight />
                  </span>
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="kb-thread">
            {visibleMessages.map((message) => {
              if (message.role === "user") {
                return (
                  <div key={message.id} className="kb-user-row">
                    <div className="kb-user-bubble">{message.text}</div>
                  </div>
                );
              }

              const isComplete = !message.isGenerating && message.text.trim().length > 0;
              return (
                <div key={message.id} className="kb-assistant-row">
                  <div className="kb-assistant-avatar kb-assistant-avatar--with-label">
                    <KiteMark size={15} inverted />
                  </div>
                  <div className="kb-assistant-col">
                    <div className="kb-sender-label">Kitebase Support</div>
                    <div
                      className="kb-assistant-bubble"
                      {...(isComplete ? { "data-testid": "assistant-message" } : {})}
                    >
                      <MarkdownBody text={message.text} />
                    </div>
                  </div>
                </div>
              );
            })}

            {showThinking && (
              <div className="kb-thinking-row" aria-live="polite">
                <div className="kb-assistant-avatar">
                  <KiteMark size={15} inverted />
                </div>
                <div className="kb-thinking-pill">
                  <span className="kb-dots" aria-hidden="true">
                    <span className="kb-dot" />
                    <span className="kb-dot" />
                    <span className="kb-dot" />
                  </span>
                  <span>Thinking…</span>
                </div>
              </div>
            )}

            {errorMessage && (
              <div className="kb-error-row" role="alert">
                <div className="kb-assistant-avatar">
                  <KiteMark size={15} inverted />
                </div>
                <div className="kb-error-card">
                  <span>{errorMessage || "Something went wrong. Please try again."}</span>
                  {canRetry && (
                    <button
                      type="button"
                      className="kb-retry-btn"
                      onClick={handleRetry}
                    >
                      Retry
                    </button>
                  )}
                </div>
              </div>
            )}

            <div ref={endRef} />
          </div>
        )}
      </main>

      <footer className="kb-composer-dock">
        <div className="kb-composer-inner">
          <form className="kb-composer-form" onSubmit={handleSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="kb-chat-input"
              data-testid="chat-input"
              placeholder="Ask about plans, billing, or your order…"
              value={draft}
              onChange={(event) => setDraft(event.target.value)}
              aria-label="Message Kitebase Support"
            />
            <button
              type="submit"
              className="kb-send-btn"
              data-testid="chat-send"
              disabled={!canSend}
              aria-label="Send message"
            >
              <ArrowUp />
            </button>
          </form>
          <div className="kb-footer-caption">
            AI support · Answers from Kitebase docs &amp; live order status
          </div>
        </div>
      </footer>
    </div>
  );
}
