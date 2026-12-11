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
const workspace = (() => {
  const asked = params.get("workspace");
  if (asked !== null) return asked;
  try {
    return localStorage.getItem("teaide-workspace") ?? "";
  } catch {
    return "";
  }
})();
const permission = () => ("Notification" in window ? Notification.permission : "unsupported");
const attention = () => (document.visibilityState === "visible" && document.hasFocus() ? "here" : "away");

const coarse = matchMedia("(pointer: coarse)");
const narrow = matchMedia("(max-width: 41.98rem)");
// Under 770 px the workbench's rail, docks and editor area no longer fit at their least widths (48 + 160 + 320 + 240 and
// two 1 px sashes): one region at a time.
const cramped = matchMedia("(max-width: 48.12rem)");
const pocketed = matchMedia("(max-width: 767.98px)");
const light = matchMedia("(prefers-color-scheme: light)");
const arrangement = () => {
  const asked = params.get("arrangement");
  if (asked === "mobile" || asked === "workbench") return asked;
  if (params.get("launcher") === "1") return "workbench";
  return coarse.matches || narrow.matches ? "mobile" : "workbench";
};
const form = () => {
  const asked = params.get("form");
  if (asked === "desktop" || asked === "tablet" || asked === "phone") return asked;
  return coarse.matches ? (narrow.matches ? "phone" : "tablet") : "desktop";
};
const theme = () => {
  const asked = params.get("theme");
  if (asked === "g10" || asked === "g100") return asked;
  return arrangement() === "mobile" && light.matches ? "g10" : "g100";
};
const dress = () => {
  document.documentElement.dataset.arrangement = arrangement();
  document.documentElement.dataset.theme = theme();
  document.querySelector('meta[name="theme-color"]')?.setAttribute("content", theme() === "g10" ? "#f4f4f4" : "#161616");
};
dress();

const offered = () => {
  const code = location.hash.startsWith("#pair=") ? decodeURIComponent(location.hash.slice("#pair=".length)) : "";
  if (code !== "") history.replaceState(null, "", location.pathname + location.search);
  return code;
};
const pairing = offered();
let paired = false;
let socket = null;
const channel = TeaideDisplay.create({
  send: (command) => socket !== null && socket.readyState === WebSocket.OPEN && socket.send(JSON.stringify(command)),
  deliver: (frames) => tell({ tag: "frames", frames }),
});
TeaideDisplay.channel = channel;
const launcher = params.get("launcher") === "1";
const chatReturn = history.state?.teaideChatReturn;
const fromChat = params.get("from-chat") === "1";
const app = Dartea.Main.init({
  node: document.getElementById("main"),
  flags: { chatDestination: fromChat ? "1" : "", chatSession: chatReturn?.session ?? "", chatDraft: chatReturn?.draft ?? "", homeApp: params.get("home-app") ?? "", viewer, keyboard: globalThis.TeaideKeyboard.family, form: form(), workspace, launcher: launcher ? "1" : "", layout: params.get("layout") ?? "", safe: params.get("safe") === "1" ? "1" : "", permission: permission(), attention: attention(), arrangement: arrangement(), alone: params.get("alone") ?? "", span: cramped.matches ? "narrow" : "wide", pages: pocketed.matches ? "pocketed" : "whole", session, screen: location.hash.startsWith("#/") ? location.hash : "" },
});
const tell = (message) => app.ports.inbound.send(message);
const attended = () => tell({ tag: "attention", state: attention() });
document.addEventListener("visibilitychange", attended);
window.addEventListener("focus", attended);
window.addEventListener("blur", attended);
const rearranged = () => {
  dress();
  tell({ tag: "arrangement", value: arrangement() });
};
for (const query of [coarse, narrow]) query.addEventListener("change", rearranged);
cramped.addEventListener("change", () => tell({ tag: "span", value: cramped.matches ? "narrow" : "wide" }));
pocketed.addEventListener("change", () => tell({ tag: "pages", value: pocketed.matches ? "pocketed" : "whole" }));
light.addEventListener("change", dress);
window.addEventListener("popstate", () => tell({ tag: "screen", path: location.hash }));
window.addEventListener("hashchange", () => {
  if (session === "device" && !paired && location.hash.startsWith("#pair=")) tell({ tag: "device", state: "unpaired", code: offered(), name: deviceName() });
});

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
      ? "On iPhone and iPad, add TeaIDE to the Home Screen first (Share, then Add to Home Screen; iOS 16.4 or later) and open it from there."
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
    tell({ tag: "device", state: "paired", device: found.device, name: found.name, ...(await pushState()) });
    window.dispatchEvent(new CustomEvent("teaide-device-paired", { detail: { device: found.device } }));
    open();
  } else if (found.state === "unpaired") {
    const refused = found.problem && found.problem.tag !== "device_unpaired" ? { problem: found.problem } : {};
    tell({ tag: "device", state: "unpaired", code: pairing, name: deviceName(), ...refused });
  } else setTimeout(check, 2000);
};

