import { MergeView } from "@codemirror/merge";
import { EditorView, lineNumbers } from "@codemirror/view";
import { EditorState, Compartment } from "@codemirror/state";
import { syntaxHighlighting } from "@codemirror/language";
import { oneDarkHighlightStyle } from "@codemirror/theme-one-dark";
import { languageOf } from "./editor.js";

const look = EditorView.theme(
  {
    "&": { backgroundColor: "var(--cds-layer-01)", color: "var(--cds-text-primary)", fontSize: "13px" },
    ".cm-content": { fontFamily: "\"IBM Plex Mono\", monospace" },
    ".cm-gutters": { backgroundColor: "var(--cds-layer-01)", color: "var(--cds-text-secondary)", border: "none" },
    "&.cm-merge-a .cm-changedLine, .cm-deletedChunk": { backgroundColor: "color-mix(in srgb, var(--cds-support-error) 22%, transparent)" },
    "&.cm-merge-b .cm-changedLine": { backgroundColor: "color-mix(in srgb, var(--cds-support-success) 22%, transparent)" },
    "&.cm-merge-a .cm-changedText, .cm-deletedChunk .cm-deletedText": { background: "color-mix(in srgb, var(--cds-support-error) 55%, transparent)" },
    "&.cm-merge-b .cm-changedText": { background: "color-mix(in srgb, var(--cds-support-success) 55%, transparent)" },
    ".cm-collapsedLines": { background: "var(--cds-background)", color: "var(--cds-text-secondary)" },
  },
  { dark: true },
);

const side = (language) => ({
  doc: "",
  extensions: [lineNumbers(), look, syntaxHighlighting(oneDarkHighlightStyle), language.of([]), EditorState.readOnly.of(true), EditorView.editable.of(false)],
});

export const create = (parent) => {
  const before = new Compartment();
  const after = new Compartment();
  const merge = new MergeView({ a: side(before), b: side(after), parent, root: parent.getRootNode(), collapseUnchanged: { margin: 2, minSize: 4 } });
  return { merge, before, after };
};

const replaceDoc = (editor, text) => {
  if (editor.state.doc.toString() === text) return;
  editor.dispatch({ changes: { from: 0, to: editor.state.doc.length, insert: text } });
};

export const show = (view, path, language, before, after) => {
  const highlight = languageOf(path, language);
  view.merge.a.dispatch({ effects: view.before.reconfigure(highlight) });
  view.merge.b.dispatch({ effects: view.after.reconfigure(highlight) });
  replaceDoc(view.merge.a, before);
  replaceDoc(view.merge.b, after);
};

export const destroy = (view) => view.merge.destroy();
