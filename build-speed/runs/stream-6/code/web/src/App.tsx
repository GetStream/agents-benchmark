import React, { useCallback, useEffect, useRef, useState } from "react";
import { Client } from "@stream-io/stream-agents";
import type {
  AgentSessionState,
  AgentSessionStateValue,
} from "@stream-io/stream-agents/chat";
import { useStateStore } from "@stream-io/stream-agents/react";
import { isAnswering, useAgentSessionState } from "@stream-io/stream-agents-react";
import { KiteMark } from "./KiteMark";
import { MarkdownContent } from "./markdown";

interface AgentAuthConfig {
  apiKey: string;
  agentName: string;
  userId: string;
  token: string;
}

interface BootstrapState {
  client: Client;
  agentName: string;
}

const STARTER_PROMPTS = [
  {
    category: "PLANS & BILLING",
    prompt: "Compare Kitebase Free, Team, and Business plans",
  },
  {
    category: "KITEBASE SCRIBE",
    prompt: "What comes in the box with the Kitebase Scribe?",
  },
  {
    category: "ORDER TRACKING",
    prompt: "How do I track my Scribe order?",
  },
] as const;

const selectSessionSlice = ({
  messages,
  status,
  connection,
}: AgentSessionStateValue) => ({
  messages,
  status,
  connection,
});

const SESSION_OPTIONS = {
  closeOnDispose: true,
  startsImmediately: true,
  session: { incognito: true },
} as const;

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
    // Fallback below
  }
  return (import.meta.env.VITE_BACKEND_URL as string | undefined)?.replace(/\/+$/, "") ?? "";
}

async function initStreamClient(): Promise<BootstrapState> {
  const backendUrl = await fetchBackendUrl();
  const tokenEndpoint = `${backendUrl}/api/agent-token`;
  const res = await fetch(tokenEndpoint, { cache: "no-store" });
  if (!res.ok) {
    throw new Error(`Could not connect to support service (${res.status}).`);
  }
  const auth = (await res.json()) as AgentAuthConfig;
  const client = new Client({
    apiKey: auth.apiKey,
    apiSecret: "",
  });
  let initialToken: string | null = auth.token;
  await client.setUser(auth.userId, async () => {
    if (initialToken) {
      const tok = initialToken;
      initialToken = null;
      return tok;
    }
    const refreshRes = await fetch(
      `${tokenEndpoint}?user_id=${encodeURIComponent(auth.userId)}&format=text`,
      { cache: "no-store" },
    );
    if (!refreshRes.ok) {
      throw new Error(`Failed to refresh session token (${refreshRes.status}).`);
    }
    return refreshRes.text();
  });

  return { client, agentName: auth.agentName };
}

interface ConversationShellProps {
  client: Client;
  agentName: string;
  initialPrompt: string | null;
  onInitialPromptConsumed: () => void;
  onNewChat: () => void;
}

const ConversationShell: React.FC<ConversationShellProps> = ({
  client,
  agentName,
  initialPrompt,
  onInitialPromptConsumed,
  onNewChat,
}) => {
  const state = useAgentSessionState(client.agent(agentName), SESSION_OPTIONS);

  if (!state) {
    return (
      <ChatView
        messages={[]}
        status={{ kind: "idle" }}
        connection={{ kind: "connecting" }}
        draft=""
        onDraftChange={() => {}}
        onSend={() => {}}
        onRetry={() => {}}
        onNewChat={onNewChat}
        disabled
      />
    );
  }

  return (
    <LiveChatView
      state={state}
      initialPrompt={initialPrompt}
      onInitialPromptConsumed={onInitialPromptConsumed}
      onNewChat={onNewChat}
    />
  );
};

interface LiveChatViewProps {
  state: AgentSessionState;
  initialPrompt: string | null;
  onInitialPromptConsumed: () => void;
  onNewChat: () => void;
}

const LiveChatView: React.FC<LiveChatViewProps> = ({
  state,
  initialPrompt,
  onInitialPromptConsumed,
  onNewChat,
}) => {
  const { messages, status, connection } = useStateStore(
    state.state,
    selectSessionSlice,
  );
  const [draft, setDraft] = useState("");
  const lastSubmittedRef = useRef<string | null>(null);

  useEffect(() => {
    if (initialPrompt && initialPrompt.trim()) {
      const text = initialPrompt.trim();
      lastSubmittedRef.current = text;
      onInitialPromptConsumed();
      state.createResponse(text);
    }
  }, [initialPrompt, onInitialPromptConsumed, state]);

  const handleSend = useCallback(
    (textToSend?: string) => {
      const trimmed = (textToSend ?? draft).trim();
      if (!trimmed || isAnswering(status)) return;
      lastSubmittedRef.current = trimmed;
      if (textToSend === undefined) {
        setDraft("");
      }
      state.createResponse(trimmed);
    },
    [draft, state, status],
  );

  const handleRetry = useCallback(() => {
    if (connection.kind === "failed") {
      state.retry();
      return;
    }
    if (status.kind === "error") {
      if (status.canRetry) {
        state.retry();
      } else if (lastSubmittedRef.current) {
        state.clearError();
        state.createResponse(lastSubmittedRef.current);
      } else {
        state.clearError();
      }
    }
  }, [connection.kind, state, status]);

  return (
    <ChatView
      messages={messages}
      status={status}
      connection={connection}
      draft={draft}
      onDraftChange={setDraft}
      onSend={handleSend}
      onRetry={handleRetry}
      onNewChat={onNewChat}
      disabled={false}
    />
  );
};

