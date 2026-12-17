import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { extname, join, normalize } from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = fileURLToPath(new URL(".", import.meta.url));
const distDir = join(__dirname, "dist");
const port = Number(process.env.WEB_PORT || process.env.PORT || 5173);
const backendUrl = (process.env.BACKEND_URL || "http://localhost:8080").replace(/\/+$/, "");

const MIME_TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".mjs": "application/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".ico": "image/x-icon",
  ".json": "application/json; charset=utf-8",
  ".woff2": "font/woff2",
};

const indexTemplate = await readFile(join(distDir, "index.html"), "utf8");
const configScript = `<script>window.__KITEBASE_CONFIG__ = ${JSON.stringify({ backendUrl })};</script>`;
const indexHtml = indexTemplate.replace("<!--__KITEBASE_CONFIG__-->", configScript);

const server = createServer(async (req, res) => {
  try {
    const urlPath = (req.url || "/").split("?")[0];
    if (urlPath === "/api/config") {
      res.writeHead(200, { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" });
      res.end(JSON.stringify({ backendUrl }));
      return;
    }

    if (urlPath === "/" || urlPath === "/index.html") {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" });
      res.end(indexHtml);
      return;
    }

    const safePath = normalize(urlPath).replace(/^(\.\.[/\\])+/, "");
    const filePath = join(distDir, safePath);
    if (!filePath.startsWith(distDir)) {
      res.writeHead(403).end("Forbidden");
      return;
    }

    try {
      const data = await readFile(filePath);
      const ext = extname(filePath);
      res.writeHead(200, { "Content-Type": MIME_TYPES[ext] || "application/octet-stream" });
      res.end(data);
    } catch {
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" });
      res.end(indexHtml);
    }
  } catch (err) {
    res.writeHead(500, { "Content-Type": "text/plain" });
    res.end(String(err));
  }
});

server.listen(port, "0.0.0.0", () => {
  console.log(`Kitebase Support web server listening on http://localhost:${port} (backend: ${backendUrl})`);
});
