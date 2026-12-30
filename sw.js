// Project-relative paths work at /FrameTrace/ as well as a custom subdirectory.
const root = self.registration.scope
const prefix = 'frametrace:' + root + ':'
const cacheName = prefix + '1698f58bcddac7b8'
const assets = ["app.js","app.webmanifest","apple-touch-icon.png","demo-a.mp4","demo-b.mp4","icon-192.png","icon-512.png","index.html","licenses.txt","poster.jpg","style.css","worker.js"].map((name) => new URL(name, root).href)
self.addEventListener('install', (event) => {
  event.waitUntil(
    caches
      .open(cacheName)
      .then((cache) =>
        cache.addAll(assets.map((url) => new Request(url, { cache: 'reload', credentials: 'omit' }))),
      ),
  )
})
self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      for (const key of await caches.keys()) {
        if (key.startsWith(prefix) && key !== cacheName) await caches.delete(key)
      }
      await self.clients.claim()
    })(),
  )
})
self.addEventListener('fetch', (event) => {
  const request = event.request
  if (request.method !== 'GET' || !request.url.startsWith(root)) return
  const url = new URL(request.url)
  url.search = url.hash = ''
  const file = url.href === root ? root + 'index.html' : url.href
  if (!assets.includes(file)) return
  event.respondWith(
    (async () => {
      const cache = await caches.open(cacheName)
      const cached = await cache.match(file)
      if (cached) return cached
      const response = await fetch(request)
      if (response.ok && response.status === 200) await cache.put(file, response.clone())
      return response
    })(),
  )
})
