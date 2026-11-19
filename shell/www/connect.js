const params = new URLSearchParams(location.search);
const token = params.get("token");
const app = Dartea.Main.init({ node: document.getElementById("main") });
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
