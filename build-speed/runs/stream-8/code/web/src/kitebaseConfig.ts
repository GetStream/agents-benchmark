declare global {
  interface Window {
    __KITEBASE_CONFIG__?: {
      backendUrl?: string;
    };
  }
}

export function getBackendUrl(): string {
  const fromWindow = window.__KITEBASE_CONFIG__?.backendUrl;
  if (fromWindow) {
    return fromWindow.replace(/\/+$/, "");
  }
  const fromEnv = import.meta.env.VITE_BACKEND_URL as string | undefined;
  if (fromEnv) {
    return fromEnv.replace(/\/+$/, "");
  }
  return "http://localhost:8080";
}

export interface AgentTokenResponse {
  api_key: string;
  user_id: string;
  token: string;
  agent_name: string;
}

export async function fetchAgentToken(userId?: string): Promise<AgentTokenResponse> {
  const base = getBackendUrl();
  const query = userId ? `?user_id=${encodeURIComponent(userId)}` : "";
  const response = await fetch(`${base}/api/agent-token${query}`, {
    method: "GET",
    cache: "no-store",
  });
  if (!response.ok) {
    throw new Error(`Token request failed (${response.status})`);
  }
  return (await response.json()) as AgentTokenResponse;
}
