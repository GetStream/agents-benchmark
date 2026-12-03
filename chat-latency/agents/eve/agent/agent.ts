import { defaultSettingsMiddleware, wrapLanguageModel } from "ai";
import { defineAgent } from "eve";
import { host, settings } from "../lib/model";

// eve has no temperature, reply cap or reasoning effort of its own; the AI SDK's default
// settings carry them. host.chat is Chat Completions, as LangChain uses.
export default defineAgent({
  model: wrapLanguageModel({
    model: host.chat(settings.model),
    middleware: defaultSettingsMiddleware({
      settings: {
        temperature: settings.temperature,
        maxOutputTokens: settings.maxOutputTokens,
        providerOptions: { openai: { reasoningEffort: settings.reasoningEffort } },
      },
    }),
  }),
  modelContextWindowTokens: 128_000,
});
