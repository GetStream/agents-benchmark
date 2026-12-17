import { StreamAgents } from "@stream-io/stream-agents";

declare global {
  interface Window {
    __KITEBASE_CONFIG__?: {
      backendUrl?: string;
    };
  }
}

export interface SessionBoot {
  api: StreamAgents;
  agentName: string;
}

interface TokenPayload {
  api_key: string;
  user_id: string;
  token: string;
  agent_name: string;
}

function getBackendUrl(): string {
  const fromWindow = window.__KITEBASE_CONFIG__?.backendUrl;
  if (fromWindow && fromWindow.trim()) {
    return fromWindow.replace(/\/+$/, "");
  }
  const fromEnv = import.meta.env.VITE_BACKEND_URL as string | undefined;
  if (fromEnv && fromEnv.trim()) {
    return fromEnv.replace(/\/+$/, "");
  }
  return "http://localhost:21133";
}

async function fetchToken(backendUrl: string, userId?: string): Promise<TokenPayload> {
  const query = userId ? `?user_id=${encodeURIComponent(userId)}` : "";
  const res = await fetch(`${backendUrl}/api/token${query}`, {
    method: "GET",
    headers: { Accept: "application/json" },
  });
  if (!res.ok) {
    throw new Error(`Token request failed (${res.status})`);
  }
  return (await res.json()) as TokenPayload;
}

let bootPromise: Promise<SessionBoot> | null = null;

export function bootStreamAgents(): Promise<SessionBoot> {
  if (bootPromise) return bootPromise;
  bootPromise = (async () => {
    const backendUrl = getBackendUrl();
    const initial = await fetchToken(backendUrl);
    const api = new StreamAgents({
      apiKey: initial.api_key,
      apiSecret: "",
    });

    let firstToken: string | null = initial.token;
    await api.setUser(initial.user_id, async () => {
      if (firstToken) {
        const t = firstToken;
        firstToken = null;
        return t;
      }
      const refreshed = await fetchToken(backendUrl, initial.user_id);
      return refreshed.token;
    });

    return {
      api,
      agentName: initial.agent_name,
    };
  })();
  return bootPromise;
}
