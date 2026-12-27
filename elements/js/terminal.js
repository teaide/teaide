import { Terminal } from "@xterm/xterm";
import { FitAddon } from "@xterm/addon-fit";
import { SearchAddon } from "@xterm/addon-search";
import { WebLinksAddon } from "@xterm/addon-web-links";
import * as palette from "@carbon/colors";
import { getAttributes, toSVG } from "@carbon/icon-helpers";
import addGlyph from "@carbon/icons/es/add/16.js";
import splitGlyph from "@carbon/icons/es/split-screen/16.js";
import eraseGlyph from "@carbon/icons/es/erase/16.js";
import closeGlyph from "@carbon/icons/es/close/16.js";
import chatGlyph from "@carbon/icons/es/chat/16.js";

const token = new URLSearchParams(location.search).get("token") ?? "";
const encoder = new TextEncoder();
const font = "14px 'IBM Plex Mono'";

const onDark = {
  black: palette.gray80,
  red: palette.red50,
  green: palette.green40,
  yellow: palette.yellow30,
  blue: palette.blue40,
  magenta: palette.magenta40,
  cyan: palette.cyan40,
  white: palette.gray20,
  brightBlack: palette.gray60,
  brightRed: palette.red40,
  brightGreen: palette.green30,
  brightYellow: palette.yellow20,
  brightBlue: palette.blue30,
  brightMagenta: palette.magenta30,
  brightCyan: palette.cyan30,
  brightWhite: palette.white,
};
const onLight = {
  black: palette.gray100,
  red: palette.red60,
  green: palette.green60,
  yellow: palette.yellow60,
  blue: palette.blue60,
  magenta: palette.magenta60,
  cyan: palette.cyan60,
  white: palette.gray60,
  brightBlack: palette.gray70,
  brightRed: palette.red70,
  brightGreen: palette.green70,
  brightYellow: palette.yellow70,
  brightBlue: palette.blue70,
  brightMagenta: palette.magenta70,
  brightCyan: palette.cyan70,
  brightWhite: palette.gray80,
};

const theme = () => {
  const style = getComputedStyle(document.documentElement);
  const read = (name, fallback) => style.getPropertyValue(name).trim() || fallback;
  return {
    background: read("--cds-background", palette.gray100),
    foreground: read("--cds-text-primary", palette.gray10),
    cursor: read("--cds-focus", palette.white),
    cursorAccent: read("--cds-background", palette.gray100),
    selectionBackground: read("--cds-highlight", palette.blue80),
    selectionForeground: read("--cds-text-primary", palette.gray10),
    ...(document.documentElement.dataset.theme === "g10" ? onLight : onDark),
  };
};

const button = (command, label, glyph, pressed) => {
  const node = document.createElement("cds-button");
  node.setAttribute("kind", "ghost");
  node.setAttribute("size", "sm");
  node.setAttribute("tooltip-text", label);
  node.setAttribute("tooltip-position", "bottom");
  node.setAttribute("tooltip-alignment", "end");
  node.setAttribute("data-command", command);
  node.append(toSVG({ ...glyph, attrs: { ...getAttributes(glyph.attrs), slot: "icon" } }));
  node.addEventListener("click", () => pressed(command));
  return node;
};

const fitted = (pane) => {
  if (pane.node.hidden || pane.node.offsetWidth === 0) return;
  try {
    pane.fit.fit();
  } catch {}
};

const sent = (pane, frame) => {
  if (pane.socket && pane.socket.readyState === WebSocket.OPEN) pane.socket.send(frame);
};

const connect = (pane, path) => {
  const base = `${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/pty/${path}`;
  const socket = new WebSocket(`${base}${path.includes("?") ? "&" : "?"}token=${encodeURIComponent(token)}`);
  socket.binaryType = "arraybuffer";
  let settled = false;
  socket.onmessage = (message) => {
    if (pane.socket !== socket) return;
    if (typeof message.data !== "string") {
      pane.term.write(new Uint8Array(message.data));
      return;
    }
    const frame = JSON.parse(message.data);
    if (frame.attached) {
      pane.over = false;
      pane.session = frame.attached.id;
      pane.title = frame.attached.title;
      pane.heard({ kind: "attached", id: frame.attached.id, title: frame.attached.title });
      sent(pane, JSON.stringify({ resize: { cols: pane.term.cols, rows: pane.term.rows } }));
    } else if (frame.exited) {
      settled = true;
      pane.heard({ kind: "exited", code: frame.exited.code });
    } else if (frame.refused) {
      settled = true;
      pane.heard({ kind: "refused", code: frame.refused.code, said: frame.refused.said });
    }
  };
  socket.onclose = () => {
    if (pane.socket === socket && !settled) pane.heard({ kind: "lost" });
  };
  pane.socket = socket;
};

