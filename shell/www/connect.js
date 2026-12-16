const params = new URLSearchParams(location.search);
const token = params.get("token");
const session = token ? "linked" : "device";
const viewer = (() => {
  try {
    const known = localStorage.getItem("teaide-viewer");
    if (known) return known;
    const fresh = `v-${crypto.randomUUID()}`;
    localStorage.setItem("teaide-viewer", fresh);
    return fresh;
  } catch {
    return `v-${Math.random().toString(16).slice(2)}`;
  }
})();
const permission = () => ("Notification" in window ? Notification.permission : "unsupported");
const attention = () => (document.visibilityState === "visible" && document.hasFocus() ? "here" : "away");

const coarse = matchMedia("(pointer: coarse)");
const narrow = matchMedia("(max-width: 41.98rem)");
const pocketed = matchMedia("(max-width: 767.98px)");
const form = () => {
  const asked = params.get("form");
  if (asked === "desktop" || asked === "tablet" || asked === "phone") return asked;
  return coarse.matches ? (narrow.matches ? "phone" : "tablet") : "desktop";
};
// Home and every app on it is the OS layer, dark in Carbon g100 only (home.css): a light system theme does not turn
// the apps on it, the page behind it or the status bar light.
document.documentElement.dataset.theme = "g100";

const offered = () => {
  const code = location.hash.startsWith("#pair=") ? decodeURIComponent(location.hash.slice("#pair=".length)) : "";
  if (code !== "") history.replaceState(null, "", location.pathname + location.search);
  return code;
};
const pairing = offered();
const loopback = /^http:\/\/(127\.0\.0\.1|localhost):\d+$/;
const shareAddress = new URLSearchParams(location.hash.slice(1));
const parentOrigin = shareAddress.get("share-parent");
const shareChat = window.parent !== window && loopback.test(parentOrigin ?? "") ? shareAddress.get("share-chat") ?? "" : "";
if (shareChat) {
  history.replaceState(null, "", location.pathname + location.search);
  document.documentElement.style.background = "transparent";
  document.body.style.background = "transparent";
  document.documentElement.style.visibility = "hidden";
  const style = document.createElement("style");
  style.textContent = ".hs-sheet-layer { visibility: visible; }";
  document.head.append(style);
}

let paired = false;
let socket = null;
const channel = TeaideDisplay.create({
  send: (command) => socket !== null && socket.readyState === WebSocket.OPEN && socket.send(JSON.stringify(command)),
  deliver: (frames) => tell(["frames", frames]),
});
TeaideDisplay.channel = channel;
const launcher = params.get("launcher") === "1";
const app = Dartea.Main.init({
  node: document.getElementById("main"),
  flags: { homeApp: params.get("home-app") ?? "", shareChat, viewer, keyboard: globalThis.TeaideKeyboard.family, form: form(), launcher: launcher ? "1" : "", layout: params.get("layout") ?? "", safe: params.get("safe") === "1" ? "1" : "", permission: permission(), attention: attention(), alone: params.get("alone") ?? "", pages: pocketed.matches ? "pocketed" : "whole", session, offset: String(-new Date().getTimezoneOffset()) },
});
const tell = (message) => app.ports.inbound.send(message);
if (shareChat) {
  const looking = new MutationObserver(() => {
    const sheet = document.querySelector('.hs-sheet-blocks[aria-label="Share"]');
    if (!sheet) return;
    looking.disconnect();
    sheet.focus();
    window.parent.postMessage("teaide-share-ready", parentOrigin);
  });
  looking.observe(document.getElementById("main"), { childList: true, subtree: true });
}
const attended = () => tell(["attention", attention()]);
document.addEventListener("visibilitychange", attended);
window.addEventListener("focus", attended);
window.addEventListener("blur", attended);
let touched = Date.now();
for (const kind of ["pointermove", "pointerdown", "keydown", "wheel"]) window.addEventListener(kind, () => (touched = Date.now()), { passive: true, capture: true });
const active = () => {
  if (attention() === "here" && Date.now() - touched < 300000 && socket !== null && socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify({ kind: "person.active", payload: {} }));
};
setInterval(active, 10000);
window.addEventListener("focus", () => {
  touched = Date.now();
  active();
});
pocketed.addEventListener("change", () => tell(["pages", pocketed.matches ? "pocketed" : "whole"]));
window.addEventListener("hashchange", () => {
  if (session === "device" && !paired && location.hash.startsWith("#pair=")) unpaired({ code: offered() });
});

