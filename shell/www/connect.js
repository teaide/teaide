const params = new URLSearchParams(location.search);
if (params.get("theme") === "g10") document.documentElement.classList.add("teaide-g10");
const token = params.get("token");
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
const app = Dartea.Main.init({ node: document.getElementById("main"), flags: { viewer, workspace, permission: permission(), attention: attention() } });
const attended = () => app.ports.inbound.send({ tag: "attention", state: attention() });
document.addEventListener("visibilitychange", attended);
window.addEventListener("focus", attended);
window.addEventListener("blur", attended);
app.ports.browser.subscribe(async (order) => {
  if (order.action === "workspace") {
    try {
      if (order.name === "") localStorage.removeItem("teaide-workspace");
      else localStorage.setItem("teaide-workspace", order.name);
    } catch {}
    const url = new URL(location.href);
    if (order.name === "") url.searchParams.delete("workspace");
    else url.searchParams.set("workspace", order.name);
    history.replaceState(null, "", url);
  } else if (order.action === "permission" && "Notification" in window) {
    const state = await Notification.requestPermission();
    app.ports.inbound.send({ tag: "permission", state });
  } else if (order.action === "notify" && "Notification" in window && Notification.permission === "granted") {
    const shown = new Notification(order.title, { body: order.body, tag: order.tag });
    shown.onclick = () => {
      window.focus();
      app.ports.inbound.send({ tag: "notified", target: order.target });
      shown.close?.();
    };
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
const trees = new Map();
let socket = null;

const patched = (tree, edits) => {
  const root = { tree };
  for (const edit of edits) {
    const path = ["tree", ...edit.path];
    let parent = root;
    for (let i = 0; i < path.length - 1; i++) {
      const child = parent[path[i]];
      parent[path[i]] = Array.isArray(child) ? child.slice() : { ...child };
      parent = parent[path[i]];
    }
    const last = path[path.length - 1];
    if ("set" in edit) parent[last] = edit.set;
    else {
      const items = parent[last].slice();
      items.splice(edit.at, edit.removed, ...edit.inserted);
      parent[last] = items;
    }
  }
  return root.tree;
};

const settled = (frame) => {
  const event = frame.event;
  if (event === undefined) return frame;
  const { kind, payload } = event;
  if (kind === "widget.tree") trees.set(payload.widget, { tree: payload.tree, version: 0 });
  if (kind !== "widget.patch") return frame;
  const known = trees.get(payload.widget);
  if (known === undefined) return null;
  const tree = patched(known.tree, payload.edits);
  trees.set(payload.widget, { tree, version: payload.version });
  return { event: { ...event, kind: "widget.tree", payload: { widget: payload.widget, tree } } };
};

const open = () => {
  socket = new WebSocket(`${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/ws?token=${encodeURIComponent(token ?? "")}`);
  socket.onopen = () => app.ports.inbound.send({ tag: "open" });
  socket.onmessage = (message) => {
    const frame = settled(JSON.parse(message.data));
    if (frame !== null) app.ports.inbound.send({ tag: "frame", frame });
  };
  socket.onclose = () => app.ports.inbound.send({ tag: "closed" });
};

app.ports.outbound.subscribe((command) => {
  if (socket !== null && socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify(command));
});
app.ports.reconnect.subscribe(() => setTimeout(open, 500));
document.addEventListener("keydown", (event) => {
  if ((event.metaKey || event.ctrlKey) && !event.altKey && event.key.toLowerCase() === "p") event.preventDefault();
});
const wide = matchMedia("(min-width: 66rem)");
const fold = () => {
  const nav = document.querySelector("cds-side-nav");
  if (nav !== null && !wide.matches) nav.expanded = false;
};
wide.addEventListener("change", fold);
document.addEventListener("click", (event) => event.target.closest?.("cds-side-nav-link") && fold());
open();
