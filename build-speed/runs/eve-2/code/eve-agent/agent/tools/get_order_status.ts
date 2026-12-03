import { defineTool } from "eve/tools";
import { z } from "zod";

export default defineTool({
  description:
    "Look up a Kitebase store order by its order number (like ORD-1001). Returns status, items, carrier, tracking number, ETA and status detail. Use only when the customer asks about a specific order.",
  inputSchema: z.object({
    order_id: z.string().min(1).describe("The order number, e.g. ORD-1001"),
  }),
  async execute({ order_id }) {
    const base = process.env.ORDERS_API_URL;
    if (!base) throw new Error("ORDERS_API_URL is not configured");
    const id = order_id.trim().toUpperCase();
    const response = await fetch(`${base.replace(/\/+$/, "")}/orders/${encodeURIComponent(id)}`);
    if (response.status === 404) return { error: "order_not_found", order_id: id };
    if (!response.ok) throw new Error(`Orders API returned HTTP ${response.status}`);
    const { customer_email: _email, ...order } = (await response.json()) as Record<string, unknown>;
    return order;
  },
});
