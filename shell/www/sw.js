// TeaIDE's service worker, registered only by a paired device. It keeps the shell (the page, its scripts, styles,
// fonts and icons) so an installed TeaIDE opens without the network, always asking the network first; it never keeps
// data: the log, widgets and files only travel over the WebSocket, and /device, /pair and /unpair are never cached.
// The screens main.js loads on first show (main.<screen>.js, shell/www/dune) are kept at install too, so they open
// offline before they were ever shown.
// It shows Web Push notifications and opens the item a notification is about.
const shell = "teaide-shell-5";
const kept = /\.(?:html|js|css|woff2?|png|svg|webmanifest)$/;

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches
      .open(shell)
      .then((cache) => cache.addAll(["./", "index.html", "main.js", "main.Conversation.view.js", "main.Devices.view.js", "main.Hosts.view.js", "main.Mobile.alerts.js", "main.Mobile.settings.js", "main.Mobile.threads.js", "main.Notices.view.js", "main.Palette.view.js", "main.Portal.view.js", "main.Queue.view.js", "main.Threads.view.js", "display.js", "layer.js", "drawing.js", "leader.js", "swipe.js", "ticker.js", "start.js", "home.js", "shot.js", "connect.js", "kit.js", "kit.css", "shell.css", "workbench.css", "start.css", "home.css", "mobile.css", "first-run.css", "manifest.webmanifest", "icons/icon-192.png"]))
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
  if (event.request.method !== "GET" || url.origin !== self.location.origin) return;
  const page = event.request.mode === "navigate";
  if (!page && (!kept.test(url.pathname) || url.pathname.startsWith("/shots/"))) return;
  const key = page ? "index.html" : url.pathname.slice(1);
  event.respondWith(
    fetch(event.request)
      .then((answer) => {
        if (answer.ok) {
          const copy = answer.clone();
          caches.open(shell).then((cache) => cache.put(key, copy));
        }
        return answer;
      })
      .catch(() => caches.open(shell).then((cache) => cache.match(key)).then((hit) => hit ?? Response.error())),
  );
});

const screenOf = (target) => {
  if (!target) return "#/inbox";
  if (["decision", "consent", "diff", "conflict"].includes(target.kind)) return `#/item/${target.kind}:${target.id}`;
  if (target.kind === "question") return "#/threads";
  return "#/goals";
};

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
      return self.clients.openWindow("./" + screenOf(target));
    }),
  );
});
