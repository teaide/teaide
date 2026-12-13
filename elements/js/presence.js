// <x-presence screen="chats" item="goal:g1@sqlgg"> says where this person is in the session's awareness (the relay at
// /collab, room "session") and tells who is here: on every change it dispatches a "presence" event whose detail lists
// each person once, [{ person, name, colour, role, here: { screen, item } | null, me }], this person first once the
// relay has stamped who they are. Every x-presence on the page shares one connection; the last one to change says
// where this person is. The relay stamps each state with its person; this client learns its own stamp from the
// awareness updates it relays back, which the awareness itself ignores for its own client.
import * as Y from "yjs";
import { WebsocketProvider } from "y-websocket";
import * as decoding from "lib0/decoding";

const token = new URLSearchParams(location.search).get("token") ?? "";
const base = `${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/collab`;
const awarenessMessage = 1;

const shared = { provider: null, me: null, elements: new Set(), closing: 0 };

const tell = () => {
  const provider = shared.provider;
  if (provider === null) return;
  const found = new Map();
  const local = provider.awareness.getLocalState();
  if (shared.me !== null) found.set(shared.me.person, { ...shared.me, here: local?.here ?? null, me: true });
  for (const [client, state] of provider.awareness.getStates()) {
    if (client === provider.doc.clientID || !state?.person?.person) continue;
    const known = found.get(state.person.person);
    if (known && (known.me || known.here?.item)) continue;
    found.set(state.person.person, { ...state.person, here: state.here ?? null, me: false });
  }
  const detail = [...found.values()];
  for (const element of shared.elements) element.dispatchEvent(new CustomEvent("presence", { detail }));
};

const stamped = (decoder, provider) => {
  const update = decoding.createDecoder(decoding.readVarUint8Array(decoder));
  const count = decoding.readVarUint(update);
  for (let index = 0; index < count; index++) {
    const client = decoding.readVarUint(update);
    decoding.readVarUint(update);
    const state = JSON.parse(decoding.readVarString(update));
    if (client === provider.doc.clientID && state?.person?.person && JSON.stringify(state.person) !== JSON.stringify(shared.me)) {
      shared.me = state.person;
      queueMicrotask(tell);
    }
  }
};

const open = () => {
  const provider = new WebsocketProvider(base, "session", new Y.Doc(), { params: { token }, disableBc: true });
  const relayed = provider.messageHandlers[awarenessMessage];
  provider.messageHandlers[awarenessMessage] = (encoder, decoder, given, emitSynced, type) => {
    try {
      stamped(decoding.clone(decoder), given);
    } catch {}
    relayed(encoder, decoder, given, emitSynced, type);
  };
  provider.awareness.on("change", tell);
  return provider;
};

const place = (element) => {
  if (shared.provider === null) return;
  const here = { screen: element.getAttribute("screen") ?? "", item: element.getAttribute("item") || null };
  const was = shared.provider.awareness.getLocalState()?.here;
  if (JSON.stringify(was) !== JSON.stringify(here)) shared.provider.awareness.setLocalState({ here });
};

customElements.define(
  "x-presence",
  class extends HTMLElement {
    static observedAttributes = ["screen", "item"];
    connectedCallback() {
      clearTimeout(shared.closing);
      shared.elements.add(this);
      if (shared.provider === null) shared.provider = open();
      place(this);
      queueMicrotask(tell);
    }
    disconnectedCallback() {
      shared.elements.delete(this);
      if (shared.elements.size > 0) return;
      shared.closing = setTimeout(() => {
        if (shared.elements.size > 0 || shared.provider === null) return;
        shared.provider.destroy();
        shared.provider = null;
        shared.me = null;
      }, 1000);
    }
    connectedMoveCallback() {}
    attributeChangedCallback() {
      if (this.isConnected) place(this);
    }
  },
);
