// A desktop's leader (docs/os.md §2.1, Desktop.Leader): <x-leader> takes its chord (`chord`: {key, mod, shift, alt})
// before any element sees it, in the capture phase, so neither the editor nor the terminal gets the leader or the key
// after it. The leader arms it and says `leader-armed`; the next key is taken the same way and said as `leader-key`
// {key, modifiers} (letters and digits by their place on the keyboard, so ⌥ and ⇧ do not change them); Escape, a
// click, or 3 s without a key disarm it with `leader-done`. A key in `repeating` keeps it armed for 700 ms more, as
// tmux's repeatable keys do, so ⌘; then ←←← walks three tiles. Elm may move or re-insert the element as the page
// around it changes; it keeps whether it is armed.
const named = (event) => {
  const code = event.code ?? "";
  if (/^Key[A-Z]$/.test(code)) return code.slice(3).toLowerCase();
  if (/^Digit[0-9]$/.test(code)) return code.slice(5);
  if (code === "Semicolon") return ";";
  if (code === "Slash") return "/";
  if (code === "Space") return " ";
  return (event.key ?? "").toLowerCase();
};
const modifierKeys = new Set(["Shift", "Control", "Alt", "Meta", "CapsLock", "Fn"]);
const appleKeyboard = /Mac|iPhone|iPad/.test(navigator.platform ?? "");
globalThis.TeaideKeyboard = {
  family: appleKeyboard ? "apple" : "control",
  primary: event => appleKeyboard ? event.metaKey : event.ctrlKey
};

customElements.define(
  "x-leader",
  class extends HTMLElement {
    set chord(chord) {
      this.wanted = chord;
    }
    get chord() {
      return this.wanted;
    }
    set repeating(keys) {
      this.repeat = new Set(keys ?? []);
    }
    get repeating() {
      return [...(this.repeat ?? [])];
    }
    connectedCallback() {
      if (Object.hasOwn(this, "chord")) {
        const early = this.chord;
        delete this.chord;
        this.chord = early;
      }
      if (Object.hasOwn(this, "repeating")) {
        const early = this.repeating;
        delete this.repeating;
        this.repeating = early;
      }
      this.armed ??= false;
      this.timer ??= 0;
      if (this.armed) this.arm(700);
      this.keyed = (event) => this.key(event);
      this.clicked = () => this.armed && this.done();
      window.addEventListener("keydown", this.keyed, true);
      window.addEventListener("pointerdown", this.clicked, true);
    }
    connectedMoveCallback() {}
    disconnectedCallback() {
      window.removeEventListener("keydown", this.keyed, true);
      window.removeEventListener("pointerdown", this.clicked, true);
      clearTimeout(this.timer);
    }
    leads(event) {
      const chord = this.wanted;
      if (!chord) return false;
      const held = globalThis.TeaideKeyboard.primary(event);
      return named(event) === chord.key && held === !!chord.mod && event.shiftKey === !!chord.shift && event.altKey === !!chord.alt;
    }
    arm(wait) {
      this.armed = true;
      clearTimeout(this.timer);
      this.timer = setTimeout(() => this.done(), wait);
    }
    done() {
      this.armed = false;
      clearTimeout(this.timer);
      this.dispatchEvent(new CustomEvent("leader-done", { bubbles: true }));
    }
    key(event) {
      if (event.isComposing || modifierKeys.has(event.key)) return;
      if (!this.armed) {
        if (!this.leads(event)) return;
        event.preventDefault();
        event.stopImmediatePropagation();
        this.arm(3000);
        this.dispatchEvent(new CustomEvent("leader-armed", { bubbles: true }));
        return;
      }
      event.preventDefault();
      event.stopImmediatePropagation();
      if (event.key === "Escape") return this.done();
      const key = named(event);
      const modifiers = [globalThis.TeaideKeyboard.primary(event) && "mod", event.shiftKey && "shift", event.altKey && "alt"].filter(Boolean);
      if (this.repeat?.has(key)) this.arm(700);
      else {
        this.armed = false;
        clearTimeout(this.timer);
      }
      this.dispatchEvent(new CustomEvent("leader-key", { detail: { key, modifiers }, bubbles: true }));
      if (!this.armed) this.dispatchEvent(new CustomEvent("leader-done", { bubbles: true }));
    }
  },
);
