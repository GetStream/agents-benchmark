import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import type { AgentHandle } from "@stream-io/stream-agents";
import type { AgentSessionStateValue } from "@stream-io/stream-agents/chat";
import {
  AIMarkdown,
  isAnswering,
  useAgentSessionState,
  useStateStore,
} from "@stream-io/stream-agents-react";
import { getStreamSessionBoot, resetStreamSessionBoot } from "./session";

type StarterPrompt = {
  eyebrow: string;
  prompt: string;
};

const STARTER_PROMPTS: readonly StarterPrompt[] = [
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

// Module-scope selector so useStateStore keeps one stable subscription.
const selectChat = ({
  messages,
  status,
  connection,
}: AgentSessionStateValue) => ({
  messages,
  status,
  connection,
});

function KiteMark({
  size,
  inverted = false,
}: {
  size: number;
  inverted?: boolean;
}) {
  const fill = inverted ? "#1F4E5F" : "#FFFFFF";
  const stroke = inverted ? "#E9F1F4" : "#1F4E5F";
  const strokeOpacity = inverted ? 0.65 : 0.35;

  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path d="M12 2.5L20 10.5L12 21.5L4 10.5L12 2.5Z" fill={fill} />
      <path
        d="M12 2.5V21.5M4 10.5H20"
        stroke={stroke}
        strokeWidth="1.35"
        strokeOpacity={strokeOpacity}
      />
    </svg>
  );
}

