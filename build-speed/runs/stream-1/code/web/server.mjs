// Serves the built web app on WEB_PORT and forwards /api/chat to the Go backend at BACKEND_URL.
import { createServer } from 'node:http'
import { readFile, stat } from 'node:fs/promises'
import { extname, join, normalize } from 'node:path'
import { fileURLToPath } from 'node:url'

const port = Number(process.env.WEB_PORT ?? 5173)
const backend = (process.env.BACKEND_URL ?? `http://localhost:${process.env.PORT ?? 8080}`).replace(/\/$/, '')
const root = join(fileURLToPath(new URL('.', import.meta.url)), 'dist')

const types = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.json': 'application/json',
}

async function proxyChat(request, response) {
  const chunks = []
  for await (const chunk of request) chunks.push(chunk)
  try {
    const upstream = await fetch(`${backend}/chat`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: Buffer.concat(chunks),
      signal: AbortSignal.timeout(400_000),
    })
    response.writeHead(upstream.status, { 'Content-Type': 'application/json' })
    response.end(await upstream.text())
  } catch (error) {
    response.writeHead(502, { 'Content-Type': 'application/json' })
    response.end(JSON.stringify({ error: `backend unreachable: ${error.message}` }))
  }
}

async function serveFile(pathname, response) {
  let file = normalize(join(root, decodeURIComponent(pathname)))
  if (!file.startsWith(root)) file = join(root, 'index.html')
  try {
    if ((await stat(file)).isDirectory()) file = join(file, 'index.html')
  } catch {
    file = join(root, 'index.html')
  }
  const body = await readFile(file)
  response.writeHead(200, {
    'Content-Type': types[extname(file)] ?? 'application/octet-stream',
    'Cache-Control': 'no-store',
  })
  response.end(body)
}

createServer(async (request, response) => {
  const { pathname } = new URL(request.url, 'http://localhost')
  try {
    if (pathname === '/api/chat' && request.method === 'POST') return await proxyChat(request, response)
    if (pathname === '/health') {
      response.writeHead(200, { 'Content-Type': 'text/plain' })
      return response.end('ok')
    }
    return await serveFile(pathname, response)
  } catch (error) {
    response.writeHead(500, { 'Content-Type': 'text/plain' })
    response.end(String(error))
  }
}).listen(port, () => console.log(`web listening on :${port}, backend ${backend}`))
