// The compositor's end of the display channel (docs/os.md §4.4). It keeps the last tree of every surface with its
// version, applies a frame by copying only along its edits' paths (an unchanged subtree keeps its identity, so the
// renderer's lazy nodes skip it), hands Elm every surface that changed within an animation frame in one delivery,
// acknowledges the delivered versions on the next animation frame, and tells the kernel which surfaces are on screen:
// an <x-surface surface="Name"> marker sits next to every drawn widget, so a surface is shown exactly while some marker
// of it is in the document.
globalThis.TeaideDisplay = (() => {
  const patched = (tree, edits) => {
    const root = { tree };
    for (const edit of edits) {
      const path = ["tree", ...edit.path];
      let parent = root;
      for (let i = 0; i < path.length - 1; i++) {
        const child = parent[path[i]];
        parent[path[i]] = Array.isArray(child) ? child.slice() : { ...child };
        parent = parent[path[i]];
      }
      const last = path[path.length - 1];
      if ("set" in edit) parent[last] = edit.set;
      else {
        const items = parent[last].slice();
        items.splice(edit.at, edit.removed, ...edit.inserted);
        parent[last] = items;
      }
    }
    return root.tree;
  };

  const create = ({ send, deliver, frame = (callback) => requestAnimationFrame(callback), soon = (callback) => queueMicrotask(callback) }) => {
    const held = new Map();
    const fresh = new Map();
    const painted = new Map();
    const mounted = new Map();
    const reported = new Map();
    let delivering = false;
    let acking = false;
    let reporting = false;

    const acknowledge = () => {
      acking = false;
      if (painted.size === 0) return;
      const acks = [...painted].map(([surface, version]) => ({ surface, version }));
      painted.clear();
      send({ kind: "display.acks", payload: { acks } });
    };
    const flush = () => {
      delivering = false;
      if (fresh.size === 0) return;
      const frames = [...fresh].map(([surface, tree]) => ({ surface, tree }));
      for (const [surface] of fresh) painted.set(surface, held.get(surface).version);
      fresh.clear();
      deliver(frames);
      if (!acking) {
        acking = true;
        frame(acknowledge);
      }
    };
    const report = () => {
      reporting = false;
      for (const [surface, count] of mounted) {
        const sight = count > 0 ? "shown" : "hidden";
        if ((reported.get(surface) ?? "hidden") !== sight) send({ kind: "surface.visibility", payload: { surface, visibility: { tag: sight } } });
        reported.set(surface, sight);
        if (count <= 0) mounted.delete(surface);
      }
    };
    const counted = (surface, step) => {
      mounted.set(surface, (mounted.get(surface) ?? 0) + step);
      if (!reporting) {
        reporting = true;
        soon(report);
      }
    };

    return {
      received: ({ surface, version, base, edits }) => {
        const known = held.get(surface);
        if (base !== 0 && known?.version !== base) {
          send({ kind: "display.attach", payload: { surfaces: [{ surface, have: known?.version ?? 0 }] } });
          return;
        }
        const tree = patched(base === 0 ? null : known.tree, edits);
        held.set(surface, { version, tree });
        fresh.set(surface, tree);
        if (!delivering) {
          delivering = true;
          frame(flush);
        }
      },
      opened: () => {
        reported.clear();
        painted.clear();
        send({ kind: "display.attach", payload: { surfaces: [...held].map(([surface, known]) => ({ surface, have: known.version })) } });
        report();
      },
      mount: (surface) => counted(surface, 1),
      unmount: (surface) => counted(surface, -1),
      held,
    };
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
