import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const projectRoot = path.resolve(__dirname, "..", "..");
const knowledgeDir = path.join(projectRoot, "knowledge");
const outputDir = path.resolve(__dirname, "..", "data");
const outputFile = path.join(outputDir, "knowledge-index.json");

function loadEnv(envPath) {
  if (!fs.existsSync(envPath)) return;
  const raw = fs.readFileSync(envPath, "utf8");
  for (const line of raw.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith("#")) continue;
    const eq = trimmed.indexOf("=");
    if (eq === -1) continue;
    const key = trimmed.slice(0, eq).trim();
    const val = trimmed.slice(eq + 1).trim();
    if (!process.env[key]) {
      process.env[key] = val;
    }
  }
}

loadEnv(path.join(projectRoot, ".env"));

const apiKey = process.env.OPENAI_API_KEY;
if (!apiKey) {
  throw new Error("OPENAI_API_KEY is required to build the knowledge embedding index");
}

const files = fs
  .readdirSync(knowledgeDir)
  .filter((f) => f.endsWith(".md"))
  .sort();

const docs = files.map((filename) => {
  const fullPath = path.join(knowledgeDir, filename);
  const content = fs.readFileSync(fullPath, "utf8").trim();
  const titleMatch = content.match(/^#\s+(.+)$/m);
  const title = titleMatch ? titleMatch[1].trim() : filename.replace(/\.md$/, "");
  const slug = filename.replace(/\.md$/, "");
  const embeddingInput = `Document: ${title} (${slug})\n\n${content}`;
  return {
    id: slug,
    filename,
    title,
    content,
    embeddingInput,
  };
});

console.log(`Embedding ${docs.length} knowledge documents with text-embedding-3-small...`);

const response = await fetch("https://api.openai.com/v1/embeddings", {
  method: "POST",
  headers: {
    "Content-Type": "application/json",
    Authorization: `Bearer ${apiKey}`,
  },
  body: JSON.stringify({
    model: "text-embedding-3-small",
    input: docs.map((d) => d.embeddingInput),
  }),
});

if (!response.ok) {
  const errText = await response.text();
  throw new Error(`OpenAI embeddings error ${response.status}: ${errText}`);
}

const json = await response.json();
const embeddingsByIndex = new Map();
for (const item of json.data) {
  embeddingsByIndex.set(item.index, item.embedding);
}

const indexedDocs = docs.map((doc, idx) => {
  const emb = embeddingsByIndex.get(idx);
  if (!emb) throw new Error(`Missing embedding for index ${idx}`);
  return {
    id: doc.id,
    filename: doc.filename,
    title: doc.title,
    content: doc.content,
    embedding: emb,
  };
});

fs.mkdirSync(outputDir, { recursive: true });
fs.writeFileSync(
  outputFile,
  JSON.stringify(
    {
      model: "text-embedding-3-small",
      createdAt: new Date().toISOString(),
      documents: indexedDocs,
    },
    null,
    2,
  ),
);

console.log(`Wrote ${indexedDocs.length} embedded documents to ${outputFile}`);
