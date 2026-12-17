import { defineTool } from "eve/tools";
import { z } from "zod";
import { searchKnowledge } from "../../lib/knowledge";

export default defineTool({
  description:
    "Search Kitebase's official support knowledge base (plans, pricing, billing, Scribe tablet, shipping, returns, warranty, integrations, roles, security, SSO/SCIM, error codes, troubleshooting, and order tracking policies) using hybrid semantic and keyword retrieval.",
  inputSchema: z.object({
    query: z
      .string()
      .min(1)
      .describe("The customer's question or search terms to look up in Kitebase documentation."),
    limit: z
      .number()
      .int()
      .min(1)
      .max(8)
      .optional()
      .describe("Maximum number of relevant documents to return (default 5)."),
  }),
  async execute({ query, limit }) {
    const results = await searchKnowledge(query, limit ?? 5);
    return {
      query,
      results,
    };
  },
});
