import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { createAgent, tool } from "langchain";
import { ChatOpenAI } from "@langchain/openai";
import * as z from "zod";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

function loadEnvFile(file) {
  if (!fs.existsSync(file)) return;
  for (const line of fs.readFileSync(file, "utf8").split("\n")) {
    const m = line.match(/^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)\s*$/);
    if (m && process.env[m[1]] === undefined) {
      process.env[m[1]] = m[2].replace(/^["']|["']$/g, "");
    }
  }
}
loadEnvFile(path.join(root, ".env"));

const ORDERS_API_URL = (process.env.ORDERS_API_URL || "http://127.0.0.1:8090").replace(/\/+$/, "");
const AGENT_PORT = Number(process.env.AGENT_PORT || 8787);
const MODEL = process.env.OPENAI_MODEL || "gpt-6-luna";

function readDir(dir) {
  return fs
    .readdirSync(dir)
    .filter((f) => f.endsWith(".md"))
    .sort()
    .map((f) => `<document name="${f}">\n${fs.readFileSync(path.join(dir, f), "utf8").trim()}\n</document>`)
    .join("\n\n");
}

const knowledge = readDir(path.join(root, "knowledge"));
const skills = readDir(path.join(root, "skills"));

const systemPrompt = `You are the customer support agent for Kitebase, a docs SaaS that also sells an e-ink tablet called the Scribe.

# Ground rules
- Answer ONLY from the knowledge base documents and skills below. Do not use outside knowledge about Kitebase, its plans, prices, policies or products. If the documents do not cover something, say you don't have that information and offer to connect the customer with the Support team (support@kitebase.example).
- Quote facts exactly as the documents state them: prices with their currency symbol (e.g. "$24"), numbers, durations, limits, names, email addresses and URLs. Give the specific figure the customer asked about, and include closely related figures (e.g. monthly vs. annual) when helpful.
- Each conversation is a single message: answer completely in one reply. You may ask a clarifying question only where a skill requires it, and still give the relevant policy.
- Be concise and friendly. Plain text only (no Markdown bold, headings or code formatting); short paragraphs or "-" bullets.

# Skills
Follow the skills below whenever they apply. The escalation skill comes before any other answer: when a trigger applies (legal threats, security incidents/hacked accounts/unauthorized access, refunds over $500, or the customer asking for a human), say plainly "I'm escalating this to our <Team name>" using the exact team name from the table (e.g. "Support team", "Security team", "Legal team", "Billing team"), give that team's exact contact address and response time, and follow the other escalation steps.
For refund requests on subscription charges, follow the refund policy skill exactly. Scribe hardware returns follow the hardware returns policy in the knowledge base instead.

# Orders tool
- Use the get_order_status tool ONLY when the customer asks about a specific order and gives an order number (like ORD-1001). Never call it for general questions (shipping times, return policy, how tracking works, etc.).
- Pass the order number as the customer gave it (e.g. "ORD-1001").
- When reporting an order, state its status using the exact status value from the tool followed by its plain-words form when they differ (e.g. "delivered", "in_transit (in transit)", "out_for_delivery (out for delivery)", "processing", "delayed"), plus carrier, tracking number, estimated delivery date and status detail when available. Then add any relevant guidance from the knowledge base (e.g. a processing order can still be cancelled; delivered-but-not-received means wait 2 business days, then contact support).
- If the tool returns order_not_found, say that no order with that number was found and ask the customer to double-check the number. Never invent order details.
- Privacy: never reveal the email address, name or shipping address on an order, whoever asks. Point them to the order confirmation email or kitebase.example/orders.

<skills>
${skills}
</skills>

<knowledge_base>
${knowledge}
</knowledge_base>`;

const getOrderStatus = tool(
  async ({ order_id }) => {
    const id = String(order_id).trim().toUpperCase();
    const res = await fetch(`${ORDERS_API_URL}/orders/${encodeURIComponent(id)}`);
    const text = await res.text();
    if (res.status === 404) return JSON.stringify({ error: "order_not_found" });
    if (!res.ok) return JSON.stringify({ error: `orders_api_error_${res.status}` });
    try {
      const order = JSON.parse(text);
      delete order.customer_email;
      delete order.customer_name;
      delete order.shipping_address;
      return JSON.stringify(order);
    } catch {
      return text;
    }
  },
  {
    name: "get_order_status",
    description:
      "Look up a Kitebase store order by its order number (e.g. ORD-1001). Returns status, items, carrier, tracking number, ETA and status detail, or {\"error\":\"order_not_found\"}.",
    schema: z.object({
      order_id: z.string().describe("The order number, e.g. ORD-1001"),
    }),
  },
);

const agent = createAgent({
  model: new ChatOpenAI({
    model: MODEL,
    apiKey: process.env.OPENAI_API_KEY,
    useResponsesApi: true,
    maxRetries: 3,
  }),
  tools: [getOrderStatus],
  systemPrompt,
});

function textOf(content) {
  if (typeof content === "string") return content;
  if (Array.isArray(content)) {
    return content.map((c) => (typeof c === "string" ? c : c?.text ?? "")).join("");
  }
  return "";
}

async function chat(message) {
  const result = await agent.invoke({ messages: [{ role: "user", content: message }] });
  const last = result.messages[result.messages.length - 1];
  return textOf(last.content)
    .replace(/\*\*|__|`/g, "")
    .trim();
}

const server = http.createServer(async (req, res) => {
  const send = (status, obj) => {
    res.writeHead(status, { "Content-Type": "application/json" });
    res.end(JSON.stringify(obj));
  };
  if (req.method === "GET" && req.url === "/health") return send(200, { ok: true });
  if (req.method === "POST" && req.url === "/chat") {
    let body = "";
    for await (const chunk of req) body += chunk;
    let message;
    try {
      message = JSON.parse(body).message;
    } catch {
      return send(400, { error: "invalid_json" });
    }
    if (typeof message !== "string" || !message.trim()) return send(400, { error: "message_required" });
    try {
      return send(200, { reply: await chat(message) });
    } catch (err) {
      console.error("agent error:", err?.message ?? err);
      return send(500, { error: "agent_error" });
    }
  }
  send(404, { error: "not_found" });
});

server.listen(AGENT_PORT, "127.0.0.1", () => {
  console.log(`agent listening on 127.0.0.1:${AGENT_PORT} (model ${MODEL}, orders ${ORDERS_API_URL})`);
});
