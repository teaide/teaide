import { MergeView, unifiedMergeView } from "@codemirror/merge";
import { EditorView, lineNumbers } from "@codemirror/view";
import { EditorState, Compartment } from "@codemirror/state";
import { syntaxHighlighting } from "@codemirror/language";
import { languageOf, named, title } from "./editor.js";
import { carbon } from "./syntax.js";
import { navigation } from "./navigate.js";

const look = EditorView.theme(
  {
    "&": { backgroundColor: "var(--cds-layer-01)", color: "var(--cds-text-primary)", fontSize: "14px" },
    ".cm-content": { fontFamily: "\"IBM Plex Mono\", monospace", lineHeight: "20px" },
    ".cm-gutters": { backgroundColor: "var(--cds-layer-01)", color: "var(--cds-text-secondary)", border: "none" },
    "&.cm-merge-a .cm-changedLine, .cm-deletedChunk": { backgroundColor: "color-mix(in srgb, var(--cds-support-error) 22%, transparent)" },
    "&.cm-merge-b .cm-changedLine": { backgroundColor: "color-mix(in srgb, var(--cds-support-success) 22%, transparent)" },
    "&.cm-merge-a .cm-changedText, .cm-deletedChunk .cm-deletedText": { background: "color-mix(in srgb, var(--cds-support-error) var(--x-word-tint, 55%), transparent)" },
    "&.cm-merge-b .cm-changedText": { background: "color-mix(in srgb, var(--cds-support-success) var(--x-word-tint, 55%), transparent)" },
    ".cm-collapsedLines": { background: "var(--cds-background)", color: "var(--cds-text-secondary)" },
  },
  { dark: true },
);

// The review's unified layout: code-02 type, Carbon's syntax tokens, 12 % tints for changed lines and 34 % for the
// changed words, as in the visual research 2.12 and 2.24.
const review = EditorView.theme(
  {
    "&": { backgroundColor: "var(--cds-layer-01)", color: "var(--cds-text-primary)", fontSize: "14px" },
    ".cm-content": { fontFamily: "\"IBM Plex Mono\", monospace", lineHeight: "20px" },
    ".cm-gutters": { backgroundColor: "var(--cds-layer-01)", color: "var(--cds-text-helper)", border: "none" },
    ".cm-changedLine, .cm-inlineChangedLine": { backgroundColor: "color-mix(in srgb, var(--cds-support-success) 12%, transparent)" },
    ".cm-changedText, .cm-insertedLine .cm-changedText": { background: "color-mix(in srgb, var(--cds-support-success) var(--x-word-tint, 34%), transparent)", backgroundImage: "none", textDecoration: "none" },
    ".cm-deletedChunk": { backgroundColor: "color-mix(in srgb, var(--cds-support-error) 12%, transparent)" },
    ".cm-deletedChunk .cm-deletedText, .cm-deletedChunk del": { background: "color-mix(in srgb, var(--cds-support-error) var(--x-word-tint, 34%), transparent)", textDecoration: "none" },
    ".cm-changeGutter": { inlineSize: "3px", paddingInlineStart: "0" },
    ".cm-changedLineGutter": { background: "var(--cds-support-success)" },
    ".cm-deletedLineGutter": { background: "var(--cds-support-error)" },
    ".cm-collapsedLines": { background: "var(--cds-layer-02)", color: "var(--cds-text-secondary)", fontFamily: "\"IBM Plex Mono\", monospace", fontSize: "12px" },
  },
  { dark: true },
);

const side = (language, navigating, label) => ({
  doc: "",
  extensions: [lineNumbers(), look, syntaxHighlighting(carbon), language.of([]), navigating.of([]), label.of(named("Diff")), EditorState.readOnly.of(true), EditorView.editable.of(false)],
});

export const create = (parent, layout) => {
  if (layout === "unified") {
    const language = new Compartment();
    const original = new Compartment();
    const navigating = new Compartment();
    const label = new Compartment();
    title(parent, "Diff");
    const view = new EditorView({
      parent,
      root: parent.getRootNode(),
      state: EditorState.create({
        doc: "",
        extensions: [lineNumbers(), review, syntaxHighlighting(carbon), language.of([]), original.of([]), navigating.of([]), label.of(named("Diff")), EditorState.readOnly.of(true), EditorView.editable.of(false)],
      }),
    });
    return { kind: "unified", host: parent, view, language, original, navigating, label, path: null };
  }
  const before = new Compartment();
  const after = new Compartment();
  const navigating = new Compartment();
  const labels = { before: new Compartment(), after: new Compartment() };
  title(parent, "Diff");
  const merge = new MergeView({ a: side(before, new Compartment(), labels.before), b: side(after, navigating, labels.after), parent, root: parent.getRootNode(), collapseUnchanged: folded });
  return { kind: "split", host: parent, merge, before, after, navigating, labels, path: null };
};

const navigable = (view, editor, path) => {
  if (view.path === path) return [];
  view.path = path;
  return [view.navigating.reconfigure(path === "" ? [] : navigation(view.host, path, editor))];
};

const replaceDoc = (editor, text) => {
  if (editor.state.doc.toString() === text) return false;
  editor.dispatch({ changes: { from: 0, to: editor.state.doc.length, insert: text } });
  return true;
};

const folded = { margin: 2, minSize: 4 };

export const show = (view, path, language, before, after) => {
  const highlight = languageOf(path, language);
  const shown = path === "" ? "the file" : path;
  title(view.host, `Diff: ${shown}`);
  if (view.kind === "unified") {
    replaceDoc(view.view, after);
    view.view.dispatch({
      effects: [
        view.language.reconfigure(highlight),
        view.label.reconfigure(named(`Changes to ${shown}`)),
        view.original.reconfigure(
          unifiedMergeView({ original: before, gutter: true, highlightChanges: before !== "", syntaxHighlightDeletions: true, mergeControls: false, collapseUnchanged: { margin: 3, minSize: 6 } }),
        ),
        ...navigable(view, view.view, path),
      ],
    });
    return;
  }
  view.merge.a.dispatch({ effects: [view.before.reconfigure(highlight), view.labels.before.reconfigure(named(`${shown} before the change`))] });
  view.merge.b.dispatch({ effects: [view.after.reconfigure(highlight), view.labels.after.reconfigure(named(`${shown} after the change`)), ...navigable(view, view.merge.b, path)] });
  const replaced = [replaceDoc(view.merge.a, before), replaceDoc(view.merge.b, after)];
  if (replaced.some(Boolean)) {
    view.merge.reconfigure({ collapseUnchanged: undefined });
    view.merge.reconfigure({ collapseUnchanged: folded });
  }
};

export const destroy = (view) => (view.kind === "unified" ? view.view.destroy() : view.merge.destroy());
