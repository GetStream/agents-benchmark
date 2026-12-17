import React, { useEffect, useRef, useState } from "react";
import { Client } from "@stream-io/stream-agents";
import type {
  AIMessage,
  AgentSessionState,
  AgentSessionStateValue,
} from "@stream-io/stream-agents/chat";
import { useStateStore } from "@stream-io/stream-agents/react";
import {
  isAnswering,
  useAgentSessionState,
} from "@stream-io/stream-agents-react";
import { KiteMark } from "./components/KiteMark";
import { MarkdownText } from "./components/MarkdownText";

interface StarterPrompt {
  eyebrow: string;
  prompt: string;
}

const STARTER_PROMPTS: StarterPrompt[] = [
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
];

interface TokenResponse {
  apiKey: string;
  userId: string;
  token: string;
  agentName: string;
}

interface ReadyClient {
  client: Client;
  agentName: string;
}

const selectSession = ({
  messages,
  status,
  connection,
}: AgentSessionStateValue) => ({
  messages,
  status,
  connection,
});

async function fetchBackendUrl(): Promise<string> {
  try {
    const res = await fetch("/config.json", { cache: "no-store" });
    if (res.ok) {
      const data = (await res.json()) as { backendUrl?: string };
      if (data.backendUrl) {
        return data.backendUrl.replace(/\/+$/, "");
      }
    }
  } catch {
    // Fallback below for local dev
  }
  return "http://localhost:8080";
}

async function fetchToken(
  backendUrl: string,
  userId?: string
): Promise<TokenResponse> {
  const qs = userId ? `?user_id=${encodeURIComponent(userId)}` : "";
  const res = await fetch(`${backendUrl}/api/agent-token${qs}`, {
    cache: "no-store",
  });
  if (!res.ok) {
    throw new Error(`Token request failed (${res.status})`);
  }
  return (await res.json()) as TokenResponse;
}

