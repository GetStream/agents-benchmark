import { readdir, readFile } from "node:fs/promises";
import { join } from "node:path";
import { cosineSimilarity, embed, embedMany } from "ai";
import { host, settings } from "./model";

interface Passage {
  source: string;
  text: string;
  vector: number[];
}

const chunkSize = 1000;
const chunkOverlap = 100;

// chunks splits a document on blank lines into pieces of at most chunkSize characters, each
// starting with the end of the one before, as LangChain's splitter does in the other agent.
function chunks(text: string): string[] {
  const pieces: string[] = [];
  let current = "";
  for (const paragraph of text.split(/\n\s*\n/)) {
    if (current && current.length + paragraph.length + 2 > chunkSize) {
      pieces.push(current);
      current = current.slice(-chunkOverlap);
    }
    current = current ? `${current}\n\n${paragraph}` : paragraph;
  }
  if (current) pieces.push(current);
  return pieces;
}

async function load(): Promise<Passage[]> {
  const files = (await readdir(settings.knowledgeDir)).filter((name) => name.endsWith(".md")).sort();
  const pieces: { source: string; text: string }[] = [];
  for (const name of files) {
    const text = await readFile(join(settings.knowledgeDir, name), "utf8");
    for (const piece of chunks(text)) pieces.push({ source: name, text: piece });
  }
  const { embeddings } = await embedMany({
    model: host.embeddingModel(settings.embeddingModel),
    values: pieces.map((piece) => piece.text),
  });
  return pieces.map((piece, i) => ({ ...piece, vector: embeddings[i] }));
}

// The knowledge base is embedded once per process, in memory, starting at import.
const passages = load();

export async function search(query: string): Promise<string> {
  const [all, { embedding }] = await Promise.all([
    passages,
    embed({ model: host.embeddingModel(settings.embeddingModel), value: query }),
  ]);
  return all
    .map((passage) => ({ passage, score: cosineSimilarity(embedding, passage.vector) }))
    .sort((a, b) => b.score - a.score)
    .slice(0, settings.topK)
    .map(({ passage }) => `[${passage.source}]\n${passage.text}`)
    .join("\n\n");
}
