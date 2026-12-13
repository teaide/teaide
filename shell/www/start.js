// A start screen of live tiles (docs/os.md §3.3, Desktop.Start). <x-start> holds the start screen or the app on
// screen, and does at frame rate what must not wait for Elm:
// - Dragging a tile ([data-tile]): past 6 px of travel the tile is lifted (`start-grab` {key}); the lifted copy Elm
//   draws follows the pointer through the --px and --py properties set on this element, every animation frame, and
//   the start screen scrolls near its edges. The cell under the pointer in a group's grid ([data-group-grid], cells
//   counted from [data-across]) is told only when it changes (`start-hover` {group, x, y}), so Elm moves the other
//   tiles out of the way a few times a second and nothing reaches the core; letting go says `start-drop`, Escape
//   `start-cancel`. The click that ends a drag is swallowed, so a drag never opens the tile.
// - The desktop's start keys (`chords`: [{key, mod, shift, alt, run}] with run "start", "next" or "previous") are
//   taken at the window in the capture phase, before the editor or the terminal: `start-key` {run}. While ⌥ (or
//   whichever modifier the switcher chord holds) stays down after a "next" or "previous", further presses step the
//   switcher, and releasing it says `start-switched`, as Alt-Tab does.
// - A live tile's frames (.st-face.st-flips-N > .st-frame) take turns: each stays 5 s, the tiles staggered 1.3 s apart
//   by their --s, so the screen never moves at once; this marks the frame on show [data-flip=shown] and the one before
//   it [data-flip=gone], and start.css slides them in Carbon's durations. Nothing moves while a tile is dragged or when
//   the person prefers reduced motion.
// <x-tail surface="view:terminal" lines="6"> shows the last lines of the terminal in that surface, read from its
// element once a second while it is on screen, with nothing sent anywhere.
// TeaideKeyboard: the keyboard's family (apple or control) and its primary modifier, for connect.js too.
globalThis.TeaideKeyboard = (() => {
  const apple = /Mac|iPhone|iPad/.test(navigator.platform ?? "");
  return { family: apple ? "apple" : "control", primary: (event) => (apple ? event.metaKey : event.ctrlKey) };
})();
(() => {
  const keyboard = globalThis.TeaideKeyboard;
  const named = (event) => {
    const code = event.code ?? "";
    if (code === "Tab") return "tab";
    if (code === "Escape") return "escape";
    if (/^Key[A-Z]$/.test(code)) return code.slice(3).toLowerCase();
    return (event.key ?? "").toLowerCase();
  };

  customElements.define(
    "x-start",
    class extends HTMLElement {
      set chords(chords) {
        this.wanted = Array.isArray(chords) ? chords : [];
      }
      get chords() {
        return this.wanted ?? [];
      }
      connectedCallback() {
        if (Object.hasOwn(this, "chords")) {
          const early = this.chords;
          delete this.chords;
          this.chords = early;
        }
        if (this.listening) return;
        this.listening = true;
        this.keyed = (event) => this.key(event);
        this.released = (event) => this.release(event);
        this.pressed = (event) => this.press(event);
        this.moved = (event) => this.move(event);
        this.lifted = (event) => this.up(event);
        window.addEventListener("keydown", this.keyed, true);
        window.addEventListener("keyup", this.released, true);
        this.addEventListener("pointerdown", this.pressed);
      }
      connectedMoveCallback() {}
      disconnectedCallback() {
        window.removeEventListener("keydown", this.keyed, true);
        window.removeEventListener("keyup", this.released, true);
        this.removeEventListener("pointerdown", this.pressed);
        this.listening = false;
        this.stop();
      }
      tell(name, detail) {
        this.dispatchEvent(new CustomEvent(name, { detail, bubbles: true }));
      }
      key(event) {
        if (event.isComposing) return;
        if (this.drag?.lifted && event.key === "Escape") {
          event.preventDefault();
          event.stopImmediatePropagation();
          this.tell("start-cancel", {});
          this.stop();
          return;
        }
        const held = keyboard.primary(event);
        const found = this.chords.find((chord) => chord.key === named(event) && held === !!chord.mod && event.shiftKey === !!chord.shift && event.altKey === !!chord.alt);
        if (!found) return;
        event.preventDefault();
        event.stopImmediatePropagation();
        if (found.run !== "start") this.switching = found.alt ? "Alt" : found.mod ? (keyboard.family === "apple" ? "Meta" : "Control") : null;
        this.tell("start-key", { run: found.run });
      }
      release(event) {
        if (this.switching && event.key === this.switching) {
          this.switching = null;
          this.tell("start-switched", {});
        }
      }
      press(event) {
        if (event.button !== 0 || this.drag) return;
        const tile = event.target.closest?.("[data-tile]");
        if (!tile || !this.contains(tile) || event.target.closest("[data-tile-more]")) return;
        const rect = tile.getBoundingClientRect();
        this.drag = { key: tile.dataset.tile, pointer: event.pointerId, x: event.clientX, y: event.clientY, dx: event.clientX - rect.left, dy: event.clientY - rect.top, lifted: false, at: null, frame: 0, last: null };
        window.addEventListener("pointermove", this.moved, true);
        window.addEventListener("pointerup", this.lifted, true);
        window.addEventListener("pointercancel", this.lifted, true);
      }
      move(event) {
        const drag = this.drag;
        if (!drag || event.pointerId !== drag.pointer) return;
        drag.last = { x: event.clientX, y: event.clientY };
        if (!drag.lifted) {
          if (Math.hypot(event.clientX - drag.x, event.clientY - drag.y) < 6) return;
          drag.lifted = true;
          this.setPointerCapture?.(event.pointerId);
          document.documentElement.dataset.dragging = "start-tile";
          this.tell("start-grab", { key: drag.key });
        }
        event.preventDefault();
        if (drag.frame === 0) drag.frame = requestAnimationFrame(() => this.frame());
      }
      frame() {
        const drag = this.drag;
        if (!drag) return;
        drag.frame = 0;
        const { x, y } = drag.last;
        this.style.setProperty("--px", `${Math.round(x - drag.dx)}px`);
        this.style.setProperty("--py", `${Math.round(y - drag.dy)}px`);
        const screen = this.querySelector("[data-start]");
        if (screen) {
          const bounds = screen.getBoundingClientRect();
          const edge = 48;
          const by = y < bounds.top + edge ? -Math.ceil((bounds.top + edge - y) / 4) : y > bounds.bottom - edge ? Math.ceil((y - bounds.bottom + edge) / 4) : 0;
          if (by !== 0) {
            screen.scrollTop += by;
            drag.frame = requestAnimationFrame(() => this.frame());
          }
        }
        let at = null;
        const grids = [...this.querySelectorAll("[data-group-grid]")].map((grid) => ({ grid, rect: grid.getBoundingClientRect() }));
        const inside = grids.filter(({ rect }) => x >= rect.left && x <= rect.right && y >= rect.top && y <= rect.bottom);
        for (const { grid, rect } of inside.length > 0 ? inside : grids) {
          const across = Number(grid.dataset.across) || 6;
          const pitch = rect.width / across;
          if (x < rect.left - pitch / 2 || x > rect.right + pitch / 2 || y < rect.top - pitch || y > rect.bottom + pitch) continue;
          const cellX = Math.max(0, Math.min(across - 1, Math.floor((x - rect.left) / pitch)));
          const cellY = Math.max(0, Math.floor((y - rect.top) / pitch));
          at = { group: Number(grid.dataset.groupGrid), x: cellX, y: cellY };
          break;
        }
        if (at && (!drag.at || drag.at.group !== at.group || drag.at.x !== at.x || drag.at.y !== at.y)) {
          drag.at = at;
          this.tell("start-hover", at);
        }
      }
      up(event) {
        const drag = this.drag;
        if (!drag || event.pointerId !== drag.pointer) return;
        if (drag.lifted) {
          const swallow = (click) => {
            click.stopPropagation();
            click.preventDefault();
          };
          window.addEventListener("click", swallow, { capture: true, once: true });
          setTimeout(() => window.removeEventListener("click", swallow, true), 0);
          this.tell(event.type === "pointercancel" ? "start-cancel" : "start-drop", {});
        }
        this.stop();
      }
      stop() {
        const drag = this.drag;
        if (drag?.frame) cancelAnimationFrame(drag.frame);
        this.drag = null;
        delete document.documentElement.dataset.dragging;
        window.removeEventListener("pointermove", this.moved, true);
        window.removeEventListener("pointerup", this.lifted, true);
        window.removeEventListener("pointercancel", this.lifted, true);
      }
    },
  );

  customElements.define(
    "x-tail",
    class extends HTMLElement {
      connectedCallback() {
        this.timer ??= 0;
        const read = () => {
          this.timer = setTimeout(read, 1000);
          if (document.hidden || !this.isConnected) return;
          const surface = [...document.querySelectorAll("[data-surface]")].find((found) => found.dataset.surface === this.getAttribute("surface"));
          const panes = surface ? [...surface.querySelectorAll(".w-terminal-pane")].filter((pane) => typeof pane.lastLines === "function") : [];
          const pane = panes.find((found) => !found.hidden) ?? panes[0];
          const lines = pane ? pane.lastLines(40) : [];
          const prompt = /^(?:\S+@\S+\s+)?(\S*)\s*[%$#❯›>]\s?(.*)$/;
          const prompts = lines.map((line, at) => ({ at, found: prompt.exec(line) })).filter((each) => each.found);
          const ran = prompts.filter((each) => each.found[2].trim() !== "").at(-1);
          const after = ran ? prompts.find((each) => each.at > ran.at) : undefined;
          const place = (prompts.at(-1)?.found[1] ?? "").replace(/[\]):]+$/, "");
          const output = ran ? lines.slice(ran.at + 1, after ? after.at : lines.length).filter((line) => line.trim() !== "").at(-1)?.trim() : undefined;
          const said = lines.length === 0 ? ["Nothing run yet", "Open to start a shell"]
            : ran && after ? [ran.found[2].trim(), output ? `Done · ${output}` : "Done"]
            : ran ? [ran.found[2].trim(), output ? `Running · ${output}` : "Running"]
            : [place ? `Ready in ${place}` : "Ready", "No command run yet"];
          if (this.dataset.said !== said.join("\n")) {
            this.dataset.said = said.join("\n");
            this.replaceChildren(...said.map((text, index) => Object.assign(document.createElement("span"), { className: index === 0 ? "st-tail-command" : "st-tail-state cds--type-label-01", textContent: text })));
          }
          this.toggleAttribute("data-empty", lines.length === 0);
          this.toggleAttribute("data-ran", !!ran);
        };
        if (this.timer === 0) read();
      }
      disconnectedCallback() {
        clearTimeout(this.timer);
        this.timer = 0;
      }
    },
  );
  const still = matchMedia("(prefers-reduced-motion: reduce)");
  setInterval(() => {
    if (still.matches || document.documentElement.hasAttribute("data-dragging")) return;
    const now = Date.now();
    for (const face of document.querySelectorAll(".st-face:is(.st-flips-2, .st-flips-3, .st-flips-4)")) {
      const frames = [...face.children].filter((child) => child.classList.contains("st-frame"));
      const stagger = Number(getComputedStyle(face).getPropertyValue("--s")) || 0;
      const shown = Math.floor((now + stagger * 1300) / 5000) % frames.length;
      frames.forEach((frame, index) => {
        const flip = index === shown ? "shown" : index === (shown + frames.length - 1) % frames.length ? "gone" : "waiting";
        if (frame.dataset.flip === flip) return;
        if (flip === "shown" && frame.dataset.flip === "gone") {
          frame.dataset.flip = "waiting";
          getComputedStyle(frame).translate;
        }
        frame.dataset.flip = flip;
      });
    }
  }, 250);
})();
