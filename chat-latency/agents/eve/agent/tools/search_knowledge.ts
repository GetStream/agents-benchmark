import { defineTool } from "eve/tools";
import { z } from "zod";
import { search } from "../../lib/knowledge";

export default defineTool({
  description: "Search Kitebase's knowledge base and return the passages that answer the query.",
  inputSchema: z.object({ query: z.string().min(1) }),
  async execute({ query }) {
    return search(query);
  },
});
