import { MergeView, unifiedMergeView, getChunks, goToNextChunk, goToPreviousChunk } from "@codemirror/merge";
import { EditorView, Decoration, WidgetType, keymap, lineNumbers } from "@codemirror/view";
import { EditorState, StateField } from "@codemirror/state";
import { syntaxHighlighting } from "@codemirror/language";
import { carbon } from "./syntax.js";
import { call } from "./tools.js";
import { languageOf, named, rebuild, stored } from "./editor.js";

const look = EditorView.theme({
  "&.cm-merge-a .cm-changedLine, .cm-deletedChunk": { backgroundColor: "color-mix(in srgb, var(--cds-support-error) 18%, transparent)" },
  "&.cm-merge-b .cm-changedLine": { backgroundColor: "color-mix(in srgb, var(--cds-support-success) 18%, transparent)" },
  "&.cm-merge-a .cm-changedText, .cm-deletedChunk .cm-deletedText": { background: "color-mix(in srgb, var(--cds-support-error) 45%, transparent)" },
  "&.cm-merge-b .cm-changedText": { background: "color-mix(in srgb, var(--cds-support-success) 45%, transparent)" },
  ".cm-changeGutter": { inlineSize: "3px", paddingInlineStart: "0" },
  ".cm-changedLineGutter": { background: "var(--cds-support-success)" },
  "&.cm-merge-a .cm-changedLineGutter, .cm-deletedLineGutter": { background: "var(--cds-support-error)" },
  "&.cm-merge-b .cm-changedLineGutter": { background: "var(--cds-support-success)" },
  ".cm-collapsedLines": { background: "var(--cds-layer-02)", color: "var(--cds-text-secondary)", fontFamily: "\"IBM Plex Sans\", sans-serif", fontSize: "12px" },
  ".cm-teaide-chunk": { display: "flex", justifyContent: "end", gap: "var(--cds-spacing-02)", padding: "var(--cds-spacing-01) var(--cds-spacing-03)", fontFamily: "\"IBM Plex Sans\", sans-serif" },
});

// One column: an added line takes the review's 12 % tint and the gutter bar, whatever side the editor was before.
const inline = EditorView.theme({
  "&.cm-editor.cm-editor .cm-changedLine, &.cm-editor.cm-editor .cm-inlineChangedLine": { backgroundColor: "color-mix(in srgb, var(--cds-support-success) 12%, transparent)" },
  "&.cm-editor.cm-editor .cm-changedLineGutter": { background: "var(--cds-support-success)" },
});

const side = EditorView.theme(
  {
    "&": { backgroundColor: "var(--cds-layer-01)", color: "var(--cds-text-primary)", fontSize: "14px" },
    ".cm-content": { fontFamily: "\"IBM Plex Mono\", monospace", lineHeight: "20px" },
    ".cm-gutters": { backgroundColor: "var(--cds-layer-01)", color: "var(--cds-text-secondary)", border: "none" },
  },
  { dark: true },
);

const base = (against) => (against === "index" ? ["git_diff_staged", "after"] : ["git_diff", "before"]);

class Bar extends WidgetType {
  constructor(hunk, standing, act) {
    super();
    this.hunk = hunk;
    this.standing = standing;
    this.act = act;
  }
  eq(other) {
    return other.hunk.header === this.hunk.header && other.hunk.index === this.hunk.index && other.standing === this.standing;
  }
  toDOM() {
    const dom = document.createElement("div");
    dom.className = "cm-teaide-chunk";
    dom.dataset.hunk = String(this.hunk.index);
    const button = (label, kind, name, act) => {
      const pressed = document.createElement("cds-button");
      pressed.setAttribute("kind", kind);
      pressed.setAttribute("size", "sm");
      pressed.className = `cm-teaide-chunk-${name}`;
      pressed.textContent = label;
      pressed.addEventListener("click", () => act(this.hunk));
      return pressed;
    };
    const revert = button("Revert", "danger-ghost", "revert", this.act.revert);
    if (this.standing === "dirty") {
      revert.setAttribute("disabled", "");
      revert.title = "Save the file first";
    }
    dom.append(button("Stage", "ghost", "stage", this.act.stage), revert);
    return dom;
  }
  ignoreEvent() {
    return true;
  }
}