// What a phone that still has to pair is told: the name it suggests, whether it came over HTTPS, and the name it had
// when it was last paired (its Revoked screen names it).
const unpaired = (extra) => tell(["device", { state: "unpaired", name: deviceName(), secure: location.protocol === "https:", was: localStorage.getItem("teaide-paired-name") ?? "", ...extra }]);
const deviceName = () => {
  const agent = navigator.userAgent;
  if (/iPhone/.test(agent)) return "iPhone";
  if (/iPad/.test(agent)) return "iPad";
  if (/Android/.test(agent)) return /Mobile/.test(agent) ? "Android phone" : "Android tablet";
  if (/Macintosh/.test(agent)) return "Mac";
  return "Browser";
};
let pushSource = null;
const bytes = (text) => {
  const plain = atob(text.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(text.length / 4) * 4, "="));
  return Uint8Array.from(plain, (c) => c.charCodeAt(0));
};
const pushBlocker = () => {
  if (!window.isSecureContext || !("serviceWorker" in navigator)) return "Notifications need TeaIDE's HTTPS address (TEAIDE_ORIGIN, an HTTPS tunnel); a plain http:// address cannot have them.";
  if (!("PushManager" in window))
    return /iPhone|iPad/.test(navigator.userAgent)
      ? "On iPhone, add TeaIDE to the Home Screen first: tap Share, then Add to Home Screen."
      : "This browser has no push notifications.";
  if (pushSource === null) return "Push notifications are off in the core on your computer.";
  return null;
};
const subscription = async () => {
  if (pushBlocker() !== null) return null;
  const registration = await navigator.serviceWorker.ready;
  return registration.pushManager.getSubscription();
};
const pushState = async () => {
  const blocker = pushBlocker();
  if (blocker !== null) return { push: "unsupported", reason: blocker };
  if (Notification.permission === "denied") return { push: "blocked" };
  if ((await subscription()) === null) return { push: "off" };
  const key = await pushKey();
  return { push: "on", ...(key.note ? { note: key.note } : {}) };
};
const pushKey = async () => {
  const answer = await fetch(pushSource, { credentials: "same-origin", cache: "no-store" }).catch(() => null);
  if (answer === null) return { reason: "The core on your computer did not answer; try again." };
  const body = await answer.json().catch(() => ({}));
  return answer.ok && typeof body.key === "string" ? body : { reason: body.reason ?? "The core on your computer has no push key." };
};
const standing = async () => {
  const answer = await fetch("/device", { credentials: "same-origin", cache: "no-store" }).catch(() => null);
  if (answer === null) return { state: "offline" };
  const body = await answer.json().catch(() => ({}));
  return answer.ok ? { state: "paired", ...body } : { state: "unpaired", problem: body.problem };
};
const check = async () => {
  const found = await standing();
  paired = found.state === "paired";
  if (found.state === "paired") {
    pushSource = found.push ?? null;
    if (window.isSecureContext && "serviceWorker" in navigator) await navigator.serviceWorker.register("/sw.js", { scope: "/" }).catch(() => null);
    localStorage.setItem("teaide-paired-name", found.name);
    tell(["device", { state: "paired", device: found.device, name: found.name, ...(await pushState()) }]);
    window.dispatchEvent(new CustomEvent("teaide-device-paired", { detail: { device: found.device } }));
    open();
  } else if (found.state === "unpaired") {
    const refused = found.problem && found.problem !== "device_unpaired" ? { problem: found.problem } : {};
    unpaired({ code: pairing, ...refused });
  } else setTimeout(check, 2000);
};

