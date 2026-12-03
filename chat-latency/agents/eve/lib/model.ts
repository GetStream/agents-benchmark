import { createOpenAI } from "@ai-sdk/openai";

function env(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set`);
  return value;
}

// The AI SDK's OpenAI provider at config.yaml's model.base_url. It sends the reply cap as
// max_completion_tokens, which gpt-6-luna requires.
export const host = createOpenAI({
  baseURL: env("CHATBENCH_MODEL_BASE_URL"),
  apiKey: env("CHATBENCH_MODEL_API_KEY"),
});

export const settings = {
  model: env("CHATBENCH_MODEL_NAME"),
  embeddingModel: env("CHATBENCH_EMBEDDING_MODEL"),
  temperature: Number(env("CHATBENCH_TEMPERATURE")),
  maxOutputTokens: Number(env("CHATBENCH_MAX_TOKENS")) || undefined,
  reasoningEffort: env("CHATBENCH_REASONING_EFFORT"),
  topK: Number(process.env.CHATBENCH_TOP_K ?? "4"),
  knowledgeDir: process.env.CHATBENCH_KNOWLEDGE_DIR ?? `${process.cwd()}/knowledge`,
};
