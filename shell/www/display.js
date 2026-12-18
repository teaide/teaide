// The compositor's end of the display channel (docs/os.md §4.4). It keeps the last tree of every surface with its
// version, applies a frame by copying only along its edits' paths (an unchanged subtree keeps its identity, so the
// renderer's lazy nodes skip it), hands Elm every surface that changed within an animation frame in one delivery,
// acknowledges the delivered versions on the next animation frame, and tells the kernel which surfaces are on screen:
// an <x-surface surface="Name"> marker sits next to every drawn widget, so a surface is shown exactly while some marker
// of it is in the document.
globalThis.TeaideDisplay = (() => {
  const copies = {
    replace(parent, key, value) {
      if (!Array.isArray(parent)) return { ...parent, [key]: value };
      const copy = parent.slice();
      copy[key] = value;
      return copy;
    },
    splice(items, edit) {
      const copy = items.slice();
      copy.splice(edit.at, edit.removed, ...edit.inserted);
      return copy;
    },
  };
  const patched = (tree, edits) => TeaideHost.patched(copies, tree, edits);

  const create = ({ send, deliver, frame = (callback) => requestAnimationFrame(callback), soon = (callback) => queueMicrotask(callback) }) => {
    return TeaideHost.display({
      copies, frame, soon, deliver,
      attach: (surfaces) => send({ kind: "display.attach", payload: { surfaces } }),
      acknowledge: (acks) => send({ kind: "display.acks", payload: { acks } }),
      visibility: (surface, visibility) => send({ kind: "surface.visibility", payload: { surface, visibility } }),
    });
  };

  return { patched, create };
})();

customElements.define(
  "x-surface",
  class extends HTMLElement {
    static observedAttributes = ["surface"];
    connectedCallback() {
      this.counted = this.getAttribute("surface");
      if (this.counted) globalThis.TeaideDisplay.channel?.mount(this.counted);
    }
    disconnectedCallback() {
      if (this.counted) globalThis.TeaideDisplay.channel?.unmount(this.counted);
      this.counted = null;
    }
    connectedMoveCallback() {}
    attributeChangedCallback() {
      if (!this.isConnected) return;
      this.disconnectedCallback();
      this.connectedCallback();
    }
  },
);