const opened = (host, path, line, column) =>
  host.dispatchEvent(new CustomEvent("teaide-open-file", { detail: { path, line, column }, bubbles: true, composed: true }));

const files = (term, host) => ({
  provideLinks(row, callback) {
    const text = term.buffer.active.getLine(row - 1)?.translateToString(true) ?? "";
    const pattern = /(^|[\s"'(\[])((?:\.{1,2}\/|\/)?(?:[\w.@-]+\/)*[\w@-][\w.@-]*\.[A-Za-z][\w]*)(?::(\d+))?(?::(\d+))?/g;
    const links = [];
    for (const match of text.matchAll(pattern)) {
      const start = match.index + match[1].length;
      const shown = match[0].slice(match[1].length);
      links.push({
        range: { start: { x: start + 1, y: row }, end: { x: start + shown.length, y: row } },
        text: shown,
        decorations: { underline: true, pointerCursor: true },
        activate: () => opened(host, match[2], Number(match[3] ?? 1), Number(match[4] ?? 1)),
      });
    }
    callback(links.length > 0 ? links : undefined);
  },
});

export const create = (host, pressed, picked) => {
  if (!host.hasAttribute("role")) host.setAttribute("role", "group");
  if (!host.hasAttribute("aria-label")) host.setAttribute("aria-label", "Terminal");
  const tabs = document.createElement("cds-tabs");
  tabs.setAttribute("type", "contained");
  tabs.className = "w-terminal-tabs";
  tabs.addEventListener("cds-tabs-selected", (event) => {
    const index = Number(event.detail?.item?.getAttribute("value"));
    if (Number.isInteger(index)) picked(index);
  });
  const search = document.createElement("cds-search");
  search.setAttribute("size", "sm");
  search.setAttribute("placeholder", "Find");
  search.setAttribute("label-text", "Find in the terminal");
  search.className = "w-terminal-find";
  const bar = document.createElement("div");
  bar.className = "w-terminal-bar";
  bar.append(
    tabs,
    search,
    button("new", "New terminal", addGlyph, pressed),
    button("split", "Split", splitGlyph, pressed),
    button("ask", "Ask agents about the selection", chatGlyph, () => {
      const pane = view.focused ?? [...view.panes][0];
      if (!pane || !pane.session) return;
      const buffer = pane.term.buffer.active;
      const recent = [];
      for (let row = Math.max(0, buffer.length - 60); row < buffer.length; row++) recent.push(buffer.getLine(row)?.translateToString(true) ?? "");
      const text = pane.term.getSelection() || recent.join("\n").trim();
      if (text === "") return;
      host.dispatchEvent(new CustomEvent("teaide-ask", { detail: { kind: "output", terminal: pane.session, title: pane.title ?? pane.session, text }, bubbles: true, composed: true }));
    }),
    button("clear", "Clear (⌘K)", eraseGlyph, pressed),
    button("close", "End the session", closeGlyph, pressed),
  );
  const body = document.createElement("div");
  body.className = "w-terminal-body";
  host.append(bar, body);
  const view = { host, tabs, search, bar, body, focused: null, labels: "", panes: new Set() };
  search.addEventListener("keydown", (event) => {
    if (event.key !== "Enter" || view.focused === null) return;
    const text = event.target.value ?? search.value ?? "";
    if (text === "") return;
    if (event.shiftKey) view.focused.search.findPrevious(text);
    else view.focused.search.findNext(text);
  });
  view.observer = new ResizeObserver(() => view.panes.forEach(fitted));
  view.observer.observe(body);
  return view;
};

export const pane = (view, heard) => {
  const node = document.createElement("div");
  node.className = "w-terminal-pane";
  node.hidden = true;
  const term = new Terminal({
    fontFamily: "'IBM Plex Mono', Menlo, monospace",
    fontSize: 14,
    lineHeight: 1.2,
    cursorBlink: true,
    scrollback: 5000,
    allowProposedApi: true,
    theme: theme(),
  });
  const fit = new FitAddon();
  const search = new SearchAddon();
  term.loadAddon(fit);
  term.loadAddon(search);
  term.loadAddon(new WebLinksAddon((event, uri) => window.open(uri, "_blank", "noopener,noreferrer")));
  term.registerLinkProvider(files(term, view.host));
  const self = { view, node, term, fit, search, heard, socket: null, over: false };
  node.lastLines = (count) => {
    const buffer = term.buffer.active;
    const lines = [];
    for (let row = Math.max(0, buffer.baseY + buffer.cursorY - 40); row <= buffer.baseY + buffer.cursorY && row < buffer.length; row++) lines.push(buffer.getLine(row)?.translateToString(true) ?? "");
    while (lines.length > 0 && lines[lines.length - 1].trim() === "") lines.pop();
    return lines.slice(-count);
  };
  term.attachCustomKeyEventHandler((event) => {
    if (event.type === "keydown" && event.key.toLowerCase() === "k" && (event.metaKey || (event.ctrlKey && event.shiftKey))) {
      term.clear();
      return false;
    }
    return true;
  });
  term.onData((data) => {
    if (self.over) heard({ kind: "typed" });
    else sent(self, encoder.encode(data));
  });
  term.onBinary((data) => sent(self, Uint8Array.from(data, (c) => c.charCodeAt(0))));
  term.onResize(({ cols, rows }) => sent(self, JSON.stringify({ resize: { cols, rows } })));
  term.textarea?.addEventListener("focus", () => heard({ kind: "focused" }));
  node.addEventListener("focusin", () => heard({ kind: "focused" }));
  view.body.append(node);
  view.panes.add(self);
  self.relook = () => (term.options.theme = theme());
  addEventListener("teaide-look", self.relook);
  term.open(node);
  document.fonts?.load(font).then(() => {
    term.options.fontFamily = "'IBM Plex Mono', Menlo, monospace";
    fitted(self);
  });
  return self;
};

export const fresh = (pane) => {
  fitted(pane);
  connect(pane, `new?cols=${pane.term.cols}&rows=${pane.term.rows}`);
};

export const join = (pane, id) => connect(pane, encodeURIComponent(id));

export const again = (pane, id) => {
  pane.socket = null;
  setTimeout(() => {
    if (pane.view.panes.has(pane)) id === undefined ? fresh(pane) : join(pane, id);
  }, 1000);
};

export const waits = (pane, text) => {
  pane.over = true;
  pane.term.write(`\x1b[2m[${text}]\x1b[0m\r\n`);
};

export const ended = (pane, code) => {
  pane.over = true;
  pane.term.write(`\r\n\x1b[2m[The session ended${typeof code === "number" ? ` with code ${code}` : ""}. Press any key to close it.]\x1b[0m\r\n`);
};

export const broken = (pane, said) => {
  pane.over = true;
  pane.term.write(`\r\n\x1b[31m[The terminal is not available: ${said} Press any key to close it.]\x1b[0m\r\n`);
};

export const dispose = (pane) => {
  const socket = pane.socket;
  pane.socket = null;
  if (socket && socket.readyState <= WebSocket.OPEN) socket.close();
  pane.view.panes.delete(pane);
  removeEventListener("teaide-look", pane.relook);
  if (pane.view.focused === pane) pane.view.focused = null;
  pane.term.dispose();
  pane.node.remove();
};

export const finish = (pane) => {
  const socket = pane.socket;
  sent(pane, JSON.stringify({ close: {} }));
  pane.socket = null;
  dispose(pane);
  if (socket) socket.onmessage = socket.onclose = null;
};

export const clear = (pane) => {
  pane.term.clear();
  pane.term.focus();
};

export const layout = (view, tabs, active, focused) => {
  const labels = tabs.map((tab) => tab.label).join("\n");
  if (labels !== view.labels) {
    view.labels = labels;
    view.tabs.replaceChildren(
      ...tabs.map((tab, index) => {
        const item = document.createElement("cds-tab");
        item.setAttribute("type", "contained");
        item.setAttribute("value", String(index));
        item.textContent = tab.label;
        return item;
      }),
    );
  }
  view.tabs.querySelectorAll("cds-tab").forEach((item, index) => item.toggleAttribute("selected", index === active));
  view.tabs.setAttribute("value", String(active));
  if (view.tabs.value !== String(active)) view.tabs.value = String(active);
  tabs.forEach((tab) => tab.panes.forEach((pane, at) => pane.term.textarea?.setAttribute("aria-label", `Terminal ${tab.label}${tab.panes.length > 1 ? `, pane ${at + 1}` : ""}`)));
  const visible = new Set(tabs[active]?.panes ?? []);
  view.panes.forEach((pane) => {
    pane.node.hidden = !visible.has(pane);
    pane.node.style.order = String((tabs[active]?.panes ?? []).indexOf(pane));
  });
  view.body.dataset.split = String(visible.size);
  view.bar.querySelector("[data-command=split]")?.toggleAttribute("disabled", visible.size > 1);
  const moved = view.focused !== focused;
  view.focused = focused;
  requestAnimationFrame(() => {
    visible.forEach(fitted);
    if (moved && view.host.contains(document.activeElement)) focused.term.focus();
  });
};

export const load = (key) => {
  try {
    return sessionStorage.getItem(key);
  } catch {
    return null;
  }
};

export const save = (key, text) => {
  try {
    sessionStorage.setItem(key, text);
  } catch {}
};

export const destroy = (view) => {
  view.observer.disconnect();
  view.host.replaceChildren();
};
