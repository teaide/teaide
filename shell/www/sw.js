// TeaIDE's service worker, registered only by a paired device. It keeps the shell's files (scripts, styles, fonts,
// icons and offline.html), always asking the network first and taking its kept copy when the network fails or has not
// answered within a few seconds; it never keeps the page itself or any data: the log,
// widgets and files only travel over the WebSocket, and /device, /push-key, /pair, /unpair, /ws and /collab/* are never
// cached (only GETs of the shell's own file types are). The screens main.js loads on first show (main.<screen>.js,
// shell/www/dune) are kept at install too. A page load the core does not answer within a few seconds gets
// offline.html, which says the computer cannot be reached and reloads by itself once the core answers again.
// It shows Web Push notifications and opens the item a notification is about.
importScripts("host.js");
const shell = "teaide-shell-7";

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches
      .open(shell)
      .then((cache) => cache.addAll(["offline.html", "host.js", "main.js", "main.Conversation.view.js", "main.Devices.view.js", "main.Hosts.view.js", "main.Store.view.js", "main.Store.appView.js", "main.Notices.view.js", "main.Palette.view.js", "main.Portal.view.js", "main.Queue.view.js", "main.Threads.view.js", "display.js", "layer.js", "drawing.js", "swipe.js", "ticker.js", "clock.js", "start.js", "home.js", "shot.js", "chat-attach.js", "page-hand.js", "chat-dictation.mjs", "connect.js", "kit.js", "kit.css", "shell.css", "workbench.css", "start.css", "home.css", "first-run.css", "canvas.css", "manifest.webmanifest", "icons/icon-192.png", "icons/apple-touch-icon.png", "icons/badge-96.png"]))
      .catch(() => null)
      .then(() => self.skipWaiting()),
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((names) => Promise.all(names.filter((name) => name !== shell).map((name) => caches.delete(name))))
      .then(() => self.clients.claim()),
  );
});

self.addEventListener("fetch", (event) => {
  const url = new URL(event.request.url);
  const action = TeaideHost.resource(event.request.method, url.origin, self.location.origin, event.request.mode, url.pathname);
  if (action === "pass") return;
  const key = url.pathname.slice(1);
  const network = {
    request: (mode) => {
      const response = fetch(event.request);
      if (mode === "asset") {
        event.waitUntil(response.then((answer) => {
          if (!answer.ok) return;
          const copy = answer.clone();
          return caches.open(shell).then((cache) => cache.put(key, copy));
        }).catch(() => null));
      }
      return response;
    },
    timeout: (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
    cached: (name, fallback) => caches.open(shell).then((cache) => cache.match(name)).then((hit) => hit ?? fallback),
    failed: () => Promise.resolve(Response.error()),
  };
  event.respondWith(TeaideHost.respond(network, action, key));
});

self.addEventListener("push", (event) => {
  const message = (() => {
    try {
      return event.data?.json() ?? {};
    } catch {
      return { body: event.data?.text() ?? "" };
    }
  })();
  event.waitUntil(
    self.registration.showNotification(message.title ?? "TeaIDE", {
      body: message.body ?? "",
      tag: message.tag ?? "teaide",
      icon: "icons/icon-192.png",
      badge: "icons/badge-96.png",
      data: { target: message.target ?? null },
    }),
  );
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const target = event.notification.data?.target ?? null;
  event.waitUntil(
    self.clients.matchAll({ type: "window", includeUncontrolled: true }).then((windows) => {
      const open = windows.find((client) => new URL(client.url).origin === self.location.origin);
      if (open) {
        open.postMessage({ type: "open", target });
        return open.focus();
      }
      return self.clients.openWindow("./" + TeaideHost.destination(target?.kind ?? "", target?.id ?? ""));
    }),
  );
});
