import { createOpenAICompatible } from "@ai-sdk/openai-compatible";

function env(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set`);
  return value;
}

// The Nebius AI Studio endpoint, through the AI SDK's OpenAI-compatible provider.
export const host = createOpenAICompatible({
  name: "nebius",
  baseURL: env("CHATBENCH_MODEL_BASE_URL"),
  apiKey: env("CHATBENCH_MODEL_API_KEY"),
  includeUsage: true,
});

export const settings = {
  model: env("CHATBENCH_MODEL_NAME"),
  embeddingModel: env("CHATBENCH_EMBEDDING_MODEL"),
  temperature: Number(env("CHATBENCH_TEMPERATURE")),
  maxOutputTokens: Number(env("CHATBENCH_MAX_TOKENS")) || undefined,
  topK: Number(process.env.CHATBENCH_TOP_K ?? "4"),
  knowledgeDir: process.env.CHATBENCH_KNOWLEDGE_DIR ?? `${process.cwd()}/knowledge`,
};