function ChevronRightIcon() {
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
      width="16"
      height="16"
      viewBox="0 0 16 16"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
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

export function App() {
  const [agent, setAgent] = useState<AgentHandle | undefined>(undefined);
  const [bootError, setBootError] = useState<string | null>(null);
  const [draft, setDraft] = useState("");
  const [queuedPrompt, setQueuedPrompt] = useState<string | null>(null);
  const lastPromptRef = useRef<string | null>(null);
  const endRef = useRef<HTMLDivElement | null>(null);

  const bootClient = useCallback(() => {
    let active = true;
    setBootError(null);
    getStreamSessionBoot()
      .then((boot) => {
        if (active) {
          setAgent(boot.agent);
        }
      })
      .catch((err: unknown) => {
        if (active) {
          setBootError(
            err instanceof Error
              ? err.message
              : "Could not connect to Kitebase Support.",
          );
        }
      });
    return () => {
      active = false;
    };
  }, []);

  useEffect(() => {
    return bootClient();
  }, [bootClient]);

  const state = useAgentSessionState(agent, {
    session: { incognito: true },
    startsImmediately: false,
  });

  const view = useStateStore(state?.state, selectChat);
  const messages = view?.messages ?? [];
  const status = view?.status;
  const connection = view?.connection;

  // Flush any prompt submitted while auth/session state was booting.
  useEffect(() => {
    if (state && queuedPrompt) {
      const prompt = queuedPrompt;
      setQueuedPrompt(null);
      state.createResponse(prompt);
    }
  }, [state, queuedPrompt]);

  const answering = (status ? isAnswering(status) : false) || queuedPrompt !== null;

  // Only show assistant messages that actually have text content.
  const visibleMessages = messages.filter(
    (msg) => msg.role === "user" || msg.text.trim().length > 0,
  );

  const lastMessage = visibleMessages[visibleMessages.length - 1];
  const hasVisibleStreamingAssistant =
    lastMessage?.role === "assistant" && lastMessage.isGenerating;

  const showThinking = answering && !hasVisibleStreamingAssistant;

  const sessionError =
    bootError ??
    (status?.kind === "error"
      ? status.message || "Something went wrong while generating a reply."
      : connection?.kind === "failed"
        ? connection.message || "Unable to connect to Kitebase Support."
        : null);

  const hasConversation =
    visibleMessages.length > 0 || queuedPrompt !== null || sessionError !== null;

  useEffect(() => {
    endRef.current?.scrollIntoView({ behavior: "smooth", block: "end" });
  }, [visibleMessages.length, lastMessage?.text, showThinking, sessionError]);

  const sendMessage = useCallback(
    (rawText: string) => {
      const trimmed = rawText.trim();
      if (!trimmed || answering) return;
      lastPromptRef.current = trimmed;
      setDraft("");
      if (state) {
        state.createResponse(trimmed);
      } else {
        setQueuedPrompt(trimmed);
      }
    },
    [answering, state],
  );

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    sendMessage(draft);
  };

  const handleNewChat = () => {
    if (!hasConversation) return;
    setQueuedPrompt(null);
    lastPromptRef.current = null;
    setDraft("");
    state?.reset();
  };

  const handleRetry = () => {
    if (bootError) {
      resetStreamSessionBoot();
      bootClient();
      return;
    }
    if (state) {
      if (status?.kind === "error" && status.canRetry) {
        state.retry();
      } else if (connection?.kind === "failed") {
        state.retry();
      } else if (lastPromptRef.current) {
        state.createResponse(lastPromptRef.current);
      }
    }
  };

  const sendDisabled = !draft.trim() || answering;

  return (
    <div className="kb-app str-agents">
      <header className="kb-header">
        <div className="kb-header-inner">
          <div className="kb-header-brand">
            <div className="kb-brand-badge">
              <KiteMark size={20} />
            </div>
            <div className="kb-header-titles">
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
            disabled={!hasConversation}
            onClick={handleNewChat}
          >
            New chat
          </button>
        </div>
      </header>

      <main className="kb-main">
        {!hasConversation ? (
          <section className="kb-empty" aria-label="Welcome">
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
                  key={item.eyebrow}
                  type="button"
                  className="kb-starter-card"
                  data-testid="starter-prompt"
                  onClick={() => sendMessage(item.prompt)}
                >
                  <span className="kb-starter-text">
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
          <section className="kb-thread" aria-label="Conversation">
            {visibleMessages.map((message) => {
              if (message.role === "user") {
                return (
                  <div key={message.id} className="kb-user-row">
                    <div className="kb-user-bubble">{message.text}</div>
                  </div>
                );
              }
              return (
                <div key={message.id} className="kb-assistant-group">
                  <div className="kb-sender-label">Kitebase Support</div>
                  <div className="kb-assistant-row">
                    <div className="kb-assistant-avatar">
                      <KiteMark size={16} inverted />
                    </div>
                    <div
                      className="kb-assistant-bubble"
                      data-testid={
                        message.isGenerating ? undefined : "assistant-message"
                      }
                    >
                      <div className="str-agents__streaming-message">
                        <AIMarkdown>{message.text}</AIMarkdown>
                      </div>
                    </div>
                  </div>
                </div>
              );
            })}

            {queuedPrompt !== null && (
              <div className="kb-user-row">
                <div className="kb-user-bubble">{queuedPrompt}</div>
              </div>
            )}

            {showThinking && (
              <div className="kb-thinking-row" aria-live="polite">
                <div className="kb-assistant-avatar">
                  <KiteMark size={16} inverted />
                </div>
                <div className="kb-thinking-pill">
                  <span className="kb-thinking-dots" aria-hidden="true">
                    <span className="kb-thinking-dot" />
                    <span className="kb-thinking-dot" />
                    <span className="kb-thinking-dot" />
                  </span>
                  <span>Thinking…</span>
                </div>
              </div>
            )}

            {sessionError && (
              <div className="kb-error-row" role="alert">
                <div className="kb-assistant-avatar">
                  <KiteMark size={16} inverted />
                </div>
                <div className="kb-error-card">
                  <span>{sessionError}</span>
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

            <div ref={endRef} />
          </section>
        )}
      </main>

      <footer className="kb-composer-dock">
        <div className="kb-composer-inner">
          <form className="kb-composer-form" onSubmit={handleSubmit}>
            <input
              type="text"
              className="kb-composer-input"
              data-testid="chat-input"
              placeholder="Ask about plans, billing, or your order…"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              aria-label="Message Kitebase Support"
              autoComplete="off"
            />
            <button
              type="submit"
              className="kb-send-btn"
              data-testid="chat-send"
              disabled={sendDisabled}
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
