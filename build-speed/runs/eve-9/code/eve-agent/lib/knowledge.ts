import fs from "node:fs";
import path from "node:path";

export interface KnowledgeDoc {
  id: string;
  filename: string;
  title: string;
  content: string;
  embedding: number[];
}

interface KnowledgeIndexFile {
  model: string;
  documents: KnowledgeDoc[];
}

export interface SearchHit {
  id: string;
  source: string;
  title: string;
  score: number;
  content: string;
}

interface PreparedDoc extends KnowledgeDoc {
  tokens: string[];
  termFreq: Map<string, number>;
  titleTokens: Set<string>;
  norm: number;
}

const STOP_WORDS = new Set([
  "a", "an", "and", "are", "as", "at", "be", "but", "by", "can", "do", "does",
  "for", "from", "has", "have", "how", "i", "if", "in", "is", "it", "its",
  "me", "my", "of", "on", "or", "our", "s", "t", "that", "the", "their",
  "there", "they", "this", "to", "us", "was", "we", "what", "when", "where",
  "which", "who", "will", "with", "you", "your",
]);

function tokenize(text: string): string[] {
  const lower = text.toLowerCase();
  const matches = lower.match(/[a-z0-9]+(?:-[a-z0-9]+)*/g) ?? [];
  const tokens: string[] = [];
  for (const raw of matches) {
    if (!STOP_WORDS.has(raw) && raw.length > 1) {
      tokens.push(raw);
    }
    if (raw.includes("-")) {
      for (const part of raw.split("-")) {
        if (part.length > 1 && !STOP_WORDS.has(part)) {
          tokens.push(part);
        }
      }
    }
  }
  return tokens;
}

function l2Norm(vec: number[]): number {
  let sum = 0;
  for (let i = 0; i < vec.length; i++) {
    sum += vec[i] * vec[i];
  }
  return Math.sqrt(sum) || 1;
}

function cosineSimilarity(a: number[], aNorm: number, b: number[], bNorm: number): number {
  const len = Math.min(a.length, b.length);
  let dot = 0;
  for (let i = 0; i < len; i++) {
    dot += a[i] * b[i];
  }
  return dot / (aNorm * bNorm);
}

let cachedIndex: {
  model: string;
  docs: PreparedDoc[];
  docFreq: Map<string, number>;
  avgDocLen: number;
} | null = null;

function resolveIndexPath(): string {
  const candidates = [
    process.env.KNOWLEDGE_INDEX_PATH,
    path.resolve(process.cwd(), "data/knowledge-index.json"),
    path.resolve(process.cwd(), "eve-agent/data/knowledge-index.json"),
  ].filter((p): p is string => Boolean(p));

  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) {
      return candidate;
    }
  }
  throw new Error(`Knowledge index not found. Checked: ${candidates.join(", ")}`);
}

function loadIndex() {
  if (cachedIndex) return cachedIndex;

  const indexPath = resolveIndexPath();
  const parsed = JSON.parse(fs.readFileSync(indexPath, "utf8")) as KnowledgeIndexFile;
  const docFreq = new Map<string, number>();
  let totalLen = 0;

  const docs: PreparedDoc[] = parsed.documents.map((doc) => {
    const tokens = tokenize(`${doc.title} ${doc.id.replace(/-/g, " ")} ${doc.content}`);
    const titleTokens = new Set(tokenize(`${doc.title} ${doc.id.replace(/-/g, " ")}`));
    const termFreq = new Map<string, number>();
    for (const tok of tokens) {
      termFreq.set(tok, (termFreq.get(tok) ?? 0) + 1);
    }
    for (const uniqueTok of termFreq.keys()) {
      docFreq.set(uniqueTok, (docFreq.get(uniqueTok) ?? 0) + 1);
    }
    totalLen += tokens.length;
    return {
      ...doc,
      tokens,
      termFreq,
      titleTokens,
      norm: l2Norm(doc.embedding),
    };
  });

  cachedIndex = {
    model: parsed.model || "text-embedding-3-small",
    docs,
    docFreq,
    avgDocLen: docs.length > 0 ? totalLen / docs.length : 1,
  };
  return cachedIndex;
}

