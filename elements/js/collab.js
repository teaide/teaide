import * as Y from "yjs";
import { WebsocketProvider } from "y-websocket";

const token = new URLSearchParams(location.search).get("token") ?? "";
const base = `${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/collab`;

export const initial = (name) => ([...(name ?? "").trim()][0] ?? "?").toLocaleUpperCase();

export const hex = (colour) =>
  ({
    purple: "#be95ff",
    teal: "#08bdba",
    cyan: "#33b1ff",
    magenta: "#ff7eb6",
    green: "#42be65",
    blue: "#78a9ff",
    red: "#ff8389",
    gray: "#a8a8a8",
  })[colour] ?? "#a8a8a8";

export const session = {
  me: null,
  member: null,
  invites: new Map(),
  people: new Map(),
  threads: new Map(),
  minted: null,
  problems: [],
  following: null,
};

const listeners = new Set();
let scheduled = "idle";
const changed = () => {
  if (scheduled === "queued") return;
  scheduled = "queued";
  queueMicrotask(() => {
    scheduled = "idle";
    for (const listener of [...listeners]) listener();
  });
};

export const watch = (listener) => {
  listeners.add(listener);
  return () => listeners.delete(listener);
};

export const admitted = (then) => {
  if (session.me !== null) {
    then();
    return () => {};
  }
  const stop = watch(() => {
    if (session.me === null) return;
    stop();
    then();
  });
  return stop;
};

let feed = null;
let presence = null;

const connect = (backoff, standing) => {
  const socket = new WebSocket(`${base}/feed?token=${encodeURIComponent(token)}`);
  let reached = standing;
  const fold = (event) => {
    const { kind, payload } = event;
    if (kind === "person.invited") session.people.set(payload.person, payload);
    if (kind === "invite.issued") session.invites.set(payload.invite, { ...payload, revoked: null });
    if (kind === "invite.revoked") {
      const invite = session.invites.get(payload.invite);
      if (invite) invite.revoked = payload.by;
    }
    if (kind === "member.departed")
      for (const invite of session.invites.values()) if (invite.person === payload.person && invite.revoked === null) invite.revoked = payload.by;
    if (kind === "comment.added") {
      const comment = { id: payload.comment, author: payload.author, text: payload.text };
      if (payload.thread === null)
        session.threads.set(payload.comment, { id: payload.comment, target: payload.target, comments: [comment], resolved: null });
      else session.threads.get(payload.thread)?.comments.push(comment);
    }
    if (kind === "thread.resolved") {
      const thread = session.threads.get(payload.thread);
      if (thread) thread.resolved = payload.by;
    }
  };
  const replied = ({ kind, payload }) => {
    if (kind === "person.admitted") {
      reached = "admitted";
      session.me = payload;
      session.people.set(payload.person, payload);
      if (presence === null) {
        presence = new WebsocketProvider(base, "session", new Y.Doc(), { params: { token }, disableBc: true });
        presence.awareness.setLocalState({ here: null, pointer: null });
        presence.awareness.on("change", changed);
      }
    }
    if (kind === "invite.minted") session.minted = payload;
    if (kind === "member.admitted") session.member = payload;
    if (kind === "problem") session.problems = [payload.problem, ...session.problems].slice(0, 3);
    if (kind === "conversation.started" || (kind === "problem" && conversational.has(payload.problem.tag)))
      window.dispatchEvent(new CustomEvent("teaide-feed-reply", { detail: { kind, payload } }));
  };
  socket.onopen = () => {
    session.people.clear();
    session.threads.clear();
    session.invites.clear();
  };
  socket.onmessage = (message) => {
    const frame = JSON.parse(message.data);
    if (frame.event) fold(frame.event);
    if (frame.reply) replied(frame.reply);
    changed();
  };
  socket.onclose = () => {
    feed = null;
    if (reached === "admitted") setTimeout(() => connect(Math.min(backoff * 2, 4000), reached), backoff);
  };
  feed = socket;
};

const send = (kind, payload) => {
  if (feed !== null && feed.readyState === WebSocket.OPEN) feed.send(JSON.stringify({ kind, payload }));
};

const conversational = new Set([
  "conversation_not_found",
  "conversation_gone",
  "turn_not_found",
  "turn_empty",
  "turn_too_long",
  "title_empty",
  "title_too_long",
  "context_refused",
  "secret_left",
  "threads_unwritable",
  "model_not_configured",
  "model_failed",
]);

window.addEventListener("teaide-feed-send", (event) => send(event.detail.kind, event.detail.payload));

export const comment = (target, text) => {
  if (target.tag === "file") send("comment.on_file", { room: target.room, anchor: target.anchor, head: target.head, quote: target.quote, text });
  if (target.tag === "widget") send("comment.on_widget", { widget: target.widget, text });
  if (target.tag === "node") send("comment.on_node", { node: target.node, text });
};

export const reply = (thread, text) => send("comment.reply", { thread, text });
export const resolve = (thread) => send("thread.resolve", { thread });
export const invite = (name, role, hours) => send("person.invite", { name, role: role ? { tag: role } : null, hours: hours ?? null });
export const revokeInvite = (id) => send("invite.revoke", { invite: id });

export const publish = (field, value) => {
  if (presence === null) return;
  if (JSON.stringify(presence.awareness.getLocalState()?.[field]) !== JSON.stringify(value)) presence.awareness.setLocalStateField(field, value);
};

export const online = () => {
  const found = new Map();
  if (session.me !== null) {
    const local = presence?.awareness.getLocalState() ?? {};
    found.set(session.me.person, { ...session.me, here: local.here ?? null, pointer: local.pointer ?? null, who: "me" });
  }
  for (const [client, state] of presence?.awareness.getStates() ?? []) {
    if (client === presence.doc.clientID || !state.person || found.has(state.person.person)) continue;
    found.set(state.person.person, { ...state.person, here: state.here ?? null, pointer: state.pointer ?? null, who: "other" });
  }
  return [...found.values()];
};

export const follow = (person) => {
  session.following = session.following === person ? null : person;
  changed();
};

// Words that name a person ("follow Mira") follow them, and keep following if already.
window.addEventListener("teaide-follow", (event) => {
  if (session.following !== event.detail) follow(event.detail);
});

export const threadsWhere = (matches) => [...session.threads.values()].filter((thread) => matches(thread.target));

export const personOf = (id) => session.people.get(id) ?? { person: id, name: id, colour: "gray", role: { tag: "guest" } };

const rooms = new Map();

export const join = (name) => {
  const known = rooms.get(name);
  if (known) {
    known.users += 1;
    clearTimeout(known.closing);
    return known;
  }
  const doc = new Y.Doc();
  const provider = new WebsocketProvider(base, encodeURIComponent(name), doc, { params: { token }, disableBc: true });
  const room = { name, doc, provider, text: doc.getText("text"), awareness: provider.awareness, users: 1, standing: "open" };
  provider.on("closed", () => {
    room.standing = "refused";
    changed();
  });
  rooms.set(name, room);
  return room;
};

export const leave = (room) => {
  room.users -= 1;
  if (room.users > 0) return;
  clearTimeout(room.closing);
  room.closing = setTimeout(() => {
    if (room.users > 0 || rooms.get(room.name) !== room) return;
    rooms.delete(room.name);
    room.provider.destroy();
    room.doc.destroy();
  }, 1000);
};

if (token !== "") connect(250, "unheard");
else window.addEventListener("teaide-device-paired", () => connect(250, "unheard"), { once: true });
