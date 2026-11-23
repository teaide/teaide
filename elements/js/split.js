// The DOM side of x-split: a shadow root of slots and sashes, pointer and key input on the sashes, a `split-nudge`
// {handle, by} event that moves a sash as a key on it would (a tiled centre's keyboard resize), and the box's size. The sizes themselves come from elements/x_split.ml (Geometry.Split), so a drag never leaves the page.

const style = `
:host { display: flex; min-inline-size: 0; min-block-size: 0; overflow: hidden; position: relative; }
:host([data-axis="down"]) { flex-direction: column; }
.pane { display: flex; flex-direction: column; flex: none; min-inline-size: 0; min-block-size: 0; overflow: hidden; }
.pane[hidden] { display: none; }
.pane > slot { display: contents; }
.sash { flex: none; position: relative; z-index: 1; inline-size: 1px; background: var(--cds-border-subtle-00, #393939); touch-action: none; outline: none; }
:host([data-axis="down"]) .sash { inline-size: auto; block-size: 1px; }
.sash::after { content: ""; position: absolute; inset-block: 0; inset-inline: -2px; cursor: col-resize; }
:host([data-axis="down"]) .sash::after { inset-block: -2px; inset-inline: 0; cursor: row-resize; }
.sash::before { content: ""; position: absolute; inset-block: 0; inset-inline: -1px 0; inline-size: 2px; background: transparent; transition: background 110ms cubic-bezier(0.2, 0, 0.38, 0.9); }
:host([data-axis="down"]) .sash::before { inset-inline: 0; inset-block: -1px 0; inline-size: auto; block-size: 2px; }
.sash:hover::before, .sash:focus-visible::before, .sash[data-dragging]::before { background: var(--cds-border-interactive, #4589ff); transition-delay: 110ms; }
.sash[data-dragging]::before, .sash:focus-visible::before { transition-delay: 0ms; }
.sash[hidden] { display: none; }
`;

export const mount = (host) => {
  const root = host.shadowRoot ?? host.attachShadow({ mode: "open" });
  if (root.querySelector("style") === null) {
    const sheet = document.createElement("style");
    sheet.textContent = style;
    root.append(sheet);
  }
  return root;
};

export const frame = (host, axis, keys) => {
  const root = mount(host);
  host.dataset.axis = axis;
  const known = [...root.querySelectorAll(".pane")].map((pane) => pane.dataset.key);
  if (known.length === keys.length && known.every((key, index) => key === keys[index])) return;
  for (const node of [...root.querySelectorAll(".pane, .sash")]) node.remove();
  keys.forEach((key, index) => {
    if (index > 0) {
      const sash = document.createElement("div");
      sash.className = "sash";
      sash.dataset.handle = String(index - 1);
      sash.setAttribute("role", "separator");
      sash.setAttribute("tabindex", "0");
      sash.setAttribute("aria-orientation", axis === "down" ? "horizontal" : "vertical");
      root.append(sash);
    }
    const pane = document.createElement("div");
    pane.className = "pane";
    pane.dataset.key = key;
    const slot = document.createElement("slot");
    slot.name = `pane-${key}`;
    pane.append(slot);
    root.append(pane);
  });
};

export const extent = (host) => Math.round(host.dataset.axis === "down" ? host.clientHeight : host.clientWidth);

export const place = (host, sizes) => {
  const root = host.shadowRoot;
  if (!root) return;
  const panes = [...root.querySelectorAll(".pane")];
  let shown = 0;
  panes.forEach((pane, index) => {
    const size = sizes[index] ?? 0;
    const hidden = size <= 0;
    if (pane.hidden !== hidden) pane.hidden = hidden;
    const basis = `${size}px`;
    if (pane.style.flexBasis !== basis) pane.style.flexBasis = basis;
    if (!hidden) shown += 1;
    const sash = pane.previousElementSibling;
    if (sash?.classList.contains("sash")) {
      const lone = hidden || shown <= 1;
      if (sash.hidden !== lone) sash.hidden = lone;
      sash.setAttribute("aria-valuenow", String(size));
    }
  });
};

export const watch = (host, resized, dragged) => {
  const root = mount(host);
  let start = null;
  let frameId = 0;
  let last = 0;
  const along = (event) => (host.dataset.axis === "down" ? event.clientY : event.clientX);
  const open = (event) => {
    const sash = event.target.closest?.(".sash");
    if (!sash) return;
    event.preventDefault();
    sash.setPointerCapture(event.pointerId);
    sash.dataset.dragging = "";
    start = { sash, handle: Number(sash.dataset.handle), from: along(event), pointer: event.pointerId };
    last = 0;
    dragged(start.handle, 0, 0);
  };
  const move = (event) => {
    if (!start || event.pointerId !== start.pointer) return;
    last = Math.round(along(event) - start.from);
    if (frameId) return;
    frameId = requestAnimationFrame(() => {
      frameId = 0;
      if (start) dragged(start.handle, last, 1);
    });
  };
  const close = (event) => {
    if (!start || event.pointerId !== start.pointer) return;
    if (frameId) cancelAnimationFrame(frameId);
    frameId = 0;
    const done = start;
    start = null;
    delete done.sash.dataset.dragging;
    dragged(done.handle, Math.round(along(event) - done.from), 2);
  };
  const key = (event) => {
    const sash = event.target.closest?.(".sash");
    if (!sash) return;
    const step = event.shiftKey ? 64 : 16;
    const by = { ArrowLeft: -step, ArrowUp: -step, ArrowRight: step, ArrowDown: step }[event.key];
    if (by === undefined) return;
    event.preventDefault();
    const handle = Number(sash.dataset.handle);
    dragged(handle, 0, 0);
    dragged(handle, by, 2);
  };
  root.addEventListener("pointerdown", open);
  root.addEventListener("pointermove", move);
  root.addEventListener("pointerup", close);
  root.addEventListener("pointercancel", close);
  root.addEventListener("keydown", key);
  const nudge = (event) => {
    const handle = Number(event.detail?.handle);
    const by = Math.round(Number(event.detail?.by));
    if (!Number.isFinite(handle) || !Number.isFinite(by) || handle < 0) return;
    dragged(handle, 0, 0);
    dragged(handle, by, 2);
  };
  host.addEventListener("split-nudge", nudge);
  const observer = new ResizeObserver(() => resized());
  observer.observe(host);
  return { observer, open, move, close, key, nudge };
};

export const unwatch = (host, watching) => {
  const root = host.shadowRoot;
  watching.observer.disconnect();
  root?.removeEventListener("pointerdown", watching.open);
  root?.removeEventListener("pointermove", watching.move);
  root?.removeEventListener("pointerup", watching.close);
  root?.removeEventListener("pointercancel", watching.close);
  root?.removeEventListener("keydown", watching.key);
  host.removeEventListener("split-nudge", watching.nudge);
};