// A code span in an agent's words or a plan: a path (with its line) opens the code panel there, a name opens the
// palette on it among the language server's symbols.
document.addEventListener("click", (event) => {
  const span = event.target.closest?.(".wb-view code.w-md-code");
  if (span) tell(["code-span", span.textContent]);
});

// An object a view presents (Widget.presenting): the context menu is its own menu of Open, Ask about it and Start a
// goal with it.
document.addEventListener("contextmenu", (event) => {
  const presented = event.target.closest?.("[data-ref]");
  const menu = presented?.querySelector(":scope > .w-presenting-menu");
  if (!menu) return;
  event.preventDefault();
  presented.focus({ preventScroll: true });
  (menu.shadowRoot?.querySelector("button") ?? menu).click();
});

navigator.serviceWorker?.addEventListener("message", (event) => {
  if (event.data?.type === "open" && event.data.target) tell(["notified", event.data.target]);
});

let commandOrigin = null;
let projectShare = null;
const showProjectShare = (address, chat) => {
  const url = new URL(address);
  if (!loopback.test(url.origin) || !loopback.test(location.origin)) {
    tell(["project-share-unavailable"]);
    return;
  }
  projectShare?.close();
  url.searchParams.set("home-app", "Chats");
  if (params.has("form")) url.searchParams.set("form", form());
  url.hash = new URLSearchParams({ "share-chat": chat, "share-parent": location.origin });

  const dialog = document.createElement("dialog");
  dialog.setAttribute("aria-label", "Share");
  dialog.setAttribute("aria-busy", "true");
  dialog.style.cssText = "inset:0;width:100%;height:100%;max-width:none;max-height:none;margin:0;border:0;padding:0;background:transparent";
  const frame = document.createElement("iframe");
  frame.title = "Project sharing";
  frame.allow = "clipboard-write";
  frame.style.cssText = "display:block;width:100%;height:100%;border:0";
  frame.src = url.href;
  dialog.append(frame);

  const receive = (event) => {
    if (event.origin !== url.origin || event.source !== frame.contentWindow) return;
    if (event.data === "teaide-share-ready") {
      clearTimeout(loading);
      dialog.removeAttribute("aria-busy");
      frame.focus();
    } else if (event.data === "teaide-share-closed") {
      dialog.close();
    }
  };
  const loading = setTimeout(() => {
    dialog.close();
    tell(["project-share-unavailable"]);
  }, 20000);
  dialog.addEventListener("close", () => {
    clearTimeout(loading);
    window.removeEventListener("message", receive);
    dialog.remove();
    if (projectShare === dialog) projectShare = null;
  }, { once: true });

  projectShare = dialog;
  window.addEventListener("message", receive);
  document.body.append(dialog);
  dialog.showModal();
};
app.ports.browser.subscribe(async (order) => {
  if (order.action === "safe") {
    const url = new URL(location.href);
    if (order.mode === "safe") url.searchParams.set("safe", "1");
    else url.searchParams.delete("safe");
    history.replaceState(null, "", url);
  } else if (order.action === "permission" && "Notification" in window) {
    const state = await Notification.requestPermission();
    tell(["permission", state]);
  } else if (order.action === "open" && /^https?:\/\//.test(order.url)) {
    window.open(order.url, "_blank", "noopener");
  } else if (order.action === "field") {
    // A field the start surface draws once its widget is built: with `wait`, focus it when it appears, unless the
    // person has put the focus somewhere else by then.
    const apply = (tries) => {
      const field = document.getElementById(order.id);
      if (field === null) {
        if (order.wait && tries < 900) requestAnimationFrame(() => apply(tries + 1));
        return;
      }
      if (typeof order.value === "string") field.value = order.value;
      if (order.wait && tries > 0 && document.activeElement !== null && document.activeElement !== document.body) return;
      if (order.wait && coarse.matches) return;
      (field.shadowRoot?.querySelector("input") ?? field).focus();
    };
    apply(0);
  } else if (order.action === "clear-chat-composer") {
    for (const id of ["ch-say", "ch-say-phone"]) {
      const input = document.getElementById(id);
      if (input?.value === order.draft) input.value = "";
    }
  } else if (order.action === "chat-composer-words") {
    for (const id of ["ch-say", "ch-say-phone"]) {
      const input = document.getElementById(id);
      if (input && input.value !== order.draft) input.value = order.draft;
    }
  } else if (order.action === "remember-command-origin") {
    const target = document.activeElement;
    if (target instanceof HTMLElement && target !== document.body && !target.closest(".wb-palette, .ms-quick-layer")) commandOrigin = target;
  } else if (order.action === "return-to-command-origin") {
    const target = commandOrigin;
    commandOrigin = null;
    requestAnimationFrame(() => {
      if (target?.isConnected) target.focus();
      else document.querySelector(".hs-indicator")?.focus();
    });
  } else if (order.action === "page-text") {
    document.querySelector("x-page-hand")?.taken(order.text);
  } else if (order.action === "caret-end") {
    // A field opened on words of its own (the palette on a prefix): the caret after them, once they are drawn.
    const apply = (tries) => {
      const host = document.getElementById(order.id);
      const input = host?.shadowRoot?.querySelector("input") ?? host;
      if (!input || input.value !== order.value) {
        if (tries < 60) requestAnimationFrame(() => apply(tries + 1));
        return;
      }
      input.focus();
      input.setSelectionRange?.(input.value.length, input.value.length);
    };
    apply(0);
  } else if (order.action === "go" && /^http:\/\/(127\.0\.0\.1|localhost):\d+\//.test(order.url)) {
    location.assign(new URL(order.url));
  } else if (order.action === "share-project") {
    showProjectShare(order.url, order.chat);
  } else if (order.action === "close-project-share") {
    if (shareChat) window.parent.postMessage("teaide-share-closed", parentOrigin);
    else projectShare?.close();
  } else if (order.action === "notify" && "Notification" in window && Notification.permission === "granted") {
    const shown = new Notification(order.title, { body: order.body, tag: order.tag });
    shown.onclick = () => {
      window.focus();
      tell(["notified", order.target]);
      shown.close?.();
    };
  } else if (order.action === "terminal") {
    // A terminal named by words: the bottom panel's terminal shows that session, in its tab or a new one, once it is drawn.
    const apply = (tries) => {
      const shown = [...document.querySelectorAll("x-terminal")].find((terminal) => !String(terminal.place ?? terminal.getAttribute("place") ?? "").startsWith("worktree:"));
      if (shown) shown.session = order.session;
      else if (tries < 120) requestAnimationFrame(() => apply(tries + 1));
    };
    apply(0);
  } else if (order.action === "follow") {
    window.dispatchEvent(new CustomEvent("teaide-follow", { detail: order.person }));
  } else if (order.action === "focus-surface") {
    globalThis.TeaideLayer?.focus(order.surface);
  } else if (order.action === "command") {
    const editor = document.querySelector(order.selector);
    if (editor !== null) editor.command = { stamp: Date.now(), name: order.name };
  } else if (order.action === "pair") {
    const answer = await fetch("/pair", {
      method: "POST",
      credentials: "same-origin",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ code: order.code, name: order.name }),
    }).catch(() => null);
    if (answer?.ok) {
      history.replaceState(null, "", location.pathname + location.search);
      check();
    } else {
      const body = answer === null ? {} : await answer.json().catch(() => ({}));
      tell(["device", { state: "refused", problem: body.problem ?? "device_unpaired" }]);
    }
  } else if (order.action === "push-on") {
    const blocker = pushBlocker();
    if (blocker !== null) return tell(["push", { state: "unsupported", reason: blocker }]);
    tell(["push", { state: "asking" }]);
    const granted = await Notification.requestPermission();
    if (granted !== "granted") return tell(["push", { state: granted === "denied" ? "blocked" : "off" }]);
    const key = await pushKey();
    if (typeof key.key !== "string") return tell(["push", { state: "unsupported", reason: key.reason }]);
    const registration = await navigator.serviceWorker.ready;
    const made = await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes(key.key) }).catch(() => null);
    if (made === null) tell(["push", { state: "unsupported", reason: "The browser's push service did not answer; try again later." }]);
    else tell(["push", { state: "on", subscription: made.toJSON(), ...(key.note ? { note: key.note } : {}) }]);
  } else if (order.action === "feed") {
    window.dispatchEvent(new CustomEvent("teaide-feed-send", { detail: order.command }));
  } else if (order.action === "download") {
    const link = document.createElement("a");
    link.href = URL.createObjectURL(new Blob([order.text], { type: "text/markdown;charset=utf-8" }));
    link.download = order.name.replace(/[\\/:*?"<>|]+/g, " ").trim() || "thread.md";
    document.body.append(link);
    link.click();
    link.remove();
    setTimeout(() => URL.revokeObjectURL(link.href), 1000);
  }
});
window.addEventListener("teaide-feed-reply", (event) => tell(["frame", { reply: event.detail }]));
const open = () => {
  socket = new WebSocket(`${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/ws?token=${encodeURIComponent(token ?? "")}`);
  socket.onopen = async () => {
    tell("open");
    channel.opened();
    active();
    if (session === "device") {
      const known = await subscription().catch(() => null);
      if (known) tell(["push", { state: "on", subscription: known.toJSON() }]);
    }
  };
  socket.onmessage = (message) => {
    const frame = JSON.parse(message.data);
    if (frame.reply?.kind === "display.frame") channel.received(frame.reply.payload);
    else tell(["frame", frame]);
  };
  socket.onclose = () => tell("closed");
};