async function embedQuery(query: string, model: string): Promise<number[] | null> {
  const apiKey = process.env.OPENAI_API_KEY;
  if (!apiKey) return null;

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 8000);
  try {
    const resp = await fetch("https://api.openai.com/v1/embeddings", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${apiKey}`,
      },
      body: JSON.stringify({ model, input: query }),
      signal: controller.signal,
    });
    if (!resp.ok) return null;
    const data = (await resp.json()) as { data?: Array<{ embedding?: number[] }> };
    return data.data?.[0]?.embedding ?? null;
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

export async function searchKnowledge(query: string, limit = 5): Promise<SearchHit[]> {
  const index = loadIndex();
  const topK = Math.max(1, Math.min(limit, 8));
  const queryTokens = tokenize(query);
  const N = index.docs.length;
  const k1 = 1.5;
  const b = 0.75;

  // 1. Lexical BM25 scores
  const bm25Scores = index.docs.map((doc) => {
    let score = 0;
    const dl = doc.tokens.length || 1;
    for (const tok of queryTokens) {
      const tf = doc.termFreq.get(tok) ?? 0;
      if (tf === 0) continue;
      const df = index.docFreq.get(tok) ?? 0;
      const idf = Math.log(1 + (N - df + 0.5) / (df + 0.5));
      const tfNorm = (tf * (k1 + 1)) / (tf + k1 * (1 - b + b * (dl / index.avgDocLen)));
      const titleBoost = doc.titleTokens.has(tok) ? 1.35 : 1.0;
      score += idf * tfNorm * titleBoost;
    }
    return score;
  });

  // 2. Semantic embedding cosine similarity
  const queryEmbedding = await embedQuery(query, index.model);
  let vectorScores: number[] | null = null;
  if (queryEmbedding) {
    const qNorm = l2Norm(queryEmbedding);
    vectorScores = index.docs.map((doc) =>
      cosineSimilarity(queryEmbedding, qNorm, doc.embedding, doc.norm),
    );
  }

  // 3. Hybrid Reciprocal Rank Fusion (RRF) + direct similarity blend
  const bm25Order = index.docs
    .map((_, idx) => idx)
    .sort((a, bIdx) => bm25Scores[bIdx] - bm25Scores[a]);
  const bm25Rank = new Map<number, number>();
  bm25Order.forEach((docIdx, rank) => {
    if (bm25Scores[docIdx] > 0) bm25Rank.set(docIdx, rank + 1);
  });

  const vectorRank = new Map<number, number>();
  if (vectorScores) {
    const vecOrder = index.docs
      .map((_, idx) => idx)
      .sort((a, bIdx) => vectorScores![bIdx] - vectorScores![a]);
    vecOrder.forEach((docIdx, rank) => vectorRank.set(docIdx, rank + 1));
  }

  const rrfK = 20;
  const combined = index.docs.map((doc, idx) => {
    const vRank = vectorRank.get(idx);
    const bRank = bm25Rank.get(idx);
    let rrf = 0;
    if (vRank !== undefined) rrf += 1.2 / (rrfK + vRank);
    if (bRank !== undefined) rrf += 1.0 / (rrfK + bRank);
    const vecBonus = vectorScores ? Math.max(0, vectorScores[idx]) * 0.05 : 0;
    return {
      doc,
      score: Number((rrf + vecBonus).toFixed(6)),
    };
  });

  combined.sort((a, bItem) => bItem.score - a.score);

  return combined.slice(0, topK).map(({ doc, score }) => ({
    id: doc.id,
    source: `knowledge/${doc.filename}`,
    title: doc.title,
    score,
    content: doc.content,
  }));
}
