import { defineTool } from "eve/tools";
import { z } from "zod";

export default defineTool({
  description:
    "Look up a Kitebase store order by its order number (like ORD-1001): status, items, carrier, tracking number, ETA and status detail. Use only when the customer asks about a specific order.",
  inputSchema: z.object({
    order_id: z.string().min(1).describe("The order number, for example ORD-1001"),
  }),
  async execute({ order_id }, ctx) {
    const base = (process.env.ORDERS_API_URL ?? "http://127.0.0.1:8090").replace(/\/+$/, "");
    const id = order_id.trim().toUpperCase();
    const response = await fetch(`${base}/orders/${encodeURIComponent(id)}`, {
      signal: ctx.abortSignal,
    });
    if (response.status === 404) return { error: "order_not_found", order_id: id };
    if (!response.ok) throw new Error(`Orders API returned HTTP ${response.status}`);
    const order = (await response.json()) as Record<string, unknown>;
    const { customer_email: _email, customer_name: _name, shipping_address: _address, ...safe } = order;
    return safe;
  },
});
