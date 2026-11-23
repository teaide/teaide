// The compositor's surface layer (docs/os.md §4.5). Native primitives and views (an editor tab's x-editor, a dock's
// view with its terminal or widget) live in one flat keyed list, <x-layer>, that Elm never re-parents; the layout only
// draws empty <x-slot surface="key"> boxes, and each surface is positioned over the slot of its key. Moving a tab to
// another group, a view to another dock, resizing, folding or switching layouts moves or replaces slots; the element
// keeps its state (undo, selection, scroll, language server, terminal session). A surface whose slot is gone or hidden
// is hidden, not destroyed. Positions are written in the same frame: in the ResizeObserver's callback when a slot
// resizes (a sash drag), and in a microtask after Elm adds, moves or hides slots.
// A pointer pressed in a surface says `surface-focus` {surface} on the layer (not the focus moving there: an element
// that takes the focus back by itself must not move the person) (a tiled centre focuses that
// tile); `focus(key)` puts the keyboard's focus into a surface once it is placed: the editor's text, the terminal's
// input, else the surface itself.
// <x-float> is a view floating over the workbench: its header moves it and its grip resizes it at frame rate, and
// letting go tells the shell once, with float-moved {x, y, width, height}.
globalThis.TeaideLayer = (() => {
  const placement = (base, slots) => {
    const slot = slots.find((found) => found.shown && found.rect.width > 0 && found.rect.height > 0);
    if (slot === undefined) return null;
    return {
      x: Math.round(slot.rect.left - base.left),
      y: Math.round(slot.rect.top - base.top),
      width: Math.round(slot.rect.width),
      height: Math.round(slot.rect.height),
    };
  };

  const slots = new Map();
  const layers = new Set();
  let scheduled = false;

  const put = (surface, at) => {
    if (at === null) {
      if (surface.dataset.placed !== "away") surface.dataset.placed = "away";
      return;
    }
    const style = surface.style;
    for (const [property, value] of [
      ["left", at.x],
      ["top", at.y],
      ["width", at.width],
      ["height", at.height],
    ]) {
      const pixels = `${value}px`;
      if (style[property] !== pixels) style[property] = pixels;
    }
    if (surface.dataset.placed !== "here") surface.dataset.placed = "here";
  };
  const place = (layer) => {
    const base = layer.getBoundingClientRect();
    for (const surface of layer.children) {
      const key = surface.dataset.surface;
      if (!key) continue;
      put(surface, placement(base, [...(slots.get(key) ?? [])].map((slot) => ({ rect: slot.getBoundingClientRect(), shown: slot.isConnected && !slot.hidden }))));
    }
  };
  const placeAll = () => {
    scheduled = false;
    for (const layer of layers) place(layer);
  };
  const schedule = () => {
    if (scheduled) return;
    scheduled = true;
    queueMicrotask(placeAll);
  };
  const resizes = typeof ResizeObserver === "function" ? new ResizeObserver(placeAll) : null;
  const register = (key, slot) => {
    if (!slots.has(key)) slots.set(key, new Set());
    slots.get(key).add(slot);
  };
  const unregister = (key, slot) => {
    slots.get(key)?.delete(slot);
    if (slots.get(key)?.size === 0) slots.delete(key);
  };

  const focus = (key) =>
    requestAnimationFrame(() => {
      for (const layer of layers) {
        const surface = [...layer.children].find((found) => found.dataset.surface === key);
        if (!surface || surface.dataset.placed !== "here" || surface.contains(document.activeElement)) continue;
        const inner = surface.querySelector(".cm-content, .xterm-helper-textarea, textarea, input");
        if (inner) inner.focus({ preventScroll: true });
        else {
          if (!surface.hasAttribute("tabindex")) surface.setAttribute("tabindex", "-1");
          surface.focus({ preventScroll: true });
        }
      }
    });

  return { placement, slots, layers, schedule, resizes, register, unregister, placeAll, focus };
})();

customElements.define(
  "x-layer",
  class extends HTMLElement {
    connectedCallback() {
      globalThis.TeaideLayer.layers.add(this);
      if (!this.telling) {
        this.telling = (event) => {
          const surface = event.target.closest?.("[data-surface]");
          if (surface && surface.parentElement === this)
            this.dispatchEvent(new CustomEvent("surface-focus", { detail: { surface: surface.dataset.surface }, bubbles: true }));
        };
        this.addEventListener("pointerdown", this.telling, true);
      }
      this.watching ??= new MutationObserver(() => globalThis.TeaideLayer.schedule());
      this.watching.observe(this, { childList: true });
      globalThis.TeaideLayer.resizes?.observe(this);
      globalThis.TeaideLayer.schedule();
    }
    disconnectedCallback() {
      globalThis.TeaideLayer.layers.delete(this);
      this.watching?.disconnect();
      globalThis.TeaideLayer.resizes?.unobserve(this);
    }
    connectedMoveCallback() {}
  },
);

