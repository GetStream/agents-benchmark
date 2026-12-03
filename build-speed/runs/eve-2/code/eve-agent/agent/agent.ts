import { defineAgent } from "eve";
import { openai } from "eve/models/openai";

export default defineAgent({
  model: openai("gpt-6-luna"),
  defaultTools: false,
  modelOptions: {
    providerOptions: {
      // The OpenAI organization has Zero Data Retention: reasoning items can't be
      // referenced by id across steps, so carry them encrypted instead.
      openai: { store: false, include: ["reasoning.encrypted_content"] },
    },
  },
});
