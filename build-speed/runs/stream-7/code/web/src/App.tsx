import React, { useCallback, useEffect, useMemo, useRef, useState } from "react";
import ReactMarkdown from "react-markdown";
import remarkGfm from "remark-gfm";
import { Client, type AgentHandle } from "@stream-io/stream-agents";
import type {
  AIMessage,
  AgentSessionState,
  AgentSessionStateValue,
} from "@stream-io/stream-agents/chat";
import { useStateStore } from "@stream-io/stream-agents/react";
import { isAnswering, useAgentSessionState } from "@stream-io/stream-agents-react";

declare global {
  interface Window {
    __KITEBASE_CONFIG__?: {
      backendUrl?: string;
    };
  }
}

type TokenPayload = {
  apiKey: string;
  userId: string;
  token: string;
  agentName: string;
};

type StarterPrompt = {
  eyebrow: string;
  prompt: string;
};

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

const selectSessionView = ({
  messages,
  status,
  connection,
}: AgentSessionStateValue) => ({
  messages,
  status,
  connection,
});

function getBackendUrl(): string {
  const configured = window.__KITEBASE_CONFIG__?.backendUrl;
  if (configured) return configured.replace(/\/+$/, "");
  return "http://localhost:8080";
}

function KiteMark({ inverted = false }: { inverted?: boolean }) {
  return (
    <svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
      <path
        d="M12 2.5L20 10.5L12 21.5L4 10.5L12 2.5Z"
        fill={inverted ? "#1F4E5F" : "#FFFFFF"}
      />
      <path
        d="M12 2.5V21.5M4 10.5H20"
        stroke={inverted ? "#E9F1F4" : "#1F4E5F"}
        strokeWidth="1.35"
        strokeOpacity={inverted ? 0.65 : 0.35}
      />
    </svg>
  );
}

