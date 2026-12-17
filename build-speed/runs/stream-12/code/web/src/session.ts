import { StreamAgents, Tools } from "@stream-io/stream-agents";
import { z } from "zod";

export interface RuntimeConfig {
  backendUrl: string;
}

export interface AgentBoot {
  client: StreamAgents;
  agentName: string;
  tools: Tools;
  backendUrl: string;
}

interface TokenPayload {
  api_key: string;
  user_id: string;
  token: string;
  agent_name: string;
}

async function fetchConfig(): Promise<RuntimeConfig> {
  try {
    const res = await fetch("/config.json", { cache: "no-store" });
    if (res.ok) {
      const data = (await res.json()) as Partial<RuntimeConfig>;
      if (data.backendUrl) {
        return { backendUrl: data.backendUrl.replace(/\/+$/, "") };
      }
    }
  } catch {
    // fallback for Vite dev server
  }
  const fallback = (import.meta.env.VITE_BACKEND_URL as string | undefined) || "http://localhost:8080";
  return { backendUrl: fallback.replace(/\/+$/, "") };
}

async function fetchToken(backendUrl: string, userId?: string): Promise<TokenPayload> {
  const qs = userId ? `?user_id=${encodeURIComponent(userId)}` : "";
  const res = await fetch(`${backendUrl}/api/token${qs}`, { cache: "no-store" });
  if (!res.ok) {
    throw new Error(`Failed to obtain agent token (${res.status})`);
  }
  return (await res.json()) as TokenPayload;
}

function createOrderTools(backendUrl: string): Tools {
  return new Tools().register({
    name: "get_order_status",
    description:
      "Look up the live status, items, carrier, tracking number, and ETA of a specific Kitebase store order by order_id (for example ORD-1001). Only call this when the customer asks about a specific order.",
    parameters: z.object({
      order_id: z
        .string()
        .describe("The Kitebase store order number to look up, such as ORD-1001"),
    }),
    run: async ({ order_id }) => {
      const normalized = order_id.trim().toUpperCase();
      const res = await fetch(
        `${backendUrl}/api/orders/${encodeURIComponent(normalized)}`,
        { cache: "no-store" },
      );
      if (res.status === 404) {
        return { error: "order_not_found" };
      }
      if (!res.ok) {
        throw new Error("Could not reach the orders service right now.");
      }
      return res.json();
    },
  });
}

let bootPromise: Promise<AgentBoot> | null = null;

export function bootStreamAgents(): Promise<AgentBoot> {
  if (!bootPromise) {
    bootPromise = (async () => {
      const { backendUrl } = await fetchConfig();
      const initial = await fetchToken(backendUrl);
      const client = new StreamAgents({
        apiKey: initial.api_key,
        apiSecret: "",
      });

      let firstCall = true;
      await client.setUser(initial.user_id, async () => {
        if (firstCall) {
          firstCall = false;
          return initial.token;
        }
        const refreshed = await fetchToken(backendUrl, initial.user_id);
        return refreshed.token;
      });

      const tools = createOrderTools(backendUrl);
      return {
        client,
        agentName: initial.agent_name,
        tools,
        backendUrl,
      };
    })().catch((err) => {
      bootPromise = null;
      throw err;
    });
  }
  return bootPromise;
}
