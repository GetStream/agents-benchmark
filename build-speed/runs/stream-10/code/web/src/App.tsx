import React, { useEffect, useMemo, useRef, useState } from "react";
import ReactMarkdown from "react-markdown";
import remarkGfm from "remark-gfm";
import { StreamAgents, Tools } from "@stream-io/stream-agents";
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

declare global {
  interface Window {
    __KITEBASE_CONFIG__?: {
      backendUrl?: string;
    };
  }
}

interface TokenPayload {
  apiKey: string;
  userId: string;
  token: string;
  agentName: string;
}

interface StarterPrompt {
  eyebrow: string;
  prompt: string;
}

const STARTERS: StarterPrompt[] = [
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

function getBackendUrl(): string {
  const fromWindow = window.__KITEBASE_CONFIG__?.backendUrl;
  const fromVite = import.meta.env.VITE_BACKEND_URL as string | undefined;
  return (fromWindow || fromVite || "http://localhost:8080").replace(/\/+$/, "");
}

async function fetchAgentToken(
  backendUrl: string,
  userId?: string,
): Promise<TokenPayload> {
  const qs = userId ? `?user_id=${encodeURIComponent(userId)}` : "";
  const resp = await fetch(`${backendUrl}/api/agent-token${qs}`);
  if (!resp.ok) {
    throw new Error(`Token request failed (${resp.status})`);
  }
  return (await resp.json()) as TokenPayload;
}

const selectSessionView = ({
  messages,
  status,
  connection,
}: AgentSessionStateValue) => ({
  messages,
  status,
  connection,
});

function KiteMark({ inverted = false }: { inverted?: boolean }) {
  const fill = inverted ? "#1F4E5F" : "#FFFFFF";
  const stroke = inverted ? "#E9F1F4" : "#1F4E5F";
  const opacity = inverted ? "0.65" : "0.35";
  return (
    <svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
      <path d="M12 2.5L20 10.5L12 21.5L4 10.5L12 2.5Z" fill={fill} />
      <path
        d="M12 2.5V21.5M4 10.5H20"
        stroke={stroke}
        strokeWidth="1.35"
        strokeOpacity={opacity}
      />
    </svg>
  );
}

function ChevronRight() {
  return (
    <svg width="15" height="15" viewBox="0 0 16 16" fill="none" aria-hidden="true">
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
    <svg width="16" height="16" viewBox="0 0 16 16" fill="none" aria-hidden="true">
      <path
        d="M8 12.5V3.5M8 3.5L4 7.5M8 3.5L12 7.5"
        stroke="currentColor"
        strokeWidth="1.8"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function AssistantMarkdown({ text }: { text: string }) {
  return (
    <ReactMarkdown
      remarkPlugins={[remarkGfm]}
      components={{
        a: ({ node: _node, ...props }) => (
          <a {...props} target="_blank" rel="noopener noreferrer" />
        ),
      }}
    >
      {text}
    </ReactMarkdown>
  );
}

function buildOrderTools(backendUrl: string): Tools {
  return new Tools().register({
    name: "get_order_status",
    description:
      "Look up the current status, items, carrier, tracking number, and estimated delivery date of a specific Kitebase Scribe store order by order_id (e.g. ORD-1001). Use only for questions about a specific order.",
    parameters: {
      type: "object",
      properties: {
        order_id: {
          type: "string",
          description: "The order ID to look up, for example ORD-1001",
        },
      },
      required: ["order_id"],
    },
    displayTitle: "Looking up order status",
    run: async (args) => {
      const orderId = String(
        (args as Record<string, unknown> | null | undefined)?.order_id ?? "",
      ).trim();
      if (!orderId) {
        return JSON.stringify({
          error: "missing_order_id",
          message: "Please provide an order ID such as ORD-1001.",
        });
      }
      const resp = await fetch(
        `${backendUrl}/api/orders/${encodeURIComponent(orderId)}`,
      );
      const body = await resp.text();
      if (resp.status === 404 || resp.ok) {
        return body;
      }
      throw new Error(`Orders service returned status ${resp.status}`);
    },
  });
}

interface SessionBridgeProps {
  client: StreamAgents;
  agentName: string;
  backendUrl: string;
  onStateReady: (state: AgentSessionState | undefined) => void;
}

function SessionBridge({
  client,
  agentName,
  backendUrl,
  onStateReady,
}: SessionBridgeProps) {
  const agent = useMemo(() => client.agent(agentName), [client, agentName]);
  const tools = useMemo(() => buildOrderTools(backendUrl), [backendUrl]);
  const state = useAgentSessionState(agent, {
    tools,
    startsImmediately: true,
    closeOnDispose: true,
  });

  useEffect(() => {
    onStateReady(state);
    return () => onStateReady(undefined);
  }, [state, onStateReady]);

  return null;
}

interface ChatSurfaceProps {
  sessionState: AgentSessionState | undefined;
  initError: string | null;
  onRetryInit: () => void;
  onNewChat: () => void;
}

function ChatSurface({
  sessionState,
  initError,
  onRetryInit,
  onNewChat,
}: ChatSurfaceProps) {
  const view = useStateStore(sessionState?.state, selectSessionView);
  const [draft, setDraft] = useState("");
  const [queuedPrompt, setQueuedPrompt] = useState<string | null>(null);
  const [lastSentPrompt, setLastSentPrompt] = useState<string | null>(null);
  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  // Flush queued prompt as soon as sessionState becomes available.
  useEffect(() => {
    if (queuedPrompt && sessionState) {
      const prompt = queuedPrompt;
      setQueuedPrompt(null);
      sessionState.createResponse(prompt);
    }
  }, [queuedPrompt, sessionState]);

  const rawMessages: readonly AIMessage[] = view?.messages ?? [];
  const status = view?.status ?? { kind: "idle" as const };
  const connection = view?.connection ?? { kind: "connecting" as const };
  const answering = isAnswering(status) || queuedPrompt !== null;

  // Determine whether we should show the optimistic queued prompt before the SDK reflects it.
  const showQueuedUserBubble =
    queuedPrompt !== null &&
    !rawMessages.some((m) => m.role === "user" && m.text === queuedPrompt);

  // Filter visible messages: show all user messages, and show assistant messages once they have text.
  const visibleMessages = rawMessages.filter((m) => {
    if (m.role === "user") return m.text.trim().length > 0;
    return m.text.trim().length > 0;
  });

  const lastMessage = visibleMessages[visibleMessages.length - 1];
  const hasVisibleStreamingAssistant =
    lastMessage?.role === "assistant" && lastMessage.isGenerating;

  const showThinking =
    (status.kind === "thinking" ||
      queuedPrompt !== null ||
      (status.kind === "streaming" && !hasVisibleStreamingAssistant)) &&
    !hasVisibleStreamingAssistant;

  const hasConversation = visibleMessages.length > 0 || showQueuedUserBubble || showThinking;

  const errorMessage =
    initError ??
    (connection.kind === "failed"
      ? connection.message || "Unable to connect to Kitebase Support."
      : status.kind === "error"
        ? status.message || "Something went wrong. Please try again."
        : null);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth" });
  }, [visibleMessages.length, lastMessage?.text, showThinking, errorMessage]);

  const sendMessage = (text: string) => {
    const trimmed = text.trim();
    if (!trimmed || answering) return;
    setDraft("");
    setLastSentPrompt(trimmed);
    if (sessionState) {
      sessionState.createResponse(trimmed);
    } else {
      setQueuedPrompt(trimmed);
    }
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    sendMessage(draft);
  };

  const handleRetry = () => {
    if (initError) {
      onRetryInit();
      return;
    }
    if (sessionState) {
      if (
        connection.kind === "failed" ||
        (status.kind === "error" && status.canRetry)
      ) {
        sessionState.retry();
        return;
      }
      sessionState.clearError();
      if (lastSentPrompt) {
        sessionState.createResponse(lastSentPrompt);
      }
    }
  };

  const handleNewChat = () => {
    setDraft("");
    setQueuedPrompt(null);
    setLastSentPrompt(null);
    onNewChat();
    inputRef.current?.focus();
  };

  const canSend = draft.trim().length > 0 && !answering;

  return (
    <div className="app-shell">
      <header className="header">
        <div className="header-inner">
          <div className="header-brand">
            <div className="brand-badge">
              <KiteMark />
            </div>
            <div className="header-title-group">
              <h1 className="header-title">Kitebase Support</h1>
              <div className="header-status">
                <span className="status-dot" />
                <span>Online · Docs &amp; Scribe help</span>
              </div>
            </div>
          </div>
          <button
            type="button"
            className="new-chat-btn"
            data-testid="new-chat"
            disabled={!hasConversation}
            onClick={handleNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="canvas">
        {!hasConversation ? (
          <div className="empty-state">
            <div className="hero-badge">
              <KiteMark />
            </div>
            <h2 className="empty-heading">How can we help?</h2>
            <p className="empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an
              order.
            </p>
            <div className="starter-list">
              {STARTERS.map((starter) => (
                <button
                  key={starter.prompt}
                  type="button"
                  className="starter-card"
                  data-testid="starter-prompt"
                  disabled={answering}
                  onClick={() => sendMessage(starter.prompt)}
                >
                  <div className="starter-card-copy">
                    <span className="starter-eyebrow">{starter.eyebrow}</span>
                    <span className="starter-prompt">{starter.prompt}</span>
                  </div>
                  <span className="starter-chevron">
                    <ChevronRight />
                  </span>
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="thread">
            {visibleMessages.map((msg) => {
              if (msg.role === "user") {
                return (
                  <div key={msg.id} className="msg-row msg-row-user">
                    <div className="user-bubble">{msg.text}</div>
                  </div>
                );
              }
              const isFinalized = !msg.isGenerating && msg.text.trim().length > 0;
              return (
                <div key={msg.id} className="msg-row msg-row-assistant">
                  <div className="assistant-avatar">
                    <KiteMark inverted />
                  </div>
                  <div className="assistant-col">
                    <span className="sender-label">Kitebase Support</span>
                    <div
                      className="assistant-bubble"
                      {...(isFinalized ? { "data-testid": "assistant-message" } : {})}
                    >
                      <AssistantMarkdown text={msg.text} />
                    </div>
                  </div>
                </div>
              );
            })}

            {showQueuedUserBubble && queuedPrompt && (
              <div className="msg-row msg-row-user">
                <div className="user-bubble">{queuedPrompt}</div>
              </div>
            )}

            {showThinking && (
              <div className="msg-row msg-row-assistant" aria-live="polite">
                <div className="assistant-avatar assistant-avatar-inline">
                  <KiteMark inverted />
                </div>
                <div className="thinking-pill">
                  <span className="thinking-dots" aria-hidden="true">
                    <span className="thinking-dot" />
                    <span className="thinking-dot" />
                    <span className="thinking-dot" />
                  </span>
                  <span>Thinking…</span>
                </div>
              </div>
            )}

            {errorMessage && (
              <div className="msg-row msg-row-assistant">
                <div className="error-card" role="alert">
                  <span>{errorMessage}</span>
                  <button
                    type="button"
                    className="retry-btn"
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

      <footer className="composer-dock">
        <div className="composer-inner">
          <form className="composer-form" onSubmit={handleSubmit}>
            <input
              ref={inputRef}
              type="text"
              className="composer-input"
              data-testid="chat-input"
              placeholder="Ask about plans, billing, or your order…"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              aria-label="Message Kitebase Support"
            />
            <button
              type="submit"
              className="send-btn"
              data-testid="chat-send"
              disabled={!canSend}
              aria-label="Send message"
            >
              <ArrowUpIcon />
            </button>
          </form>
          <p className="composer-footer">
            AI support · Answers from Kitebase docs &amp; live order status
          </p>
        </div>
      </footer>
    </div>
  );
}

export function App() {
  const [client, setClient] = useState<StreamAgents | null>(null);
  const [agentName, setAgentName] = useState<string>("kitebase-support-s10");
  const backendUrl = useMemo(() => getBackendUrl(), []);
  const [initError, setInitError] = useState<string | null>(null);
  const [initAttempt, setInitAttempt] = useState(0);
  const [chatKey, setChatKey] = useState(0);
  const [sessionState, setSessionState] = useState<AgentSessionState | undefined>(
    undefined,
  );

  useEffect(() => {
    let cancelled = false;
    setInitError(null);

    const backendUrl = getBackendUrl();

    (async () => {
      try {
        const initial = await fetchAgentToken(backendUrl);
        if (cancelled) return;

        const api = new StreamAgents({
          apiKey: initial.apiKey,
          apiSecret: "",
        });

        let cachedInitialToken: string | null = initial.token;
        await api.setUser(initial.userId, async () => {
          if (cachedInitialToken) {
            const t = cachedInitialToken;
            cachedInitialToken = null;
            return t;
          }
          const refreshed = await fetchAgentToken(backendUrl, initial.userId);
          return refreshed.token;
        });

        if (cancelled) return;
        setAgentName(initial.agentName || "kitebase-support");
        setClient(api);
      } catch (err) {
        if (cancelled) return;
        setInitError(
          err instanceof Error ? err.message : "Failed to connect to support.",
        );
      }
    })();

    return () => {
      cancelled = true;
    };
  }, [initAttempt]);

  return (
    <>
      {client && (
        <SessionBridge
          key={chatKey}
          client={client}
          agentName={agentName}
          backendUrl={backendUrl}
          onStateReady={setSessionState}
        />
      )}
      <ChatSurface
        key={`surface-${chatKey}`}
        sessionState={sessionState}
        initError={initError}
        onRetryInit={() => setInitAttempt((n) => n + 1)}
        onNewChat={() => setChatKey((k) => k + 1)}
      />
    </>
  );
}