interface ChatViewProps {
  messages: AgentSessionStateValue["messages"];
  status: AgentSessionStateValue["status"];
  connection: AgentSessionStateValue["connection"];
  draft: string;
  onDraftChange: (value: string) => void;
  onSend: (text?: string) => void;
  onRetry: () => void;
  onNewChat: () => void;
  disabled: boolean;
  bootstrapError?: string | null;
}

const ChatView: React.FC<ChatViewProps> = ({
  messages,
  status,
  connection,
  draft,
  onDraftChange,
  onSend,
  onRetry,
  onNewChat,
  disabled,
  bootstrapError,
}) => {
  const scrollAnchorRef = useRef<HTMLDivElement | null>(null);

  const visibleMessages = messages.filter((m) => {
    if (m.role === "user") return m.text.trim().length > 0;
    return m.text.trim().length > 0;
  });

  const busy = isAnswering(status);
  const lastMsg = visibleMessages[visibleMessages.length - 1];
  const hasStreamingAssistantText =
    lastMsg?.role === "assistant" && lastMsg.isGenerating && lastMsg.text.trim().length > 0;
  const showThinking =
    status.kind === "thinking" ||
    (status.kind === "streaming" && !hasStreamingAssistantText);

  const hasConversation = visibleMessages.length > 0 || showThinking || status.kind === "error";

  const errorMessage =
    bootstrapError ??
    (connection.kind === "failed"
      ? connection.message || "Unable to connect to Kitebase Support."
      : status.kind === "error"
        ? status.message || "Something went wrong getting a reply."
        : null);

  useEffect(() => {
    scrollAnchorRef.current?.scrollIntoView({ behavior: "smooth", block: "end" });
  }, [visibleMessages.length, lastMsg?.text, showThinking, errorMessage]);

  const canSend = !disabled && !busy && draft.trim().length > 0;

  const handleKeyDown = (e: React.KeyboardEvent<HTMLInputElement>) => {
    if (e.key === "Enter" && !e.shiftKey) {
      e.preventDefault();
      if (canSend) {
        onSend();
      }
    }
  };

  return (
    <div className="kb-app">
      <header className="kb-header">
        <div className="kb-header-inner">
          <div className="kb-brand">
            <div className="kb-brand-badge">
              <KiteMark size={20} />
            </div>
            <div className="kb-brand-text">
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
            disabled={!hasConversation}
            onClick={onNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="kb-main">
        {!hasConversation && !errorMessage ? (
          <div className="kb-empty">
            <div className="kb-hero-badge">
              <KiteMark size={30} />
            </div>
            <h2 className="kb-empty-heading">How can we help?</h2>
            <p className="kb-empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an
              order.
            </p>
            <div className="kb-starters">
              {STARTER_PROMPTS.map((item) => (
                <button
                  key={item.category}
                  type="button"
                  className="kb-starter-card"
                  data-testid="starter-prompt"
                  disabled={busy}
                  onClick={() => onSend(item.prompt)}
                >
                  <span className="kb-starter-content">
                    <span className="kb-starter-eyebrow">{item.category}</span>
                    <span className="kb-starter-prompt">{item.prompt}</span>
                  </span>
                  <span className="kb-starter-chevron" aria-hidden="true">
                    <svg
                      width="16"
                      height="16"
                      viewBox="0 0 16 16"
                      fill="none"
                      xmlns="http://www.w3.org/2000/svg"
                    >
                      <path
                        d="M6 3.5L10.5 8L6 12.5"
                        stroke="currentColor"
                        strokeWidth="1.5"
                        strokeLinecap="round"
                        strokeLinejoin="round"
                      />
                    </svg>
                  </span>
                </button>
              ))}
            </div>
          </div>
        ) : (
          <div className="kb-thread">
            {visibleMessages.map((msg) => {
              if (msg.role === "user") {
                return (
                  <div key={msg.id} className="kb-row-user">
                    <div className="kb-user-bubble">{msg.text}</div>
                  </div>
                );
              }

              const isFinal = !msg.isGenerating;
              return (
                <div key={msg.id} className="kb-row-assistant">
                  <span className="kb-sender-label">Kitebase Support</span>
                  <div className="kb-assistant-line">
                    <div className="kb-assistant-avatar">
                      <KiteMark inverted size={15} />
                    </div>
                    <div
                      className="kb-assistant-bubble"
                      {...(isFinal ? { "data-testid": "assistant-message" } : {})}
                    >
                      <MarkdownContent content={msg.text} />
                    </div>
                  </div>
                </div>
              );
            })}

            {showThinking && (
              <div className="kb-thinking-row" aria-live="polite">
                <div className="kb-assistant-avatar">
                  <KiteMark inverted size={15} />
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
              <div className="kb-error-card" role="alert">
                <span>{errorMessage}</span>
                <button
                  type="button"
                  className="kb-retry-btn"
                  onClick={onRetry}
                >
                  Retry
                </button>
              </div>
            )}

            <div ref={scrollAnchorRef} />
          </div>
        )}
      </main>

      <footer className="kb-composer-dock">
        <div className="kb-composer-inner">
          <div className="kb-input-box">
            <input
              type="text"
              className="kb-input"
              data-testid="chat-input"
              placeholder="Ask about plans, billing, or your order…"
              value={draft}
              onChange={(e) => onDraftChange(e.target.value)}
              onKeyDown={handleKeyDown}
              aria-label="Message Kitebase Support"
            />
            <button
              type="button"
              className="kb-send-btn"
              data-testid="chat-send"
              disabled={!canSend}
              onClick={() => onSend()}
              aria-label="Send message"
            >
              <svg
                width="16"
                height="16"
                viewBox="0 0 16 16"
                fill="none"
                xmlns="http://www.w3.org/2000/svg"
              >
                <path
                  d="M8 12.5V3.5M8 3.5L4 7.5M8 3.5L12 7.5"
                  stroke="currentColor"
                  strokeWidth="1.8"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                />
              </svg>
            </button>
          </div>
          <p className="kb-footer-caption">
            AI support · Answers from Kitebase docs &amp; live order status
          </p>
        </div>
      </footer>
    </div>
  );
};

export const App: React.FC = () => {
  const [bootstrap, setBootstrap] = useState<BootstrapState | null>(null);
  const [bootstrapError, setBootstrapError] = useState<string | null>(null);
  const [bootstrapAttempt, setBootstrapAttempt] = useState(0);
  const [sessionKey, setSessionKey] = useState(0);
  const [queuedPrompt, setQueuedPrompt] = useState<string | null>(null);
  const [preBootDraft, setPreBootDraft] = useState("");

  useEffect(() => {
    let cancelled = false;
    setBootstrapError(null);
    initStreamClient()
      .then((ready) => {
        if (!cancelled) {
          setBootstrap(ready);
        }
      })
      .catch((err: unknown) => {
        if (!cancelled) {
          const message =
            err instanceof Error ? err.message : "Failed to initialize support.";
          setBootstrapError(message);
        }
      });
    return () => {
      cancelled = true;
    };
  }, [bootstrapAttempt]);

  const handleNewChat = useCallback(() => {
    setQueuedPrompt(null);
    setSessionKey((k) => k + 1);
  }, []);

  const clearQueuedPrompt = useCallback(() => {
    setQueuedPrompt(null);
  }, []);

  if (!bootstrap) {
    return (
      <ChatView
        messages={
          queuedPrompt
            ? [
                {
                  id: "queued-user",
                  role: "user",
                  text: queuedPrompt,
                  isGenerating: false,
                  isPending: true,
                  parts: [],
                  attachments: [],
                  responseId: undefined,
                  branch: undefined,
                  resentFrom: undefined,
                  createdAt: new Date(),
                },
              ]
            : []
        }
        status={queuedPrompt ? { kind: "thinking", label: undefined } : { kind: "idle" }}
        connection={{ kind: "connecting" }}
        draft={preBootDraft}
        onDraftChange={setPreBootDraft}
        onSend={(text) => {
          const msg = (text ?? preBootDraft).trim();
          if (!msg) return;
          setQueuedPrompt(msg);
          if (text === undefined) setPreBootDraft("");
        }}
        onRetry={() => setBootstrapAttempt((n) => n + 1)}
        onNewChat={handleNewChat}
        disabled={Boolean(bootstrapError)}
        bootstrapError={bootstrapError}
      />
    );
  }

  return (
    <ConversationShell
      key={sessionKey}
      client={bootstrap.client}
      agentName={bootstrap.agentName}
      initialPrompt={queuedPrompt}
      onInitialPromptConsumed={clearQueuedPrompt}
      onNewChat={handleNewChat}
    />
  );
};
