import { StreamAgents, type AgentHandle } from "@stream-io/stream-agents";

export type SessionBoot = {
  client: StreamAgents;
  agent: AgentHandle;
  agentName: string;
};

type TokenPayload = {
  apiKey: string;
  agentName: string;
  userId: string;
  token: string;
};

async function resolveBackendUrl(): Promise<string> {
  try {
    const res = await fetch("/config.json", { cache: "no-store" });
    if (res.ok) {
      const data = (await res.json()) as { backendUrl?: string };
      if (data.backendUrl) {
        return data.backendUrl.replace(/\/+$/, "");
      }
    }
  } catch {
    // Fall through to build-time env or same-origin proxy
  }
  const envUrl = import.meta.env.VITE_BACKEND_URL as string | undefined;
  return envUrl ? envUrl.replace(/\/+$/, "") : "";
}

async function fetchToken(backendUrl: string, userId?: string): Promise<TokenPayload> {
  const query = userId ? `?user_id=${encodeURIComponent(userId)}` : "";
  const url = `${backendUrl}/api/token${query}`;
  const res = await fetch(url, { cache: "no-store" });
  if (!res.ok) {
    throw new Error(`Could not authenticate with support service (${res.status}).`);
  }
  return (await res.json()) as TokenPayload;
}

let bootPromise: Promise<SessionBoot> | null = null;

export function getStreamSessionBoot(): Promise<SessionBoot> {
  if (!bootPromise) {
    bootPromise = (async () => {
      const backendUrl = await resolveBackendUrl();
      const initial = await fetchToken(backendUrl);
      const client = new StreamAgents({
        apiKey: initial.apiKey,
        apiSecret: "",
      });

      let cachedToken: string | null = initial.token;
      await client.setUser(initial.userId, async () => {
        if (cachedToken) {
          const next = cachedToken;
          cachedToken = null;
          return next;
        }
        const refreshed = await fetchToken(backendUrl, initial.userId);
        return refreshed.token;
      });

      return {
        client,
        agent: client.agent(initial.agentName),
        agentName: initial.agentName,
      };
    })().catch((err) => {
      bootPromise = null;
      throw err;
    });
  }
  return bootPromise;
}

export function resetStreamSessionBoot(): void {
  bootPromise = null;
}