app.ports.outbound.subscribe((command) => {
  if (socket !== null && socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify(command));
});
app.ports.reconnect.subscribe(() => setTimeout(session === "device" ? check : open, 500));
document.addEventListener("keydown", (event) => {
  const key = event.key.toLowerCase();
  const picker = event.target.closest?.(".ms-quick");
  if (picker && key === "tab") {
    const buttons = [...picker.querySelectorAll("button:not(:disabled)")];
    const first = buttons[0];
    const last = buttons.at(-1);
    const focused = document.activeElement;
    if (event.shiftKey && (focused === first || !buttons.includes(focused))) {
      event.preventDefault();
      last?.focus();
    } else if (!event.shiftKey && focused === last) {
      event.preventDefault();
      first?.focus();
    }
  } else if (picker && (key === "arrowdown" || key === "arrowup")) {
    const rows = [...picker.querySelectorAll(".ms-option:not(:disabled)")];
    if (rows.length === 0) return;
    const focused = rows.indexOf(document.activeElement);
    const next = key === "arrowdown"
      ? (focused + 1) % rows.length
      : (Math.max(0, focused) + rows.length - 1) % rows.length;
    event.preventDefault();
    rows[next].focus();
  }
  if (globalThis.TeaideKeyboard.primary(event) && !event.altKey && (key === "p" || (key === "k" && !event.shiftKey) || (launcher && key === "o"))) event.preventDefault();
});
// The start prompt's pointed completion stays in view while the arrows walk a long list.
new MutationObserver((records) => {
  for (const record of records)
    if (record.target.id === "start-prompt") document.getElementById(record.target.getAttribute("aria-activedescendant") ?? "")?.scrollIntoView({ block: "nearest" });
}).observe(document.body, { attributes: true, subtree: true, attributeFilter: ["aria-activedescendant"] });
if (session === "device") check();
else open();
