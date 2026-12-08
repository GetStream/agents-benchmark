import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const distDir = path.join(__dirname, "dist");
const port = Number(process.env.WEB_PORT || 5173);
const backendUrl = (process.env.BACKEND_URL || "http://localhost:8080").replace(/\/+$/, "");

const MIME_TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".mjs": "application/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".ico": "image/x-icon",
  ".json": "application/json; charset=utf-8",
  ".woff2": "font/woff2",
};

function renderIndexHtml() {
  const html = fs.readFileSync(path.join(distDir, "index.html"), "utf8");
  const configScript = `<script>window.__BACKEND_URL__ = ${JSON.stringify(backendUrl)};</script>`;
  return html.replace("</head>", `    ${configScript}\n  </head>`);
}

const server = http.createServer((req, res) => {
  const urlPath = (req.url || "/").split("?")[0];

  if (urlPath === "/config.json") {
    res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
    res.end(JSON.stringify({ backendUrl }));
    return;
  }

  let filePath = path.join(distDir, urlPath === "/" ? "index.html" : urlPath);
  const resolved = path.resolve(filePath);
  if (!resolved.startsWith(distDir) || !fs.existsSync(resolved) || fs.statSync(resolved).isDirectory()) {
    res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
    res.end(renderIndexHtml());
    return;
  }

  const ext = path.extname(resolved).toLowerCase();
  if (ext === ".html") {
    res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
    res.end(renderIndexHtml());
    return;
  }

  res.writeHead(200, { "Content-Type": MIME_TYPES[ext] || "application/octet-stream" });
  fs.createReadStream(resolved).pipe(res);
});

server.listen(port, "0.0.0.0", () => {
  console.log(`kitebase-web listening on http://localhost:${port} (backend=${backendUrl})`);
});
