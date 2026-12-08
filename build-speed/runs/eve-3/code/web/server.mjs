import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { extname, join, normalize } from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = fileURLToPath(new URL(".", import.meta.url));
const DIST_DIR = join(__dirname, "dist");
const PORT = Number(process.env.WEB_PORT || 5173);
const BACKEND_URL = (process.env.BACKEND_URL || "").replace(/\/+$/, "");

const MIME_TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".mjs": "application/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".ico": "image/x-icon",
};

const server = createServer(async (req, res) => {
  const urlPath = (req.url || "/").split("?")[0];

  if (urlPath === "/config.js") {
    const payload = `window.__KITEBASE_CONFIG__ = ${JSON.stringify({
      backendUrl: BACKEND_URL,
    })};\n`;
    res.writeHead(200, {
      "Content-Type": "application/javascript; charset=utf-8",
      "Cache-Control": "no-store",
    });
    res.end(payload);
    return;
  }

  const safePath = normalize(urlPath).replace(/^(\.\.[/\\])+/, "");
  const target =
    safePath === "/" || safePath === ""
      ? join(DIST_DIR, "index.html")
      : join(DIST_DIR, safePath);

  try {
    const data = await readFile(target);
    const mime = MIME_TYPES[extname(target)] || "application/octet-stream";
    res.writeHead(200, { "Content-Type": mime });
    res.end(data);
  } catch {
    try {
      const indexHtml = await readFile(join(DIST_DIR, "index.html"));
      res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
      res.end(indexHtml);
    } catch {
      res.writeHead(404, { "Content-Type": "text/plain" });
      res.end("Not found");
    }
  }
});

server.listen(PORT, () => {
  console.log(`Kitebase web app listening on http://localhost:${PORT} (backend=${BACKEND_URL})`);
});
