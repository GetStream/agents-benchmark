import { defineTool } from "eve/tools";
import { z } from "zod";

interface RawOrder {
  order_id?: string;
  status?: string;
  items?: string[];
  carrier?: string | null;
  tracking_number?: string | null;
  eta?: string | null;
  status_detail?: string | null;
  customer_email?: string;
  customer_name?: string;
  shipping_address?: string;
  [key: string]: unknown;
}

export default defineTool({
  description:
    "Look up the live status of a specific Kitebase store order by order_id (for example, ORD-1001). Only call this tool when the customer asks about a specific order.",
  inputSchema: z.object({
    order_id: z
      .string()
      .min(1)
      .describe("The Kitebase store order number, e.g. ORD-1001."),
  }),
  async execute({ order_id }, ctx) {
    const normalizedId = order_id.trim().toUpperCase();
    const baseUrl = (process.env.ORDERS_API_URL || "http://127.0.0.1:8090").replace(/\/+$/, "");
    const url = `${baseUrl}/orders/${encodeURIComponent(normalizedId)}`;

    const response = await fetch(url, {
      method: "GET",
      headers: { Accept: "application/json" },
      signal: ctx.abortSignal,
    });

    if (response.status === 404) {
      return {
        error: "order_not_found",
        order_id: normalizedId,
      };
    }

    if (!response.ok) {
      throw new Error(`Orders API returned HTTP ${response.status}`);
    }

    const raw = (await response.json()) as RawOrder;
    // Redact PII fields per Kitebase privacy policy (never reveal email, name, or shipping address).
    return {
      order_id: raw.order_id ?? normalizedId,
      status: raw.status ?? null,
      items: raw.items ?? [],
      carrier: raw.carrier ?? null,
      tracking_number: raw.tracking_number ?? null,
      eta: raw.eta ?? null,
      status_detail: raw.status_detail ?? null,
    };
  },
});
