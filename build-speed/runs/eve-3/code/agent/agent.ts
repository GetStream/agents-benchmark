import { defineAgent } from "eve";
import { openai } from "eve/models/openai";

export default defineAgent({
  model: openai("gpt-6-luna"),
  defaultTools: false,
  modelOptions: {
    providerOptions: {
      // The OpenAI org uses Zero Data Retention, so responses can't be referenced by stored id.
      openai: { store: false, include: ["reasoning.encrypted_content"] },
    },
  },
});
