import * as Y from "yjs";
import { EditorView, Decoration, ViewPlugin, keymap, showPanel, showTooltip } from "@codemirror/view";
import { StateField, StateEffect } from "@codemirror/state";
import { history, historyKeymap } from "@codemirror/commands";
import { yCollab, yUndoManagerKeymap } from "y-codemirror.next";
import { open } from "./editor.js";
import { join, leave, watch, admitted, threadsWhere, hex, comment, personOf } from "./collab.js";
import { el, threadsView } from "./collab-thread.js";

const opened = StateEffect.define();

const commenting = (room, path) => {
  const absolute = (text) => {
    const found = Y.createAbsolutePositionFromRelativePosition(
      Y.decodeRelativePosition(Uint8Array.from(atob(text), (c) => c.charCodeAt(0))),
      room.doc,
    );
    return found === null ? null : found.index;
  };
  const encoded = (index, assoc) => btoa(String.fromCharCode(...Y.encodeRelativePosition(Y.createRelativePositionFromTypeIndex(room.text, index, assoc))));
  const spans = () =>
    threadsWhere((target) => target.tag === "file" && target.room === room.name)
      .filter((thread) => thread.resolved === null)
      .flatMap((thread) => {
        const from = absolute(thread.target.anchor);
        const to = absolute(thread.target.head);
        if (from === null || to === null || to <= from) return [];
        const colour = hex(personOf(thread.comments[0].author).colour);
        return [
          Decoration.mark({
            class: "cm-teaide-comment",
            attributes: { "data-thread": thread.id, style: `background-color: ${colour}33; border-bottom: 2px solid ${colour}` },
          }).range(from, to),
        ];
      });
  const panel = (view, content) => {
    const close = el("cds-button", { size: "sm", kind: "ghost" }, ["Close"]);
    close.addEventListener("click", () => view.dispatch({ effects: opened.of(null) }));
    const dom = el("div", { class: "collab-panel" }, [content.dom, close]);
    return () => ({ dom, destroy: content.destroy });
  };
  const panelled = StateField.define({
    create: () => null,
    update: (value, transaction) => transaction.effects.reduce((current, effect) => (effect.is(opened) ? effect.value : current), value),
    provide: (field) => showPanel.from(field),
  });
  const marks = ViewPlugin.fromClass(
    class {
      constructor(view) {
        this.decorations = Decoration.set(spans(), true);
        this.stop = watch(() => view.dispatch({}));
      }
      update() {
        this.decorations = Decoration.set(spans(), true);
      }
      destroy() {
        this.stop();
      }
    },
    {
      decorations: (plugin) => plugin.decorations,
      eventHandlers: {
        click(event, view) {
          const thread = event.target.closest?.("[data-thread]")?.dataset.thread;
          if (!thread) return false;
          view.dispatch({ effects: opened.of(panel(view, threadsView({ matches: (candidate) => candidate.id === thread }))) });
          return true;
        },
      },
    },
  );
  const asking = StateField.define({
    create: () => null,
    update: (value, transaction) => {
      if (!transaction.selection && !transaction.docChanged) return value;
      const selection = transaction.state.selection.main;
      if (selection.empty) return null;
      return {
        pos: selection.head,
        above: true,
        create: (view) => {
          const button = el("cds-button", { size: "sm", kind: "primary", class: "collab-ask" }, ["Comment"]);
          button.addEventListener("mousedown", (event) => event.preventDefault());
          button.addEventListener("click", () => {
            const { from, to } = view.state.selection.main;
            const target = { tag: "file", path, room: room.name, anchor: encoded(from, 0), head: encoded(to, -1), quote: view.state.sliceDoc(from, to).slice(0, 2000) };
            const compose = {
              label: "Comment on the selection",
              send: (text) => {
                comment(target, text);
                view.dispatch({ effects: opened.of(null) });
              },
            };
            view.dispatch({ effects: opened.of(panel(view, threadsView({ matches: () => false, quote: target.quote, compose }))) });
          });
          return { dom: el("div", { class: "cm-teaide-ask" }, [button]) };
        },
      };
    },
    provide: (field) => showTooltip.from(field),
  });
  const look = EditorView.theme({
    ".cm-teaide-comment": { cursor: "pointer" },
    ".cm-panels-bottom": { maxHeight: "45%", overflow: "auto", padding: "var(--cds-spacing-05, 1rem)", backgroundColor: "var(--cds-layer-02)" },
    ".cm-tooltip.cm-teaide-ask": { border: "none", backgroundColor: "transparent" },
  });
  return [marks, asking, panelled, look];
};

export const release = (editor) => {
  if (!editor.shared) return;
  const { room, stop, standing } = editor.shared;
  editor.shared = null;
  stop();
  if (standing === "bound") editor.view.dispatch({ effects: [editor.undo.reconfigure([history(), keymap.of(historyKeymap)]), opened.of(null)] });
  if (room !== null) leave(room);
};

export const show = (editor, path, text, version, language) => {
  release(editor);
  open(editor, path, text, language);
  if (!/^[0-9a-f]{64}$/.test(version)) return;
  const sharing = { room: null, standing: "waiting", stop: () => {} };
  let unbind = () => {};
  editor.shared = sharing;
  const waiting = admitted(() => {
    if (editor.shared !== sharing) return;
    const room = join(`file:${path}@${version}`);
    sharing.room = room;
    const bind = () => {
      if (editor.shared !== sharing || sharing.standing === "bound" || room.standing === "refused" || !room.provider.synced) return;
      sharing.standing = "bound";
      const view = editor.view;
      view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: room.text.toString() } });
      view.dispatch({
        effects: editor.undo.reconfigure([
          yCollab(room.text, room.awareness, { undoManager: new Y.UndoManager(room.text) }),
          keymap.of(yUndoManagerKeymap),
          commenting(room, path),
        ]),
      });
    };
    room.provider.on("sync", bind);
    unbind = () => room.provider.off("sync", bind);
    bind();
  });
  sharing.stop = () => {
    waiting();
    unbind();
  };
};
