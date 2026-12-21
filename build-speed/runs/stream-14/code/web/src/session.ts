import { StreamAgents } from "@stream-io/stream-agents";

export interface AgentSessionBootstrap {
  client: StreamAgents;
  agentName: string;
}

interface RuntimeConfig {
  backendUrl?: string;
}

interface AgentTokenPayload {
  api_key: string;
  agent_name: string;
  user_id: string;
  token: string;
}

let cachedBackendUrl: string | null = null;

async function resolveBackendUrl(): Promise<string> {
  if (cachedBackendUrl !== null) {
    return cachedBackendUrl;
  }
  try {
    const res = await fetch("/config.json", { cache: "no-store" });
    if (res.ok) {
      const cfg = (await res.json()) as RuntimeConfig;
      if (cfg.backendUrl) {
        cachedBackendUrl = cfg.backendUrl.replace(/\/+$/, "");
        return cachedBackendUrl;
      }
    }
  } catch {
    // Fallback to same origin if /config.json is unavailable.
  }
  cachedBackendUrl = "";
  return cachedBackendUrl;
}

async function fetchAgentToken(userId?: string): Promise<AgentTokenPayload> {
  const baseUrl = await resolveBackendUrl();
  const query = userId ? `?user_id=${encodeURIComponent(userId)}` : "";
  const res = await fetch(`${baseUrl}/api/agent-token${query}`, {
    method: "GET",
    cache: "no-store",
  });
  if (!res.ok) {
    throw new Error(`Could not connect to support backend (${res.status})`);
  }
  return (await res.json()) as AgentTokenPayload;
}

let bootstrapPromise: Promise<AgentSessionBootstrap> | null = null;

export function getAgentBootstrap(): Promise<AgentSessionBootstrap> {
  if (!bootstrapPromise) {
    bootstrapPromise = (async () => {
      const initial = await fetchAgentToken();
      const client = new StreamAgents({
        apiKey: initial.api_key,
        apiSecret: "",
      });

      let firstToken: string | null = initial.token;
      await client.setUser(initial.user_id, async () => {
        if (firstToken) {
          const t = firstToken;
          firstToken = null;
          return t;
        }
        const refreshed = await fetchAgentToken(initial.user_id);
        return refreshed.token;
      });

      return {
        client,
        agentName: initial.agent_name,
      };
    })().catch((err) => {
      bootstrapPromise = null;
      throw err;
    });
  }
  return bootstrapPromise;
}

export function resetAgentBootstrap(): void {
  bootstrapPromise = null;
}
