// <x-page-hand> lies over the shared browser's picture and gives it the keys only a window can take:
// ⌘A, ⌘Z, ⇧⌘Z, ⌘C and ⌘X (Ctrl elsewhere than on Apple's systems) are told as "page-chord" ({ chord }), and text pasted
// while it has the focus as "page-pasted" ({ text }). What the page had selected comes back through taken(text) and
// goes to this computer's clipboard; the write starts within the key press with a promise of the text, as Safari asks.
customElements.define(
  "x-page-hand",
  class extends HTMLElement {
    #lifetime;
    #awaited = null;

    connectedCallback() {
      this.#lifetime = new AbortController();
      const { signal } = this.#lifetime;
      const apple = /Mac|iP/.test(navigator.platform);
      const tell = (name, detail) => this.dispatchEvent(new CustomEvent(name, { detail }));
      this.addEventListener("keydown", (event) => {
        if (event.altKey || event.metaKey !== apple || event.ctrlKey === apple) return;
        const letter = (/^[a-z]$/i.test(event.key) ? event.key : event.code.replace(/^Key/, "")).toLowerCase();
        const chord = (event.shiftKey ? { z: "redo" } : { a: "select_all", z: "undo", c: "copy", x: "cut" })[letter];
        if (!chord) return;
        event.preventDefault();
        if (chord === "copy" || chord === "cut") this.#await();
        tell("page-chord", { chord });
      }, { signal });
      document.addEventListener("paste", (event) => {
        const text = event.clipboardData?.getData("text/plain");
        if (document.activeElement !== this || !text) return;
        event.preventDefault();
        tell("page-pasted", { text });
      }, { signal });
    }

    disconnectedCallback() {
      this.#lifetime.abort();
      this.#awaited?.reject();
      this.#awaited = null;
    }

    #await() {
      this.#awaited?.reject();
      this.#awaited = Promise.withResolvers();
      const blob = this.#awaited.promise.then((text) => new Blob([text], { type: "text/plain" }));
      blob.catch(() => {});
      navigator.clipboard?.write([new ClipboardItem({ "text/plain": blob })]).catch(() => {});
    }

    taken(text) {
      const awaited = this.#awaited;
      this.#awaited = null;
      if (text === "") awaited?.reject();
      else if (navigator.clipboard) awaited?.resolve(text);
      else {
        document.addEventListener("copy", (event) => {
          event.clipboardData.setData("text/plain", text);
          event.preventDefault();
        }, { once: true });
        document.execCommand("copy");
      }
    }
  },
);