// A code span in an agent's words or a plan: a path (with its line) opens the code panel there, a name opens the
// palette on it among the language server's symbols.
document.addEventListener("click", (event) => {
  const span = event.target.closest?.(".wb-view code.w-md-code");
  if (span) tell({ tag: "code-span", text: span.textContent });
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
  if (event.data?.type === "open" && event.data.target) tell({ tag: "notified", target: event.data.target });
});

let commandOrigin = null;
let chatView = null;

function chatDisclosureKey(detail) {
  return JSON.stringify([detail.closest("[data-turn]")?.dataset.turn, detail.dataset.file]);
}
app.ports.browser.subscribe(async (order) => {
  if (order.action === "workspace") {
    try {
      localStorage.setItem("teaide-workspace", order.name);
    } catch {}
    const url = new URL(location.href);
    url.searchParams.set("workspace", order.name);
    history.replaceState(null, "", url);
  } else if (order.action === "safe") {
    const url = new URL(location.href);
    if (order.mode === "safe") url.searchParams.set("safe", "1");
    else url.searchParams.delete("safe");
    history.replaceState(null, "", url);
  } else if (order.action === "permission" && "Notification" in window) {
    const state = await Notification.requestPermission();
    tell({ tag: "permission", state });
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
  } else if (order.action === "remember-chat-view") {
    const scroll = document.querySelector(".ch-scroll");
    const focused = document.activeElement?.closest(".ch-edit");
    chatView = scroll && {
      review: order.review,
      top: scroll.scrollTop,
      open: new Set([...scroll.querySelectorAll("details[open]")].map(chatDisclosureKey)),
      focused: focused ? chatDisclosureKey(focused) : null,
    };
  } else if (order.action === "restore-chat-view" && chatView?.review === order.review) {
    const saved = chatView;
    chatView = null;
    const apply = (tries) => {
      const scroll = document.querySelector(".ch-scroll");
      if (!scroll?.getBoundingClientRect().height || !scroll.querySelector("[data-turn]")) {
        if (tries < 120) requestAnimationFrame(() => apply(tries + 1));
        return;
      }
      for (const detail of scroll.querySelectorAll("details")) {
        const key = chatDisclosureKey(detail);
        detail.open = saved.open.has(key);
        if (key === saved.focused) {
          detail.querySelector("summary")?.focus({ preventScroll: true });
        }
      }
      scroll.scrollTop = saved.top;
    };
    requestAnimationFrame(() => apply(0));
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
  } else if (order.action === "go-from-chat" && /^http:\/\/(127\.0\.0\.1|localhost):\d+\//.test(order.url)) {
    const next = new URL(order.url);
    if (next.origin !== location.origin) {
      history.replaceState({ ...history.state, teaideChatReturn: { session: order.session, draft: order.draft } }, "");
      next.searchParams.set("from-chat", "1");
      next.searchParams.set("workspace", "home");
      location.assign(next);
    }
  } else if (order.action === "back-from-chat-workspace" && fromChat) {
    history.back();
  } else if (order.action === "go" && /^http:\/\/(127\.0\.0\.1|localhost):\d+\//.test(order.url)) {
    const next = new URL(order.url);
    if (launcher) next.searchParams.set("workspace", "home");
    location.assign(next);
  } else if (order.action === "notify" && "Notification" in window && Notification.permission === "granted") {
    const shown = new Notification(order.title, { body: order.body, tag: order.tag });
    shown.onclick = () => {
      window.focus();
      tell({ tag: "notified", target: order.target });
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
  } else if (order.action === "nudge") {
    const split = [...document.querySelectorAll("x-split[data-split]")].find((found) => found.dataset.split === order.split);
    split?.dispatchEvent(new CustomEvent("split-nudge", { detail: { handle: order.handle, by: order.by } }));
  } else if (order.action === "command") {
    const editor = document.querySelector(order.selector);
    if (editor !== null) editor.command = { stamp: Date.now(), name: order.name };
  } else if (order.action === "screen") {
    if (location.hash !== order.path) history[order.mode === "replace" ? "replaceState" : "pushState"](null, "", order.path);
  } else if (order.action === "pair") {
    const answer = await fetch("/pair", {
      method: "POST",
      credentials: "same-origin",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ code: order.code, name: order.name }),
    }).catch(() => null);
    if (answer?.ok) {
      history.replaceState(null, "", location.pathname + location.search + "#/inbox");
      check();
    } else {
      const body = answer === null ? {} : await answer.json().catch(() => ({}));
      tell({ tag: "device", state: "refused", problem: body.problem ?? { tag: "device_unpaired" } });
    }
  } else if (order.action === "push-on") {
    const blocker = pushBlocker();
    if (blocker !== null) return tell({ tag: "push", state: "unsupported", reason: blocker });
    tell({ tag: "push", state: "asking" });
    const granted = await Notification.requestPermission();
    if (granted !== "granted") return tell({ tag: "push", state: granted === "denied" ? "blocked" : "off" });
    const key = await pushKey();
    if (typeof key.key !== "string") return tell({ tag: "push", state: "unsupported", reason: key.reason });
    const registration = await navigator.serviceWorker.ready;
    const made = await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes(key.key) }).catch(() => null);
    if (made === null) tell({ tag: "push", state: "unsupported", reason: "The browser's push service did not answer; try again later." });
    else tell({ tag: "push", state: "on", subscription: made.toJSON(), ...(key.note ? { note: key.note } : {}) });
  } else if (order.action === "push-off") {
    const known = await subscription();
    if (known !== null) {
      const endpoint = known.endpoint;
      await known.unsubscribe().catch(() => null);
      if (socket !== null && socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify({ kind: "push.unsubscribe", payload: { endpoint } }));
    }
    tell({ tag: "push", state: "off" });
  } else if (order.action === "unpair") {
    const known = await subscription().catch(() => null);
    await known?.unsubscribe().catch(() => null);
    await fetch("/unpair", { method: "POST", credentials: "same-origin" }).catch(() => null);
    paired = false;
    socket?.close();
    tell({ tag: "device", state: "unpaired", code: "", name: deviceName() });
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
window.addEventListener("teaide-feed-reply", (event) => app.ports.inbound.send({ tag: "frame", frame: { reply: event.detail } }));
const open = () => {
  socket = new WebSocket(`${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/ws?token=${encodeURIComponent(token ?? "")}`);
  socket.onopen = async () => {
    tell({ tag: "open" });
    channel.opened();
    if (session === "device") {
      const known = await subscription().catch(() => null);
      if (known) tell({ tag: "push", state: "on", subscription: known.toJSON() });
    }
  };
  socket.onmessage = (message) => {
    const frame = JSON.parse(message.data);
    if (frame.reply?.kind === "display.frame") channel.received(frame.reply.payload);
    else tell({ tag: "frame", frame });
  };
  socket.onclose = () => tell({ tag: "closed" });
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
const wide = matchMedia("(min-width: 66rem)");
const fold = () => {
  for (const nav of document.querySelectorAll("cds-side-nav")) if (!wide.matches) nav.expanded = false;
};
wide.addEventListener("change", fold);
document.addEventListener("click", (event) => event.target.closest?.("cds-side-nav-link") && fold());
if (session === "device") check();
else open();
