// Cache offline da TV Couve Flor.
// Estratégia: sempre tenta a REDE primeiro (pega imagem nova assim que você
// troca no GitHub). Se a rede falhar ou demorar, usa a última cópia guardada.
// Vídeos não são guardados (são grandes e usam download parcial).

const CACHE = "tvcf-v1";
const TIMEOUT_MS = 8000;

self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (e) => e.waitUntil(self.clients.claim()));

function cacheKey(url) {
  // ignora "?retry=..." etc., assim a nova tentativa acha a mesma cópia
  return url.origin + url.pathname;
}

function fetchWithTimeout(req) {
  return new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error("timeout")), TIMEOUT_MS);
    fetch(req).then(
      (r) => { clearTimeout(t); resolve(r); },
      (e) => { clearTimeout(t); reject(e); }
    );
  });
}

async function networkFirst(req, url) {
  const key = cacheKey(url);
  const cache = await caches.open(CACHE);
  try {
    const res = await fetchWithTimeout(req);
    if (res.ok && res.type === "basic") cache.put(key, res.clone());
    return res;
  } catch (e) {
    const cached = await cache.match(key);
    if (cached) return cached;
    throw e;
  }
}

// A página procura os arquivos com HEAD. Sem internet, responde "existe"
// se tivermos a cópia guardada; se o GitHub disser 404, apaga a cópia.
async function headFallback(req, url) {
  const key = cacheKey(url);
  const cache = await caches.open(CACHE);
  try {
    const res = await fetchWithTimeout(req);
    if (res.status === 404) cache.delete(key);
    return res;
  } catch (e) {
    const cached = await cache.match(key);
    if (cached) return new Response(null, { status: 200, headers: cached.headers });
    return new Response(null, { status: 504 });
  }
}

self.addEventListener("fetch", (e) => {
  const req = e.request;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;
  if (url.searchParams.has("ping")) return;          // teste de conexão: sempre rede
  if (url.pathname.startsWith("/upload")) return;    // futuro gestor: sem cache
  if (/\.(mp4|webm|mov|m4v)$/i.test(url.pathname)) return; // vídeos: direto da rede

  if (req.method === "HEAD") { e.respondWith(headFallback(req, url)); return; }
  if (req.method !== "GET") return;
  e.respondWith(networkFirst(req, url));
});
