import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const distDir = path.join(__dirname, "dist");
const port = Number(process.env.WEB_PORT || process.env.PORT || 3000);
const backendUrl = process.env.BACKEND_URL || "http://localhost:8080";

const MIME_TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".ico": "image/x-icon",
  ".json": "application/json; charset=utf-8",
  ".woff2": "font/woff2",
};

const indexTemplate = fs.readFileSync(path.join(distDir, "index.html"), "utf8");
const configScript = `<script>window.__KITEBASE_CONFIG__=${JSON.stringify({ backendUrl })};</script>`;
const renderedIndex = indexTemplate.replace("<!--__KITEBASE_CONFIG__-->", configScript);

const server = http.createServer(async (req, res) => {
  const urlPath = (req.url || "/").split("?")[0];

  // Same-origin proxy to BACKEND_URL/chat to avoid any cross-origin/LNA browser issues
  if (urlPath === "/api/chat" && req.method === "POST") {
    try {
      const chunks = [];
      for await (const chunk of req) chunks.push(chunk);
      const body = Buffer.concat(chunks);
      const target = `${backendUrl.replace(/\/+$/, "")}/chat`;
      const headers = { "Content-Type": "application/json" };
      if (req.headers["x-session-id"]) {
        headers["X-Session-Id"] = String(req.headers["x-session-id"]);
      }
      const upstream = await fetch(target, {
        method: "POST",
        headers,
        body,
      });
      const respBody = Buffer.from(await upstream.arrayBuffer());
      const outHeaders = {
        "Content-Type": upstream.headers.get("content-type") || "application/json",
      };
      const sid = upstream.headers.get("x-session-id");
      if (sid) outHeaders["X-Session-Id"] = sid;
      res.writeHead(upstream.status, outHeaders);
      res.end(respBody);
    } catch (err) {
      res.writeHead(502, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ error: String(err) }));
    }
    return;
  }

  if (urlPath === "/" || urlPath === "/index.html") {
    res.writeHead(200, {
      "Content-Type": "text/html; charset=utf-8",
      "Cache-Control": "no-store",
    });
    res.end(renderedIndex);
    return;
  }

  const safePath = path.normalize(urlPath).replace(/^(\.\.(\/|\\|$))+/, "");
  const filePath = path.join(distDir, safePath);
  if (filePath.startsWith(distDir) && fs.existsSync(filePath) && fs.statSync(filePath).isFile()) {
    const ext = path.extname(filePath).toLowerCase();
    res.writeHead(200, {
      "Content-Type": MIME_TYPES[ext] || "application/octet-stream",
      "Cache-Control": "public, max-age=3600",
    });
    fs.createReadStream(filePath).pipe(res);
    return;
  }

  // SPA fallback
  res.writeHead(200, {
    "Content-Type": "text/html; charset=utf-8",
    "Cache-Control": "no-store",
  });
  res.end(renderedIndex);
});

server.listen(port, "0.0.0.0", () => {
  console.log(`Kitebase web app listening on http://localhost:${port} (backend=${backendUrl})`);
});

process.on("SIGTERM", () => server.close(() => process.exit(0)));
process.on("SIGINT", () => server.close(() => process.exit(0)));