customElements.define(
  "x-slot",
  class extends HTMLElement {
    static observedAttributes = ["surface", "hidden"];
    connectedCallback() {
      this.key = this.getAttribute("surface");
      if (this.key) globalThis.TeaideLayer.register(this.key, this);
      globalThis.TeaideLayer.resizes?.observe(this);
      globalThis.TeaideLayer.schedule();
    }
    disconnectedCallback() {
      if (this.key) globalThis.TeaideLayer.unregister(this.key, this);
      this.key = null;
      globalThis.TeaideLayer.resizes?.unobserve(this);
      globalThis.TeaideLayer.schedule();
    }
    connectedMoveCallback() {
      globalThis.TeaideLayer.schedule();
    }
    attributeChangedCallback(name) {
      if (!this.isConnected) return;
      if (name === "surface") {
        if (this.key) globalThis.TeaideLayer.unregister(this.key, this);
        this.key = this.getAttribute("surface");
        if (this.key) globalThis.TeaideLayer.register(this.key, this);
      }
      globalThis.TeaideLayer.schedule();
    }
  },
);

customElements.define(
  "x-float",
  class extends HTMLElement {
    set rect(rect) {
      this.wanted = rect;
      if (this.gesture) return;
      this.show(rect);
      globalThis.TeaideLayer.schedule();
    }
    get rect() {
      return this.wanted;
    }
    show(rect) {
      if (!rect) return;
      for (const [property, value] of [
        ["left", rect.x],
        ["top", rect.y],
        ["width", rect.width],
        ["height", rect.height],
      ]) {
        const pixels = `${value}px`;
        if (this.style[property] !== pixels) this.style[property] = pixels;
      }
    }
    connectedCallback() {
      if (Object.hasOwn(this, "rect")) {
        const early = this.rect;
        delete this.rect;
        this.rect = early;
      }
      this.show(this.wanted);
      if (this.listening) return;
      this.listening = true;
      let frame = 0;
      let last = null;
      this.addEventListener("pointerdown", (event) => {
        const grip = event.target.closest?.("[data-float-grip]");
        const handle = event.target.closest?.("[data-float-handle]");
        if ((!grip && !handle) || event.target.closest?.("button, cds-icon-button, cds-overflow-menu") || !this.wanted) return;
        event.preventDefault();
        event.target.setPointerCapture?.(event.pointerId);
        this.gesture = { kind: grip ? "resize" : "move", from: { x: event.clientX, y: event.clientY }, start: { ...this.wanted }, pointer: event.pointerId };
        last = { ...this.wanted };
      });
      this.addEventListener("pointermove", (event) => {
        const gesture = this.gesture;
        if (!gesture || event.pointerId !== gesture.pointer) return;
        const dx = Math.round(event.clientX - gesture.from.x);
        const dy = Math.round(event.clientY - gesture.from.y);
        last =
          gesture.kind === "move"
            ? { ...gesture.start, x: Math.max(0, gesture.start.x + dx), y: Math.max(0, gesture.start.y + dy) }
            : { ...gesture.start, width: Math.max(200, gesture.start.width + dx), height: Math.max(120, gesture.start.height + dy) };
        if (frame) return;
        frame = requestAnimationFrame(() => {
          frame = 0;
          this.show(last);
          globalThis.TeaideLayer.placeAll();
        });
      });
      const ended = (event) => {
        const gesture = this.gesture;
        if (!gesture || event.pointerId !== gesture.pointer) return;
        this.gesture = null;
        this.show(last);
        globalThis.TeaideLayer.placeAll();
        if (last.x !== gesture.start.x || last.y !== gesture.start.y || last.width !== gesture.start.width || last.height !== gesture.start.height) {
          this.wanted = last;
          this.dispatchEvent(new CustomEvent("float-moved", { detail: last, bubbles: true }));
        }
      };
      this.addEventListener("pointerup", ended);
      this.addEventListener("pointercancel", ended);
    }
  },
);
