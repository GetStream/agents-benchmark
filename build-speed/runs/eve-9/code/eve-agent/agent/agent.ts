import { defineAgent } from "eve";
import { openai } from "eve/models/openai";

export default defineAgent({
  model: openai("gpt-6-luna"),
  reasoning: "low",
  defaultTools: false,
  modelOptions: {
    providerOptions: {
      openai: {
        store: false,
      },
    },
  },
});
