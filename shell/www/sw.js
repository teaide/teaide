// TeaIDE's service worker, registered only by a paired device. It keeps the shell's files (scripts, styles, fonts,
// icons and offline.html), always asking the network first and taking its kept copy when the network fails or has not
// answered within a few seconds; it never keeps the page itself or any data: the log,
// widgets and files only travel over the WebSocket, and /device, /push-key, /pair, /unpair, /ws and /collab/* are never
// cached (only GETs of the shell's own file types are). The screens main.js loads on first show (main.<screen>.js,
// shell/www/dune) are kept at install too. A page load the core does not answer within a few seconds gets
// offline.html, which says the computer cannot be reached and reloads by itself once the core answers again.
// It shows Web Push notifications and opens the item a notification is about.
const shell = "teaide-shell-6";
const kept = /\.(?:html|m?js|css|woff2?|png|svg|webmanifest)$/;
const patience = 4000;

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches
      .open(shell)
      .then((cache) => cache.addAll(["offline.html", "main.js", "main.Conversation.view.js", "main.Devices.view.js", "main.Hosts.view.js", "main.Store.view.js", "main.Mobile.alerts.js", "main.Mobile.settings.js", "main.Mobile.threads.js", "main.Notices.view.js", "main.Palette.view.js", "main.Portal.view.js", "main.Queue.view.js", "main.Threads.view.js", "display.js", "layer.js", "drawing.js", "leader.js", "swipe.js", "ticker.js", "start.js", "home.js", "shot.js", "chat-attach.js", "chat-dictation.mjs", "connect.js", "kit.js", "kit.css", "shell.css", "workbench.css", "start.css", "home.css", "mobile.css", "first-run.css", "canvas.css", "manifest.webmanifest", "icons/icon-192.png", "icons/apple-touch-icon.png", "icons/badge-96.png"]))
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
  if (event.request.mode === "navigate") {
    event.respondWith(
      Promise.race([fetch(event.request), new Promise((_, late) => setTimeout(() => late(new Error("late")), patience))]).catch(() =>
        caches.open(shell).then((cache) => cache.match("offline.html")).then((hit) => hit ?? Response.error()),
      ),
    );
    return;
  }
  if (!kept.test(url.pathname) || url.pathname.startsWith("/shots/")) return;
  const key = url.pathname.slice(1);
  const cached = () => caches.open(shell).then((cache) => cache.match(key));
  const answered = fetch(event.request).then((answer) => {
    if (answer.ok) {
      const copy = answer.clone();
      caches.open(shell).then((cache) => cache.put(key, copy));
    }
    return answer;
  });
  const late = new Promise((later) => setTimeout(later, patience)).then(cached).then((hit) => hit ?? answered);
  event.respondWith(Promise.race([answered, late]).catch(() => cached().then((hit) => hit ?? Response.error())));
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
