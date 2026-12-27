// 只缓存应用文件。姓名、记录、备份和导出文件不经过网络。
const prefix = 'class2615-attendance-'
const cacheName = prefix + '__CACHE_ID__'
const files = [
  './',
  'manifest.webmanifest',
  'icon-180.png',
  'icon-512.png',
  'style.css',
  'app.js',
  'engine.js',
  'calendar.json',
  'attendance-template.xlsx',
].map((name) => new URL(name, self.registration.scope).href)
self.addEventListener('install', (event) =>
  event.waitUntil(
    (async () => {
      const cache = await caches.open(cacheName)
      await cache.addAll(files.map((url) => new Request(url, { cache: 'reload' })))
      await self.skipWaiting()
    })(),
  ),
)
self.addEventListener('activate', (event) =>
  event.waitUntil(
    (async () => {
      await Promise.all(
        (await caches.keys())
          .filter((key) => key.startsWith(prefix) && key !== cacheName)
          .map((key) => caches.delete(key)),
      )
      await self.clients.claim()
    })(),
  ),
)
self.addEventListener('fetch', (event) => {
  const request = event.request
  if (request.method !== 'GET') return
  const url = new URL(request.url)
  url.search = ''
  const asset =
    url.href === new URL('index.html', self.registration.scope).href ? self.registration.scope : url.href
  if (!files.includes(asset)) return
  event.respondWith(
    (async () => {
      const cached = await (await caches.open(cacheName)).match(asset)
      return cached || fetch(request)
    })(),
  )
})
