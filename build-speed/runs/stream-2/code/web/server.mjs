// Serves the built web app on WEB_PORT and forwards /api/chat to the Go backend at BACKEND_URL.
import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { extname, join, normalize } from "node:path";
import { fileURLToPath } from "node:url";

const port = Number(process.env.WEB_PORT || 5173);
const backend = (process.env.BACKEND_URL || `http://localhost:${process.env.PORT || 8080}`).replace(/\/$/, "");
const dist = join(fileURLToPath(new URL(".", import.meta.url)), "dist");

const types = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".ico": "image/x-icon",
  ".json": "application/json",
};

async function proxyChat(req, res) {
  const chunks = [];
  for await (const chunk of req) chunks.push(chunk);
  try {
    const upstream = await fetch(`${backend}/chat`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: Buffer.concat(chunks),
      signal: AbortSignal.timeout(180_000),
    });
    res.writeHead(upstream.status, { "Content-Type": "application/json" });
    res.end(await upstream.text());
  } catch (error) {
    res.writeHead(502, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ error: `backend unreachable: ${error.message}` }));
  }
}

createServer(async (req, res) => {
  const url = new URL(req.url, "http://localhost");
  if (url.pathname === "/api/chat" && req.method === "POST") return proxyChat(req, res);
  if (url.pathname === "/health") {
    res.writeHead(200, { "Content-Type": "text/plain" });
    return res.end("ok");
  }
  const path = normalize(url.pathname).replace(/^(\.\.[/\\])+/, "");
  for (const file of [join(dist, path), join(dist, "index.html")]) {
    try {
      const body = await readFile(file);
      res.writeHead(200, { "Content-Type": types[extname(file)] || "application/octet-stream", "Cache-Control": "no-store" });
      return res.end(body);
    } catch {}
  }
  res.writeHead(404);
  res.end("not found");
}).listen(port, () => console.log(`web on http://localhost:${port}, backend ${backend}`));