function ChevronRight() {
  return (
    <svg
      width="16"
      height="16"
      viewBox="0 0 16 16"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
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

function ArrowUpIcon() {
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

interface ChatShellProps {
  messages: readonly AIMessage[];
  queuedPrompt: string | null;
  isBusy: boolean;
  showThinking: boolean;
  errorMessage: string | null;
  canRetry: boolean;
  onSend: (text: string) => void;
  onRetry: () => void;
  onNewChat: () => void;
}

function ChatShell({
  messages,
  queuedPrompt,
  isBusy,
  showThinking,
  errorMessage,
  canRetry,
  onSend,
  onRetry,
  onNewChat,
}: ChatShellProps) {
  const [draft, setDraft] = useState("");
  const endRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  const visibleMessages = messages.filter(
    (m) => m.role === "user" || m.text.trim().length > 0
  );
  const hasThread =
    visibleMessages.length > 0 ||
    queuedPrompt !== null ||
    showThinking ||
    errorMessage !== null;

  useEffect(() => {
    endRef.current?.scrollIntoView({ behavior: "smooth", block: "end" });
  }, [visibleMessages.length, showThinking, errorMessage, queuedPrompt]);

  const canSend = draft.trim().length > 0 && !isBusy;

  const handleSubmit = (e?: React.FormEvent) => {
    e?.preventDefault();
    const trimmed = draft.trim();
    if (!trimmed || isBusy) return;
    setDraft("");
    onSend(trimmed);
  };

  return (
    <div className="kb-app">
      <header className="kb-header">
        <div className="kb-header-inner">
          <div className="kb-header-brand">
            <div className="kb-brand-badge">
              <KiteMark size={20} />
            </div>
            <div className="kb-header-meta">
              <h1 className="kb-header-title">Kitebase Support</h1>
              <div className="kb-header-status">
                <span className="kb-online-dot" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>

          <button
            type="button"
            className="kb-new-chat-btn"
            data-testid="new-chat"
            disabled={!hasThread}
            onClick={onNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="kb-main">
        {!hasThread ? (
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
                  key={item.eyebrow}
                  type="button"
                  className="kb-starter-card"
                  data-testid="starter-prompt"
                  disabled={isBusy}
                  onClick={() => onSend(item.prompt)}
                >
                  <span className="kb-starter-copy">
                    <span className="kb-starter-eyebrow">{item.eyebrow}</span>
                    <span className="kb-starter-prompt">{item.prompt}</span>
                  </span>
                  <span className="kb-starter-chevron">
                    <ChevronRight />
                  </span>
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="kb-thread">
            {visibleMessages.map((msg, idx) => {
              if (msg.role === "user") {
                return (
                  <div key={msg.id} className="kb-row-user">
                    <div className="kb-user-bubble">{msg.text}</div>
                  </div>
                );
              }

              const isLast = idx === visibleMessages.length - 1;
              const isComplete = !msg.isGenerating && !(isLast && isBusy);

              return (
                <div key={msg.id} className="kb-row-assistant">
                  <div className="kb-assistant-avatar">
                    <KiteMark size={16} inverted />
                  </div>
                  <div className="kb-assistant-col">
                    <span className="kb-sender-label">Kitebase Support</span>
                    <div
                      className="kb-assistant-bubble"
                      data-testid={isComplete ? "assistant-message" : undefined}
                    >
                      <MarkdownText text={msg.text} />
                    </div>
                  </div>
                </div>
              );
            })}

            {queuedPrompt !== null && visibleMessages.length === 0 && (
              <div className="kb-row-user">
                <div className="kb-user-bubble">{queuedPrompt}</div>
              </div>
            )}

            {showThinking && (
              <div className="kb-row-assistant">
                <div className="kb-assistant-avatar kb-assistant-avatar--thinking">
                  <KiteMark size={16} inverted />
                </div>
                <div className="kb-thinking-pill" aria-live="polite">
                  <span className="kb-thinking-dots" aria-hidden="true">
                    <span />
                    <span />
                    <span />
                  </span>
                  <span className="kb-thinking-text">Thinking…</span>
                </div>
              </div>
            )}

            {errorMessage && (
              <div className="kb-error-card" role="alert">
                <span>{errorMessage}</span>
                {canRetry && (
                  <button
                    type="button"
                    className="kb-retry-btn"
                    onClick={onRetry}
                  >
                    Retry
                  </button>
                )}
              </div>
            )}

            <div ref={endRef} />
          </div>
        )}
      </main>

      <footer className="kb-composer-dock">
        <div className="kb-composer-inner">
          <form className="kb-composer-box" onSubmit={handleSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="kb-composer-input"
              data-testid="chat-input"
              placeholder="Ask about plans, billing, or your order…"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Enter" && !e.shiftKey) {
                  e.preventDefault();
                  handleSubmit();
                }
              }}
              aria-label="Message Kitebase Support"
            />
            <button
              type="submit"
              className="kb-send-btn"
              data-testid="chat-send"
              disabled={!canSend}
              aria-label="Send message"
            >
              <ArrowUpIcon />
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

interface ActiveSessionProps {
  client: Client;
  agentName: string;
  initialPrompt: string | null;
  onConsumeInitialPrompt: () => void;
  onNewChat: () => void;
}

function ActiveSession({
  client,
  agentName,
  initialPrompt,
  onConsumeInitialPrompt,
  onNewChat,
}: ActiveSessionProps) {
  const state = useAgentSessionState(client.agent(agentName), {
    startsImmediately: true,
    closeOnDispose: true,
  });

  return state ? (
    <BoundSession
      state={state}
      initialPrompt={initialPrompt}
      onConsumeInitialPrompt={onConsumeInitialPrompt}
      onNewChat={onNewChat}
    />
  ) : (
    <ChatShell
      messages={[]}
      queuedPrompt={initialPrompt}
      isBusy={initialPrompt !== null}
      showThinking={initialPrompt !== null}
      errorMessage={null}
      canRetry={false}
      onSend={() => {}}
      onRetry={() => {}}
      onNewChat={onNewChat}
    />
  );
}

interface BoundSessionProps {
  state: AgentSessionState;
  initialPrompt: string | null;
  onConsumeInitialPrompt: () => void;
  onNewChat: () => void;
}

function BoundSession({
  state,
  initialPrompt,
  onConsumeInitialPrompt,
  onNewChat,
}: BoundSessionProps) {
  const { messages, status, connection } = useStateStore(
    state.state,
    selectSession
  );
  const sentInitialRef = useRef(false);
  const lastPromptRef = useRef<string | null>(null);

  useEffect(() => {
    if (initialPrompt && !sentInitialRef.current) {
      sentInitialRef.current = true;
      lastPromptRef.current = initialPrompt;
      state.createResponse(initialPrompt);
      onConsumeInitialPrompt();
    }
  }, [initialPrompt, onConsumeInitialPrompt, state]);

  const answering = isAnswering(status);
  const lastMsg = messages[messages.length - 1];
  const hasVisibleStreamingAssistant =
    lastMsg?.role === "assistant" && lastMsg.text.trim().length > 0;
  const showThinking =
    status.kind === "thinking" ||
    (answering && !hasVisibleStreamingAssistant) ||
    (initialPrompt !== null && messages.length === 0);

  let errorMessage: string | null = null;
  let canRetry = false;
  if (connection.kind === "failed") {
    errorMessage = connection.message || "Could not connect to Kitebase Support.";
    canRetry = true;
  } else if (status.kind === "error") {
    errorMessage = status.message || "Something went wrong. Please try again.";
    canRetry = true;
  }

  const handleSend = (text: string) => {
    lastPromptRef.current = text;
    state.createResponse(text);
  };

  const handleRetry = () => {
    if (connection.kind === "failed" || (status.kind === "error" && status.canRetry)) {
      state.retry();
    } else if (lastPromptRef.current) {
      state.clearError();
      state.createResponse(lastPromptRef.current);
    } else {
      state.clearError();
    }
  };

  return (
    <ChatShell
      messages={messages}
      queuedPrompt={initialPrompt}
      isBusy={answering}
      showThinking={showThinking}
      errorMessage={errorMessage}
      canRetry={canRetry}
      onSend={handleSend}
      onRetry={handleRetry}
      onNewChat={onNewChat}
    />
  );
}

export default function App() {
  const [ready, setReady] = useState<ReadyClient | null>(null);
  const [initError, setInitError] = useState<string | null>(null);
  const [initAttempt, setInitAttempt] = useState(0);
  const [sessionKey, setSessionKey] = useState(0);
  const [queuedPrompt, setQueuedPrompt] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    setInitError(null);

    async function bootstrap() {
      try {
        const backendUrl = await fetchBackendUrl();
        const firstToken = await fetchToken(backendUrl);
        if (cancelled) return;

        let usedInitial = false;
        const client = new Client({
          apiKey: firstToken.apiKey,
          apiSecret: "",
        });

        await client.setUser(firstToken.userId, async () => {
          if (!usedInitial) {
            usedInitial = true;
            return firstToken.token;
          }
          const refreshed = await fetchToken(backendUrl, firstToken.userId);
          return refreshed.token;
        });

        if (!cancelled) {
          setReady({ client, agentName: firstToken.agentName });
        }
      } catch (err) {
        if (!cancelled) {
          setInitError(
            err instanceof Error
              ? err.message
              : "Failed to initialize Kitebase Support."
          );
        }
      }
    }

    void bootstrap();
    return () => {
      cancelled = true;
    };
  }, [initAttempt]);

  const handleNewChat = () => {
    setQueuedPrompt(null);
    setSessionKey((k) => k + 1);
  };

  if (ready) {
    return (
      <ActiveSession
        key={sessionKey}
        client={ready.client}
        agentName={ready.agentName}
        initialPrompt={queuedPrompt}
        onConsumeInitialPrompt={() => setQueuedPrompt(null)}
        onNewChat={handleNewChat}
      />
    );
  }

  return (
    <ChatShell
      messages={[]}
      queuedPrompt={queuedPrompt}
      isBusy={queuedPrompt !== null && initError === null}
      showThinking={queuedPrompt !== null && initError === null}
      errorMessage={initError}
      canRetry={initError !== null}
      onSend={(text) => setQueuedPrompt(text)}
      onRetry={() => setInitAttempt((n) => n + 1)}
      onNewChat={handleNewChat}
    />
  );
}