const bars = (editor, act) => {
  const drawn = (state) => {
    const found = getChunks(state);
    const hunks = editor.diff?.hunks ?? [];
    if (found === null || hunks.length === 0) return { chunks: found?.chunks ?? null, decorations: Decoration.none };
    const doc = state.doc;
    const standing = editor.baseline !== null && !doc.eq(editor.baseline) ? "dirty" : "clean";
    const ranges = [];
    for (const chunk of found.chunks) {
      const first = doc.lineAt(Math.min(chunk.fromB, doc.length)).number;
      const last = doc.lineAt(Math.min(Math.max(chunk.fromB, chunk.toB - 1), doc.length)).number;
      const hunk = hunks.find((candidate) => candidate.newStart <= last && first <= candidate.newStart + Math.max(candidate.newLines, 1) - 1);
      if (hunk === undefined) continue;
      ranges.push(Decoration.widget({ widget: new Bar(hunk, standing, act), block: true, side: -2 }).range(doc.line(first).from));
    }
    return { chunks: found.chunks, decorations: Decoration.set(ranges, true) };
  };
  const field = StateField.define({
    create: (state) => drawn(state),
    update: (value, transaction) => (transaction.docChanged || getChunks(transaction.state)?.chunks !== value.chunks ? drawn(transaction.state) : value),
    provide: (self) => EditorView.decorations.from(self, (value) => value.decorations),
  });
  const refresher = EditorView.updateListener.of((update) => {
    if (update.transactions.some((transaction) => transaction.effects.some((effect) => effect.is(stored)))) setTimeout(() => act.refresh(), 0);
  });
  return [field, refresher];
};

export const compare = (editor, host, against, layout) => {
  const emit = (name, detail) => host.dispatchEvent(new CustomEvent(name, { detail, bubbles: true }));
  const known = editor.diff;
  editor.diff = { against, layout, text: known?.against === against ? known.text : null, hunks: known?.hunks ?? [], round: (known?.round ?? 0) + 1 };
  const round = editor.diff.round;
  const act = {
    refresh: () => fetch(),
    stage: (hunk) => call("git", "git_stage_hunk", { path: editor.path, index: hunk.index, header: hunk.header }).then(() => fetch(), () => fetch()),
    revert: (hunk) =>
      call("git", "git_discard_hunk", { path: editor.path, index: hunk.index, header: hunk.header }).then(
        () => emit("editor-reload", editor.path),
        () => fetch(),
      ),
  };
  const extras = () => [look, bars(editor, act), keymap.of([{ key: "F7", run: goToNextChunk }, { key: "Shift-F7", run: goToPreviousChunk }])];
  const apply = () => {
    const shown = editor.diff;
    if (shown === null || shown.round !== round || shown.text === null) return;
    const whole = shown.text === "" || editor.view.state.doc.length === 0;
    const room = editor.parent.getBoundingClientRect().width;
    editor.narrow = room > 0 && room < 720;
    if (shown.layout === "split" && !whole && !editor.narrow) {
      editor.view.dispatch({ effects: editor.differ.reconfigure(extras()) });
      if (editor.merge === null)
        rebuild(editor, (config) => {
          const merge = new MergeView({
            a: {
              doc: shown.text,
              extensions: [lineNumbers(), side, look, syntaxHighlighting(carbon), languageOf(editor.path, ""), named(`${editor.path} before the change`), EditorState.readOnly.of(true), EditorView.editable.of(false)],
            },
            b: config,
            parent: editor.parent,
            root: editor.parent.getRootNode(),
            gutter: true,
            highlightChanges: true,
          });
          editor.merge = merge;
          return merge.b;
        });
      else {
        const side = editor.merge.a;
        if (side.state.doc.toString() !== shown.text) side.dispatch({ changes: { from: 0, to: side.state.doc.length, insert: shown.text } });
      }
    } else {
      if (editor.merge !== null) rebuild(editor, (config) => new EditorView({ parent: editor.parent, root: editor.parent.getRootNode(), state: EditorState.create(config) }));
      editor.view.dispatch({
        effects: editor.differ.reconfigure([
          unifiedMergeView({ original: shown.text, gutter: true, highlightChanges: !whole, syntaxHighlightDeletions: true, mergeControls: false }),
          inline,
          extras(),
        ]),
      });
    }
    emit("editor-compared", whole ? "unified" : shown.layout === "split" && editor.narrow ? "narrow" : shown.layout);
  };
  editor.refit = () => {
    const room = editor.parent.getBoundingClientRect().width;
    if (room > 0 && room < 720 !== editor.narrow) apply();
  };
  editor.fitting ??= new ResizeObserver(() => editor.refit?.());
  editor.fitting.observe(editor.parent);
  const fetch = () => {
    const [tool, side] = base(against);
    return Promise.all([call("git", tool, { path: editor.path }), call("git", "git_hunks", { path: editor.path }).catch(() => ({ hunks: [] }))]).then(
      ([pair, found]) => {
        if (editor.diff === null || editor.diff.round !== round) return;
        editor.diff = { ...editor.diff, text: pair[side] ?? "", hunks: found.hunks ?? [] };
        apply();
      },
      () => {
        if (editor.diff === null || editor.diff.round !== round) return;
        editor.diff = { ...editor.diff, text: "" };
        apply();
      },
    );
  };
  if (editor.diff.text === null) fetch();
  else apply();
};

export const uncompare = (editor) => {
  if (editor.diff === undefined || editor.diff === null) return;
  editor.diff = null;
  editor.refit = null;
  if (editor.merge !== null) rebuild(editor, (config) => new EditorView({ parent: editor.parent, root: editor.parent.getRootNode(), state: EditorState.create(config) }));
  editor.view.dispatch({ effects: editor.differ.reconfigure([]) });
};