function ChevronRightIcon() {
  return (
    <svg
      className="kb-starter-chevron"
      viewBox="0 0 16 16"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M6 3.5L10.5 8L6 12.5"
        stroke="currentColor"
        strokeWidth="1.5"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function ArrowUpIcon() {
  return (
    <svg viewBox="0 0 20 20" fill="none" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
      <path
        d="M10 15.5V4.5M10 4.5L5.5 9M10 4.5L14.5 9"
        stroke="currentColor"
        strokeWidth="2"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function AssistantAvatar() {
  return (
    <div className="kb-assistant-avatar" aria-hidden="true">
      <KiteMark inverted />
    </div>
  );
}

function ThinkingIndicator() {
  return (
    <div className="kb-thinking-row" aria-live="polite">
      <AssistantAvatar />
      <div className="kb-thinking-pill">
        <span className="kb-dots" aria-hidden="true">
          <span className="kb-dot" />
          <span className="kb-dot" />
          <span className="kb-dot" />
        </span>
        <span>Thinking…</span>
      </div>
    </div>
  );
}

function AssistantBubble({ message }: { message: AIMessage }) {
  const isComplete = !message.isGenerating && message.text.trim().length > 0;
  return (
    <div className="kb-assistant-row">
      <AssistantAvatar />
      <div className="kb-assistant-col">
        <div className="kb-sender-label">Kitebase Support</div>
        <div
          className="kb-assistant-bubble"
          data-testid={isComplete ? "assistant-message" : undefined}
        >
          <ReactMarkdown
            remarkPlugins={[remarkGfm]}
            components={{
              a: ({ node: _node, ...props }) => (
                <a {...props} target="_blank" rel="noopener noreferrer" />
              ),
            }}
          >
            {message.text}
          </ReactMarkdown>
        </div>
      </div>
    </div>
  );
}

type SessionReadyViewProps = {
  agent: AgentHandle;
  queuedPrompt: string | null;
  onConsumeQueuedPrompt: () => void;
  onNewChat: () => void;
  draft: string;
  setDraft: (value: string) => void;
  onRetryBootstrap: () => void;
};

function SessionReadyView({
  agent,
  queuedPrompt,
  onConsumeQueuedPrompt,
  onNewChat,
  draft,
  setDraft,
}: SessionReadyViewProps) {
  const sessionOptions = useMemo(
    () => ({
      session: { incognito: true },
      closeOnDispose: true,
    }),
    [],
  );

  const state = useAgentSessionState(agent, sessionOptions);

  if (!state) {
    return (
      <ChatShellUI
        messages={queuedPrompt ? [{ id: "queued-user", role: "user", text: queuedPrompt }] : []}
        isBusy={Boolean(queuedPrompt)}
        showThinking={Boolean(queuedPrompt)}
        errorMessage={null}
        onRetry={null}
        draft={draft}
        setDraft={setDraft}
        onSend={() => {}}
        onSelectStarter={() => {}}
        onNewChat={onNewChat}
      />
    );
  }

  return (
    <LiveConversation
      state={state}
      queuedPrompt={queuedPrompt}
      onConsumeQueuedPrompt={onConsumeQueuedPrompt}
      onNewChat={onNewChat}
      draft={draft}
      setDraft={setDraft}
    />
  );
}

type LiveConversationProps = {
  state: AgentSessionState;
  queuedPrompt: string | null;
  onConsumeQueuedPrompt: () => void;
  onNewChat: () => void;
  draft: string;
  setDraft: (value: string) => void;
};

function LiveConversation({
  state,
  queuedPrompt,
  onConsumeQueuedPrompt,
  onNewChat,
  draft,
  setDraft,
}: LiveConversationProps) {
  const { messages, status, connection } = useStateStore(state.state, selectSessionView);
  const lastPromptRef = useRef<string | null>(null);

  useEffect(() => {
    if (queuedPrompt) {
      lastPromptRef.current = queuedPrompt;
      state.createResponse(queuedPrompt);
      onConsumeQueuedPrompt();
    }
  }, [queuedPrompt, state, onConsumeQueuedPrompt]);

  const busy = isAnswering(status);

  const handleSend = useCallback(
    (text: string) => {
      const trimmed = text.trim();
      if (!trimmed || busy) return;
      lastPromptRef.current = trimmed;
      setDraft("");
      state.createResponse(trimmed);
    },
    [busy, setDraft, state],
  );

  // Filter out empty streaming assistant placeholder messages so the thinking pill shows cleanly.
  const visibleMessages = useMemo(
    () =>
      messages.filter(
        (m) => m.role === "user" || m.text.trim().length > 0,
      ),
    [messages],
  );

  const lastMessage = visibleMessages[visibleMessages.length - 1];
  const hasVisibleAssistantStreaming =
    lastMessage?.role === "assistant" && lastMessage.text.trim().length > 0;

  const showThinking =
    status.kind === "thinking" ||
    (status.kind === "streaming" && !hasVisibleAssistantStreaming);

  let errorMessage: string | null = null;
  let onRetry: (() => void) | null = null;
  if (connection.kind === "failed") {
    errorMessage = connection.message || "Could not connect to Kitebase Support.";
    onRetry = () => state.retry();
  } else if (status.kind === "error") {
    errorMessage = status.message || "Something went wrong. Please try again.";
    onRetry = () => {
      if (status.canRetry) {
        state.retry();
      } else if (lastPromptRef.current) {
        state.clearError();
        state.createResponse(lastPromptRef.current);
      } else {
        state.clearError();
      }
    };
  }

  return (
    <ChatShellUI
      messages={visibleMessages}
      isBusy={busy}
      showThinking={showThinking}
      errorMessage={errorMessage}
      onRetry={onRetry}
      draft={draft}
      setDraft={setDraft}
      onSend={handleSend}
      onSelectStarter={handleSend}
      onNewChat={onNewChat}
    />
  );
}

type DisplayMessage =
  | AIMessage
  | { id: string; role: "user"; text: string };

type ChatShellUIProps = {
  messages: readonly DisplayMessage[];
  isBusy: boolean;
  showThinking: boolean;
  errorMessage: string | null;
  onRetry: (() => void) | null;
  draft: string;
  setDraft: (value: string) => void;
  onSend: (text: string) => void;
  onSelectStarter: (prompt: string) => void;
  onNewChat: () => void;
};

function ChatShellUI({
  messages,
  isBusy,
  showThinking,
  errorMessage,
  onRetry,
  draft,
  setDraft,
  onSend,
  onSelectStarter,
  onNewChat,
}: ChatShellUIProps) {
  const scrollEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  const hasThread = messages.length > 0 || showThinking || Boolean(errorMessage);
  const canSend = draft.trim().length > 0 && !isBusy;

  useEffect(() => {
    scrollEndRef.current?.scrollIntoView({ behavior: "smooth", block: "end" });
  }, [messages, showThinking, errorMessage]);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!canSend) return;
    onSend(draft);
  };

  return (
    <div className="kb-shell">
      <header className="kb-header">
        <div className="kb-header-inner">
          <div className="kb-brand">
            <div className="kb-brand-badge" aria-hidden="true">
              <KiteMark />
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
            disabled={!hasThread}
            onClick={() => {
              onNewChat();
              inputRef.current?.focus();
            }}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="kb-canvas">
        {!hasThread ? (
          <section className="kb-empty">
            <div className="kb-hero-badge" aria-hidden="true">
              <KiteMark />
            </div>
            <h2 className="kb-empty-heading">How can we help?</h2>
            <p className="kb-empty-subtitle">
              Ask about Kitebase plans, billing, your Scribe tablet, or check an order.
            </p>
            <div className="kb-starters">
              {STARTER_PROMPTS.map((item) => (
                <button
                  key={item.eyebrow}
                  type="button"
                  className="kb-starter-card"
                  data-testid="starter-prompt"
                  onClick={() => onSelectStarter(item.prompt)}
                >
                  <span className="kb-starter-content">
                    <span className="kb-starter-eyebrow">{item.eyebrow}</span>
                    <span className="kb-starter-prompt">{item.prompt}</span>
                  </span>
                  <ChevronRightIcon />
                </button>
              ))}
            </div>
          </section>
        ) : (
          <section className="kb-thread" aria-live="polite">
            {messages.map((msg) =>
              msg.role === "user" ? (
                <div key={msg.id} className="kb-user-row">
                  <div className="kb-user-bubble">{msg.text}</div>
                </div>
              ) : (
                <AssistantBubble key={msg.id} message={msg as AIMessage} />
              ),
            )}

            {showThinking && <ThinkingIndicator />}

            {errorMessage && (
              <div className="kb-error-row" role="alert">
                <AssistantAvatar />
                <div className="kb-error-card">
                  <span>{errorMessage}</span>
                  {onRetry && (
                    <button
                      type="button"
                      className="kb-retry-btn"
                      onClick={onRetry}
                    >
                      Retry
                    </button>
                  )}
                </div>
              </div>
            )}
            <div ref={scrollEndRef} />
          </section>
        )}
      </main>

      <footer className="kb-dock">
        <div className="kb-dock-inner">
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

export function App() {
  const [agent, setAgent] = useState<AgentHandle | null>(null);
  const [bootstrapError, setBootstrapError] = useState<string | null>(null);
  const [bootstrapAttempt, setBootstrapAttempt] = useState(0);
  const [conversationKey, setConversationKey] = useState(0);
  const [draft, setDraft] = useState("");
  const [queuedPrompt, setQueuedPrompt] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    const backendUrl = getBackendUrl();

    async function init() {
      try {
        setBootstrapError(null);
        const res = await fetch(`${backendUrl}/api/token`, { cache: "no-store" });
        if (!res.ok) {
          throw new Error(`Token request failed (${res.status})`);
        }
        const data = (await res.json()) as TokenPayload;
        const client = new Client({
          apiKey: data.apiKey,
          apiSecret: "",
        });
        let initialToken: string | null = data.token;
        await client.setUser(data.userId, async () => {
          if (initialToken) {
            const tok = initialToken;
            initialToken = null;
            return tok;
          }
          const refresh = await fetch(
            `${backendUrl}/api/token?user_id=${encodeURIComponent(data.userId)}`,
            { cache: "no-store" },
          );
          if (!refresh.ok) {
            throw new Error(`Token refresh failed (${refresh.status})`);
          }
          const refreshed = (await refresh.json()) as TokenPayload;
          return refreshed.token;
        });
        if (!cancelled) {
          setAgent(client.agent(data.agentName || "kitebase-support"));
        }
      } catch (err) {
        if (!cancelled) {
          setBootstrapError(
            err instanceof Error ? err.message : "Unable to connect to Kitebase Support.",
          );
        }
      }
    }

    void init();
    return () => {
      cancelled = true;
    };
  }, [bootstrapAttempt]);

  const handleNewChat = useCallback(() => {
    setQueuedPrompt(null);
    setDraft("");
    setConversationKey((k) => k + 1);
  }, []);

  const handleConsumeQueuedPrompt = useCallback(() => {
    setQueuedPrompt(null);
  }, []);

  const handleRetryBootstrap = useCallback(() => {
    setBootstrapAttempt((a) => a + 1);
  }, []);

  if (agent) {
    return (
      <SessionReadyView
        key={conversationKey}
        agent={agent}
        queuedPrompt={queuedPrompt}
        onConsumeQueuedPrompt={handleConsumeQueuedPrompt}
        onNewChat={handleNewChat}
        draft={draft}
        setDraft={setDraft}
        onRetryBootstrap={handleRetryBootstrap}
      />
    );
  }

  const handleQueuePrompt = (text: string) => {
    const trimmed = text.trim();
    if (!trimmed) return;
    setDraft("");
    setQueuedPrompt(trimmed);
  };

  return (
    <ChatShellUI
      messages={queuedPrompt ? [{ id: "queued-user", role: "user", text: queuedPrompt }] : []}
      isBusy={Boolean(queuedPrompt) && !bootstrapError}
      showThinking={Boolean(queuedPrompt) && !bootstrapError}
      errorMessage={bootstrapError}
      onRetry={bootstrapError ? handleRetryBootstrap : null}
      draft={draft}
      setDraft={setDraft}
      onSend={handleQueuePrompt}
      onSelectStarter={handleQueuePrompt}
      onNewChat={handleNewChat}
    />
  );
}
