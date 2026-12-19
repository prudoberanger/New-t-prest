/* T-Presta — service worker (installation PWA + fonctionnement hors ligne de base). */
var CACHE = "tpresta-v7";
var ASSETS = ["./", "./admin/", "./supabase-config.js", "./i18n-a.js", "./i18n-b.js", "./i18n-c.js", "./manifest.webmanifest", "./icons/icon-192.png", "./icons/icon-512.png"];

self.addEventListener("install", function (event) {
  event.waitUntil(
    caches.open(CACHE)
      .then(function (cache) { return cache.addAll(ASSETS); })
      .then(function () { return self.skipWaiting(); })
  );
});

self.addEventListener("activate", function (event) {
  event.waitUntil(
    caches.keys()
      .then(function (keys) {
        return Promise.all(keys.filter(function (k) { return k !== CACHE; }).map(function (k) { return caches.delete(k); }));
      })
      .then(function () { return self.clients.claim(); })
  );
});

self.addEventListener("fetch", function (event) {
  var req = event.request;
  if (req.method !== "GET" || new URL(req.url).origin !== self.location.origin) return;

  /* Pages : réseau d'abord, cache en secours. */
  if (req.mode === "navigate") {
    event.respondWith(
      fetch(req)
        .then(function (res) {
          var copy = res.clone();
          caches.open(CACHE).then(function (c) { c.put(req, copy); });
          return res;
        })
        .catch(function () {
          return caches.match(req).then(function (hit) { return hit || caches.match("./"); });
        })
    );
    return;
  }

  /* Ressources statiques : cache d'abord. */
  event.respondWith(
    caches.match(req).then(function (hit) { return hit || fetch(req); })
  );
});
