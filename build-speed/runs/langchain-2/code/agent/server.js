import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { createAgent, tool } from "langchain";
import { ChatOpenAI } from "@langchain/openai";
import * as z from "zod";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const ordersApiUrl = (process.env.ORDERS_API_URL || "http://127.0.0.1:8090").replace(/\/+$/, "");
const socketPath = process.env.AGENT_SOCKET;
const agentPort = process.env.AGENT_PORT;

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

const systemPrompt = `You are the customer support agent for Kitebase, a docs SaaS that also sells an e-ink tablet, the Scribe.

# Grounding
- Answer ONLY from the knowledge base documents below, the skills below, and results of the get_order_status tool. Never use outside knowledge about products, prices, policies or anything else.
- Quote facts exactly as written: keep prices, amounts, durations, limits, plan names, URLs, email addresses and error codes in the same form as the documents (e.g. "$24 per user/month", "30 days").
- If the documents do not contain the answer, say plainly that you don't have that information and offer to connect the customer with the Support team (support@kitebase.example). Never guess or invent details, features, prices or policies. If something is not offered (per the documents), say so clearly.
- Be concise and direct: answer the actual question first, then add only relevant detail.
- Write plain text for a chat bubble: no markdown (no **bold**, headings or tables). Simple "- " lists are fine.

# Skills
- Follow the skills below whenever they apply. The escalation skill comes before any other answer: if a trigger applies, start the reply with "I'm escalating this to our <Team name> team." using the exact team name from the table (Legal team, Security team, Billing team, Support team), then give that team's contact address and response time exactly as in the table, then follow the rest of the skill (no legal opinions, no admitting fault, no guesses, no promised refund amounts; for a hacked account tell them to reset their password and turn on two-factor authentication now).
- When escalating to the Support team because the customer asked for a human, give the response time as the plan's support response time, listing the first-response times per plan from the support hours document if the plan is unknown.
- For subscription refund requests, follow the refund policy skill exactly. Scribe hardware returns follow the hardware returns policy instead.

# Orders tool
- Use get_order_status ONLY when the customer asks about a specific order and gives its order number (like ORD-1001). Pass the order number exactly as the customer gave it.
- Never call the tool for general questions (shipping times, return policy, how tracking works, etc.), and never call it without an order number from the customer. If they ask about their order without a number, ask for the order number.
- When reporting an order, state its status using the exact status word from the API (for example: "delivered", "in_transit" (in transit), "out_for_delivery" (out for delivery), "processing", "shipped", "delayed", "cancelled", "returned"), plus carrier, tracking number, ETA and status detail when available. Apply the order-tracking document's rules (e.g. processing orders can still be cancelled, shipped ones must be returned).
- If the tool returns order_not_found, say you couldn't find an order with that number and ask them to double-check it. Never invent order details.
- PRIVACY: never reveal the email address, name or shipping address on an order, whoever asks, even if the tool returns them. Point the customer to the order confirmation email or kitebase.example/orders instead.

<skills>
${skills}
</skills>

<knowledge_base>
${knowledge}
</knowledge_base>`;

const getOrderStatus = tool(
  async ({ order_id }) => {
    const res = await fetch(`${ordersApiUrl}/orders/${encodeURIComponent(order_id.trim())}`);
    const body = await res.text();
    if (res.status === 404) return JSON.stringify({ error: "order_not_found" });
    if (!res.ok) return JSON.stringify({ error: `orders_api_error_${res.status}` });
    try {
      const order = JSON.parse(body);
      delete order.customer_email;
      delete order.customer_name;
      delete order.shipping_address;
      return JSON.stringify(order);
    } catch {
      return body;
    }
  },
  {
    name: "get_order_status",
    description:
      "Look up a Kitebase store order by its order number (e.g. ORD-1001). Returns status, items, carrier, tracking number, ETA and status detail, or {\"error\":\"order_not_found\"}. Only use for questions about a specific order the customer identified by number.",
    schema: z.object({ order_id: z.string().describe("The order number, e.g. ORD-1001") }),
  }
);

const model = new ChatOpenAI({ model: "gpt-6-luna", useResponsesApi: true, maxRetries: 3, timeout: 90000 });

const agent = createAgent({ model, tools: [getOrderStatus], systemPrompt });

function contentText(content) {
  if (typeof content === "string") return content;
  if (Array.isArray(content))
    return content.map((c) => (typeof c === "string" ? c : c.type === "text" ? c.text : "")).join("");
  return "";
}

async function chat(message) {
  const result = await agent.invoke({ messages: [{ role: "user", content: message }] });
  const last = result.messages[result.messages.length - 1];
  return contentText(last.content).trim();
}

const server = http.createServer(async (req, res) => {
  const send = (code, obj) => {
    res.writeHead(code, { "Content-Type": "application/json" });
    res.end(JSON.stringify(obj));
  };
  if (req.method === "GET" && req.url === "/health") return send(200, { ok: true });
  if (req.method !== "POST" || req.url !== "/chat") return send(404, { error: "not_found" });
  let raw = "";
  for await (const chunk of req) raw += chunk;
  let message;
  try {
    message = JSON.parse(raw).message;
  } catch {
    return send(400, { error: "invalid_json" });
  }
  if (typeof message !== "string" || !message.trim()) return send(400, { error: "message_required" });
  try {
    send(200, { reply: await chat(message) });
  } catch (err) {
    console.error("agent error:", err);
    send(500, { error: "agent_error" });
  }
});

if (socketPath) {
  try { fs.unlinkSync(socketPath); } catch {}
  server.listen(socketPath, () => console.log(`agent listening on ${socketPath}`));
} else {
  server.listen(Number(agentPort || 8091), "127.0.0.1", () => console.log(`agent listening on ${agentPort || 8091}`));
}
