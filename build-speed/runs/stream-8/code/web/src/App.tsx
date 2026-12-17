import React, { useEffect, useRef, useState } from "react";
import { Client } from "@stream-io/stream-agents";
import type { AgentSessionStateValue } from "@stream-io/stream-agents/chat";
import { useStateStore } from "@stream-io/stream-agents/react";
import {
  isAnswering,
  useAgentSessionState,
} from "@stream-io/stream-agents-react";
import { fetchAgentToken } from "./kitebaseConfig";
import { MarkdownMessage } from "./Markdown";

interface StarterPrompt {
  category: string;
  text: string;
}

const STARTER_PROMPTS: StarterPrompt[] = [
  {
    category: "PLANS & BILLING",
    text: "Compare Kitebase Free, Team, and Business plans",
  },
  {
    category: "KITEBASE SCRIBE",
    text: "What comes in the box with the Kitebase Scribe?",
  },
  {
    category: "ORDER TRACKING",
    text: "How do I track my Scribe order?",
  },
];

// Declared outside the component so the subscription selector stays stable across renders.
const selectSessionState = ({
  messages,
  status,
  connection,
}: AgentSessionStateValue) => ({
  messages,
  status,
  connection,
});

function KiteMark({
  inverted = false,
  size = 20,
}: {
  inverted?: boolean;
  size?: number;
}) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M12 2.5L20 10.5L12 21.5L4 10.5L12 2.5Z"
        fill={inverted ? "#1F4E5F" : "#FFFFFF"}
      />
      <path
        d="M12 2.5V21.5M4 10.5H20"
        stroke={inverted ? "#E9F1F4" : "#1F4E5F"}
        strokeWidth="1.35"
        strokeOpacity={inverted ? "0.65" : "0.35"}
      />
    </svg>
  );
}

