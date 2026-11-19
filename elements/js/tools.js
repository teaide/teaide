const token = new URLSearchParams(location.search).get("token") ?? "";
const waiting = new Map();
let socket = null;
let counter = 0;

const connect = () => {
  if (socket !== null) return socket;
  const opened = new WebSocket(`${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/ws?token=${encodeURIComponent(token)}`);
  const ready = new Promise((resolve, reject) => {
    opened.onopen = () => resolve(opened);
    opened.onerror = () => reject({ tag: "socket_failed" });
  });
  opened.onmessage = (message) => {
    const reply = JSON.parse(message.data).reply;
    if (reply === undefined || (reply.kind !== "tool.answered" && reply.kind !== "tool.refused")) return;
    const found = waiting.get(reply.payload.call);
    if (found === undefined) return;
    waiting.delete(reply.payload.call);
    performance.clearMarks(`teaide:answered:${found.tool}`);
    performance.mark(`teaide:answered:${found.tool}`);
    if (reply.kind === "tool.answered") found.resolve(reply.payload.result);
    else found.reject(reply.payload.problem);
  };
  opened.onclose = () => {
    socket = null;
    for (const found of waiting.values()) found.reject({ tag: "socket_closed" });
    waiting.clear();
  };
  socket = ready;
  ready.catch(() => (socket = null));
  return ready;
};

let stamped = 0;

export const call = async (integration, tool, args) => {
  if (integration === "lsp" && typeof args.text === "string") {
    stamped = Math.max(Date.now(), stamped + 1);
    args = { ...args, revision: stamped };
  }
  const opened = await connect();
  counter += 1;
  const id = `editor-${counter}`;
  return new Promise((resolve, reject) => {
    waiting.set(id, { tool, resolve, reject });
    opened.send(JSON.stringify({ kind: "tool.call", payload: { call: id, integration, tool, arguments: args } }));
  });
};
