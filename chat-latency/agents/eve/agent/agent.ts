import { defaultSettingsMiddleware, wrapLanguageModel } from "ai";
import { defineAgent } from "eve";
import { host, settings } from "../lib/model";

// eve has no temperature or reply cap of its own; the AI SDK's default settings carry them.
export default defineAgent({
  model: wrapLanguageModel({
    model: host(settings.model),
    middleware: defaultSettingsMiddleware({
      settings: { temperature: settings.temperature, maxOutputTokens: settings.maxOutputTokens },
    }),
  }),
  modelContextWindowTokens: 128_000,
});