function UpArrowIcon() {
  return (
    <svg
      width="17"
      height="17"
      viewBox="0 0 24 24"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M12 19V5M12 5L6 11M12 5L18 11"
        stroke="currentColor"
        strokeWidth="2.2"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function ChevronRightIcon() {
  return (
    <svg
      width="16"
      height="16"
      viewBox="0 0 24 24"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M9 6L15 12L9 18"
        stroke="currentColor"
        strokeWidth="1.8"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

interface SessionChatProps {
  client: Client | null;
  agentName: string;
  authError: string | null;
  onRetryAuth: () => void;
  onNewChat: () => void;
}

function SupportSession({
  client,
  agentName,
  authError,
  onRetryAuth,
  onNewChat,
}: SessionChatProps) {
  const agent = client ? client.agent(agentName) : undefined;
  const sessionState = useAgentSessionState(agent, {
    session: { incognito: true },
  });
  const view = useStateStore(sessionState?.state, selectSessionState);

  const [draft, setDraft] = useState("");
  const [queuedMessage, setQueuedMessage] = useState<string | null>(null);
  const [lastSentPrompt, setLastSentPrompt] = useState<string | null>(null);
  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  const messages = view?.messages ?? [];
  const status = view?.status ?? { kind: "idle" as const };
  const connection = view?.connection ?? { kind: "idle" as const };
  const answering = isAnswering(status) || queuedMessage !== null;

  // Flush queued prompt as soon as sessionState is created
  useEffect(() => {
    if (queuedMessage && sessionState) {
      const toSend = queuedMessage;
      setQueuedMessage(null);
      sessionState.createResponse(toSend);
    }
  }, [queuedMessage, sessionState]);

  const sendMessage = (raw: string) => {
    const trimmed = raw.trim();
    if (!trimmed || answering) return;
    setDraft("");
    setLastSentPrompt(trimmed);
    if (sessionState) {
      sessionState.createResponse(trimmed);
    } else {
      setQueuedMessage(trimmed);
    }
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    sendMessage(draft);
  };

  const visibleMessages = messages.filter(
    (m) => m.role === "user" || m.text.trim().length > 0,
  );
  const hasMessages =
    visibleMessages.length > 0 || queuedMessage !== null || answering;

  const lastMessage = visibleMessages[visibleMessages.length - 1];
  const hasStreamingAssistantText =
    lastMessage?.role === "assistant" && lastMessage.text.trim().length > 0;
  const showThinkingPill =
    (status.kind === "thinking" ||
      queuedMessage !== null ||
      (status.kind === "streaming" && !hasStreamingAssistantText)) &&
    !hasStreamingAssistantText;

  const errorMessage =
    authError ??
    (connection.kind === "failed"
      ? connection.message || "Could not connect to Kitebase Support."
      : status.kind === "error"
        ? status.message || "Something went wrong while getting a reply."
        : null);

  const handleRetry = () => {
    if (authError) {
      onRetryAuth();
      return;
    }
    if (sessionState) {
      if (connection.kind === "failed") {
        sessionState.retry();
      } else if (status.kind === "error") {
        if (status.canRetry) {
          sessionState.retry();
        } else if (lastSentPrompt) {
          sessionState.clearError();
          sessionState.createResponse(lastSentPrompt);
        } else {
          sessionState.clearError();
        }
      }
    }
  };

  // Auto-scroll to latest message / thinking pill
  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth", block: "end" });
  }, [visibleMessages.length, lastMessage?.text, showThinkingPill, errorMessage]);

  const canSend = draft.trim().length > 0 && !answering;

  return (
    <div className="kb-app">
      <header className="kb-header">
        <div className="kb-header-inner">
          <div className="kb-brand">
            <div className="kb-header-badge">
              <KiteMark size={19} />
            </div>
            <div className="kb-brand-text">
              <h1 className="kb-header-title">Kitebase Support</h1>
              <div className="kb-header-status">
                <span className="kb-online-dot" aria-hidden="true" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>

          <button
            type="button"
            className="kb-new-chat-btn"
            data-testid="new-chat"
            disabled={!hasMessages}
            onClick={() => {
              setDraft("");
              setQueuedMessage(null);
              setLastSentPrompt(null);
              onNewChat();
            }}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="kb-main">
        {!hasMessages && !errorMessage ? (
          <div className="kb-empty">
            <div className="kb-hero-badge">
              <KiteMark size={30} />
            </div>
            <h2 className="kb-empty-heading">How can we help?</h2>
            <p className="kb-empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an
              order.
            </p>
            <div className="kb-starter-list">
              {STARTER_PROMPTS.map((item) => (
                <button
                  key={item.category}
                  type="button"
                  className="kb-starter-card"
                  data-testid="starter-prompt"
                  onClick={() => sendMessage(item.text)}
                >
                  <span className="kb-starter-copy">
                    <span className="kb-starter-eyebrow">{item.category}</span>
                    <span className="kb-starter-prompt">{item.text}</span>
                  </span>
                  <span className="kb-starter-chevron">
                    <ChevronRightIcon />
                  </span>
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="kb-thread">
            {visibleMessages.map((message, index) => {
              if (message.role === "user") {
                return (
                  <div key={message.id} className="kb-row kb-row-user">
                    <div className="kb-user-bubble">{message.text}</div>
                  </div>
                );
              }

              const isLatest = index === visibleMessages.length - 1;
              const isComplete =
                !message.isGenerating &&
                (!isLatest || !isAnswering(status)) &&
                message.text.trim().length > 0;

              return (
                <div key={message.id} className="kb-row kb-row-assistant">
                  <div className="kb-assistant-avatar">
                    <KiteMark inverted size={15} />
                  </div>
                  <div className="kb-assistant-col">
                    <div className="kb-sender-label">Kitebase Support</div>
                    <div
                      className="kb-assistant-bubble"
                      data-testid={isComplete ? "assistant-message" : undefined}
                    >
                      <MarkdownMessage text={message.text} />
                    </div>
                  </div>
                </div>
              );
            })}

            {queuedMessage && visibleMessages.length === 0 && (
              <div className="kb-row kb-row-user">
                <div className="kb-user-bubble">{queuedMessage}</div>
              </div>
            )}

            {showThinkingPill && (
              <div className="kb-row kb-row-thinking" aria-live="polite">
                <div className="kb-assistant-avatar kb-thinking-avatar">
                  <KiteMark inverted size={15} />
                </div>
                <div className="kb-thinking-pill">
                  <span className="kb-dots" aria-hidden="true">
                    <span className="kb-dot" />
                    <span className="kb-dot" />
                    <span className="kb-dot" />
                  </span>
                  <span className="kb-thinking-text">Thinking…</span>
                </div>
              </div>
            )}

            {errorMessage && (
              <div className="kb-row kb-row-error" role="alert">
                <div className="kb-error-card">
                  <span className="kb-error-text">{errorMessage}</span>
                  <button
                    type="button"
                    className="kb-retry-btn"
                    onClick={handleRetry}
                  >
                    Retry
                  </button>
                </div>
              </div>
            )}

            <div ref={threadEndRef} />
          </div>
        )}
      </main>

      <footer className="kb-composer-dock">
        <div className="kb-composer-inner">
          <form className="kb-composer-box" onSubmit={handleSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="kb-input"
              data-testid="chat-input"
              placeholder="Ask about plans, billing, or your order…"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              autoComplete="off"
            />
            <button
              type="submit"
              className="kb-send-btn"
              data-testid="chat-send"
              disabled={!canSend}
              aria-label="Send message"
            >
              <UpArrowIcon />
            </button>
          </form>
          <p className="kb-footer-caption">
            AI support · Answers from Kitebase docs &amp; live order status
          </p>
        </div>
      </footer>
    </div>
  );
}

export function App() {
  const [client, setClient] = useState<Client | null>(null);
  const [agentName, setAgentName] = useState("kitebase-support");
  const [authError, setAuthError] = useState<string | null>(null);
  const [authAttempt, setAuthAttempt] = useState(0);
  const [chatKey, setChatKey] = useState(0);

  useEffect(() => {
    let cancelled = false;
    let activeClient: Client | null = null;

    async function connect() {
      try {
        setAuthError(null);
        const info = await fetchAgentToken();
        if (cancelled) return;

        const streamClient = new Client({
          apiKey: info.api_key,
          apiSecret: "",
        });
        activeClient = streamClient;

        await streamClient.setUser(info.user_id, async () => {
          const refreshed = await fetchAgentToken(info.user_id);
          return refreshed.token;
        });

        if (cancelled) {
          streamClient.clearUser();
          return;
        }
        setAgentName(info.agent_name || "kitebase-support");
        setClient(streamClient);
      } catch (err) {
        if (!cancelled) {
          setAuthError(
            err instanceof Error
              ? err.message
              : "Could not reach Kitebase Support backend.",
          );
        }
      }
    }

    connect();

    return () => {
      cancelled = true;
      activeClient?.clearUser();
    };
  }, [authAttempt]);

  return (
    <SupportSession
      key={chatKey}
      client={client}
      agentName={agentName}
      authError={authError}
      onRetryAuth={() => setAuthAttempt((n) => n + 1)}
      onNewChat={() => setChatKey((k) => k + 1)}
    />
  );
}
