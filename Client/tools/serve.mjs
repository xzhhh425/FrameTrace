import { createServer } from 'node:http'
import { readFile } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'
import { extname, resolve, sep } from 'node:path'
const base = fileURLToPath(new URL('../../dist/web', import.meta.url))
const mimes = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css',
  '.js': 'text/javascript',
  '.webmanifest': 'application/manifest+json',
  '.jpg': 'image/jpeg',
  '.png': 'image/png',
  '.mp4': 'video/mp4',
  '.txt': 'text/plain; charset=utf-8',
  '.wasm': 'application/wasm',
}
const port = Number(process.env.PORT || 49326)
createServer(async (req, res) => {
  try {
    const { pathname } = new URL(req.url, 'http://localhost')
    if (pathname === '/' || pathname === '/FrameTrace') {
      res.writeHead(302, { Location: '/FrameTrace/' }).end()
      return
    }
    if (!pathname.startsWith('/FrameTrace/')) throw new Error()
    const path = resolve(base, decodeURIComponent(pathname.slice(12)) || 'index.html')
    if (!path.startsWith(base + sep)) throw new Error()
    const bytes = await readFile(path)
    res.writeHead(200, {
      'Content-Type': mimes[extname(path)] || 'application/octet-stream',
      'Cache-Control': 'no-cache',
      'Content-Length': bytes.length,
    })
    res.end(bytes)
  } catch {
    res.writeHead(404).end('Not found')
  }
}).listen(port, '127.0.0.1', () => console.info('FrameTrace → http://127.0.0.1:' + port + '/FrameTrace/'))
