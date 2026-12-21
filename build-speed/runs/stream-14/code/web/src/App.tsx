import { useCallback, useEffect, useRef, useState } from "react";
import type { AgentSessionStateValue } from "@stream-io/stream-agents/chat";
import {
  AIMarkdown,
  isAnswering,
  StreamingMessageView,
  useAgentSessionState,
  useStateStore,
} from "@stream-io/stream-agents-react";
import {
  getAgentBootstrap,
  resetAgentBootstrap,
  type AgentSessionBootstrap,
} from "./session";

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

const selectChat = ({
  messages,
  status,
  connection,
}: AgentSessionStateValue) => ({
  messages,
  status,
  connection,
});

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
        strokeOpacity={inverted ? "0.65" : "0.35"}
      />
    </svg>
  );
}

function ChevronRightIcon() {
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

function UpArrowIcon() {
  return (
    <svg width="17" height="17" viewBox="0 0 20 20" fill="none" aria-hidden="true">
      <path
        d="M10 15.5V4.5M10 4.5L5.25 9.25M10 4.5L14.75 9.25"
        stroke="currentColor"
        strokeWidth="2"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

export function App() {
  const [bootstrap, setBootstrap] = useState<AgentSessionBootstrap | undefined>(undefined);
  const [initError, setInitError] = useState<string | null>(null);
  const [draft, setDraft] = useState("");
  const [queuedPrompt, setQueuedPrompt] = useState<string | null>(null);
  const [lastSubmittedPrompt, setLastSubmittedPrompt] = useState<string | null>(null);

  const threadEndRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLInputElement | null>(null);

  const loadBootstrap = useCallback(() => {
    setInitError(null);
    getAgentBootstrap()
      .then((result) => {
        setBootstrap(result);
      })
      .catch((err: unknown) => {
        setInitError(err instanceof Error ? err.message : "Unable to connect to support.");
      });
  }, []);

  useEffect(() => {
    loadBootstrap();
  }, [loadBootstrap]);

  const agent = bootstrap?.client.agent(bootstrap.agentName);
  const state = useAgentSessionState(agent, {
    session: { incognito: true },
    startsImmediately: true,
  });
  const view = useStateStore(state?.state, selectChat);

  // Flush a prompt submitted before bootstrap completed.
  useEffect(() => {
    if (state && queuedPrompt) {
      const text = queuedPrompt;
      setQueuedPrompt(null);
      state.createResponse(text);
    }
  }, [state, queuedPrompt]);

  const messages = view?.messages ?? [];
  const status = view?.status;
  const connection = view?.connection;
  const answering = (status ? isAnswering(status) : false) || queuedPrompt !== null;

  const hasVisibleContent =
    messages.length > 0 || queuedPrompt !== null || initError !== null;

  const lastMessage = messages[messages.length - 1];
  const latestAssistantHasText =
    lastMessage?.role === "assistant" && lastMessage.text.trim().length > 0;

  const showThinking =
    queuedPrompt !== null ||
    status?.kind === "thinking" ||
    (status?.kind === "streaming" && !latestAssistantHasText);

  const errorMessage =
    initError ??
    (connection?.kind === "failed"
      ? connection.message || "Could not connect to Kitebase Support."
      : status?.kind === "error"
        ? status.message || "Something went wrong while getting a reply."
        : null);

  useEffect(() => {
    threadEndRef.current?.scrollIntoView({ behavior: "smooth", block: "end" });
  }, [messages.length, lastMessage?.text, showThinking, errorMessage]);

  const sendMessage = useCallback(
    (rawText: string) => {
      const text = rawText.trim();
      if (!text || answering) return;

      setDraft("");
      setLastSubmittedPrompt(text);

      if (state) {
        state.createResponse(text);
      } else {
        setQueuedPrompt(text);
        if (initError) {
          resetAgentBootstrap();
          loadBootstrap();
        }
      }
    },
    [answering, state, initError, loadBootstrap],
  );

  const handleNewChat = useCallback(() => {
    setDraft("");
    setQueuedPrompt(null);
    setLastSubmittedPrompt(null);
    setInitError(null);
    if (state) {
      void state.reset();
    }
    inputRef.current?.focus();
  }, [state]);

  const handleRetry = useCallback(() => {
    if (initError) {
      resetAgentBootstrap();
      if (lastSubmittedPrompt) {
        setQueuedPrompt(lastSubmittedPrompt);
      }
      loadBootstrap();
      return;
    }
    if (!state) return;
    if (connection?.kind === "failed" || (status?.kind === "error" && status.canRetry)) {
      state.retry();
    } else if (lastSubmittedPrompt) {
      state.clearError();
      state.createResponse(lastSubmittedPrompt);
    } else {
      state.clearError();
    }
  }, [initError, lastSubmittedPrompt, loadBootstrap, state, connection, status]);

  const canSend = draft.trim().length > 0 && !answering;

  return (
    <div className="kb-app">
      <header className="kb-header">
        <div className="kb-header-inner">
          <div className="kb-header-brand">
            <div className="kb-brand-badge">
              <KiteMark />
            </div>
            <div className="kb-header-text">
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
            disabled={!hasVisibleContent}
            onClick={handleNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="kb-main">
        <div className="kb-main-inner">
          {!hasVisibleContent ? (
            <section className="kb-empty" aria-label="Welcome">
              <div className="kb-hero-badge">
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
                    onClick={() => sendMessage(item.prompt)}
                  >
                    <span className="kb-starter-content">
                      <span className="kb-starter-eyebrow">{item.eyebrow}</span>
                      <span className="kb-starter-prompt">{item.prompt}</span>
                    </span>
                    <span className="kb-starter-chevron">
                      <ChevronRightIcon />
                    </span>
                  </button>
                ))}
              </div>
            </section>
          ) : (
            <div className="kb-thread" role="log" aria-live="polite">
              {messages.map((message) => {
                if (message.role === "user") {
                  return (
                    <div key={message.id} className="kb-user-row">
                      <div className="kb-user-bubble">{message.text}</div>
                    </div>
                  );
                }

                const trimmed = message.text.trim();
                if (!trimmed) {
                  return null;
                }

                const isComplete = !message.isGenerating;

                return (
                  <div key={message.id} className="kb-assistant-group">
                    <span className="kb-sender-label">Kitebase Support</span>
                    <div className="kb-assistant-row">
                      <div className="kb-assistant-avatar" aria-hidden="true">
                        <KiteMark inverted />
                      </div>
                      <div
                        className="kb-assistant-bubble"
                        data-testid={isComplete ? "assistant-message" : undefined}
                      >
                        {isComplete ? (
                          <div className="str-agents__streaming-message kb-markdown">
                            <AIMarkdown>{message.text}</AIMarkdown>
                          </div>
                        ) : (
                          <StreamingMessageView className="kb-markdown" text={message.text} />
                        )}
                      </div>
                    </div>
                  </div>
                );
              })}

              {queuedPrompt && (
                <div className="kb-user-row">
                  <div className="kb-user-bubble">{queuedPrompt}</div>
                </div>
              )}

              {showThinking && (
                <div className="kb-thinking-row" aria-label="Thinking">
                  <div className="kb-assistant-avatar" aria-hidden="true">
                    <KiteMark inverted />
                  </div>
                  <div className="kb-thinking-pill">
                    <span className="kb-thinking-dots" aria-hidden="true">
                      <span />
                      <span />
                      <span />
                    </span>
                    <span>Thinking…</span>
                  </div>
                </div>
              )}

              {errorMessage && !showThinking && (
                <div className="kb-error-card" role="alert">
                  <span>{errorMessage}</span>
                  <button type="button" className="kb-retry-btn" onClick={handleRetry}>
                    Retry
                  </button>
                </div>
              )}

              <div ref={threadEndRef} />
            </div>
          )}
        </div>
      </main>

      <footer className="kb-dock">
        <div className="kb-dock-inner">
          <form
            className="kb-composer"
            onSubmit={(event) => {
              event.preventDefault();
              sendMessage(draft);
            }}
          >
            <input
              ref={inputRef}
              type="text"
              className="kb-input"
              data-testid="chat-input"
              placeholder="Ask about plans, billing, or your order…"
              value={draft}
              onChange={(event) => setDraft(event.target.value)}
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
