import { EditorView, Decoration, ViewPlugin, WidgetType } from "@codemirror/view";
import { StateField, StateEffect } from "@codemirror/state";
import { highlightingFor } from "@codemirror/language";
import { tags } from "@lezer/highlight";
import { call } from "./tools.js";
import { offsetOf, placeOf } from "./editor.js";

const look = EditorView.theme({
  ".cm-teaide-hint": {
    padding: "0 var(--cds-spacing-02)",
    marginInline: "1px",
    borderRadius: "2px",
    backgroundColor: "var(--cds-layer-02)",
    color: "var(--cds-text-secondary)",
    fontFamily: "\"IBM Plex Sans\", sans-serif",
    fontSize: "11px",
    verticalAlign: "1px",
  },
  ".cm-teaide-occurrence-text, .cm-teaide-occurrence-read": { backgroundColor: "var(--cds-layer-selected-01)" },
  ".cm-teaide-occurrence-write": { backgroundColor: "var(--cds-layer-selected-hover-01)", outline: "1px solid var(--cds-border-strong-01)" },
  ".cm-teaide-sem-parameter": { fontStyle: "italic" },
  ".cm-teaide-sem-deprecated": { textDecoration: "line-through" },
});

const styled = {
  function: tags.function(tags.variableName),
  method: tags.function(tags.propertyName),
  class: tags.className,
  type: tags.typeName,
  interface: tags.typeName,
  enum: tags.typeName,
  struct: tags.typeName,
  typeParameter: tags.typeName,
  namespace: tags.namespace,
  property: tags.propertyName,
  member: tags.propertyName,
  enumMember: tags.constant(tags.name),
  decorator: tags.macroName,
  macro: tags.macroName,
};

const field = (effect) =>
  StateField.define({
    create: () => Decoration.none,
    update(value, transaction) {
      for (const found of transaction.effects) if (found.is(effect)) return found.value;
      return transaction.docChanged ? value.map(transaction.changes) : value;
    },
    provide: (self) => EditorView.decorations.from(self),
  });

const hinted = StateEffect.define();
const tokened = StateEffect.define();
const lit = StateEffect.define();
const hinting = StateEffect.define();

const hints = field(hinted);
const tokens = field(tokened);
const occurrences = field(lit);

const shownHints = StateField.define({
  create: () => "on",
  update(value, transaction) {
    for (const found of transaction.effects) if (found.is(hinting)) return found.value;
    return value;
  },
});

class Hint extends WidgetType {
  constructor(label, kind) {
    super();
    this.label = label;
    this.kind = kind;
  }
  eq(other) {
    return other.label === this.label && other.kind === this.kind;
  }
  toDOM() {
    const dom = document.createElement("span");
    dom.className = `cm-teaide-hint cm-teaide-hint-${this.kind}`;
    dom.textContent = this.label.trim();
    return dom;
  }
  ignoreEvent() {
    return false;
  }
}

const visible = (view, margin) => {
  const doc = view.state.doc;
  const { from, to } = view.viewport;
  return { fromLine: Math.max(1, doc.lineAt(from).number - margin), toLine: Math.min(doc.lines, doc.lineAt(to).number + margin) };
};

const ranged = (fetch, margin, delay) =>
  ViewPlugin.fromClass(
    class {
      constructor(view) {
        this.timer = 0;
        this.covered = null;
        this.schedule(view, 60);
      }
      schedule(view, wait) {
        clearTimeout(this.timer);
        this.timer = setTimeout(() => {
          const span = visible(view, margin);
          const doc = view.state.doc;
          this.covered = { ...span, doc };
          fetch(view, span, doc);
        }, wait);
      }
      update(update) {
        if (update.docChanged) return this.schedule(update.view, delay);
        if (!update.viewportChanged || this.covered === null) return;
        const span = visible(update.view, 0);
        if (span.fromLine < this.covered.fromLine || span.toLine > this.covered.toLine) this.schedule(update.view, 150);
      }
      destroy() {
        clearTimeout(this.timer);
      }
    },
  );

export const assist = (editor) => {
  const quietly = (promise) => promise.catch(() => null);
  const fetchHints = (view, span, doc) => {
    if (view.state.field(shownHints) !== "on") return;
    quietly(call("lsp", "lsp_inlay_hints", { path: editor.path, text: doc.toString(), ...span })).then((result) => {
      if (result === null || view.state.doc !== doc) return;
      const ranges = result.hints.map((hint) =>
        Decoration.widget({ widget: new Hint(hint.label, hint.kind), side: hint.kind === "parameter" ? -1 : 1 }).range(offsetOf(doc, hint.line, hint.column)),
      );
      view.dispatch({ effects: hinted.of(Decoration.set(ranges, true)) });
    });
  };
  const fetchTokens = (view, span, doc) =>
    quietly(call("lsp", "lsp_semantic_tokens", { path: editor.path, text: doc.toString(), ...span })).then((result) => {
      if (result === null || view.state.doc !== doc) return;
      const ranges = [];
      for (const token of result.tokens) {
        const tag = styled[token.type];
        const classes = [`cm-teaide-sem-${token.type}`];
        if (tag !== undefined) classes.push(highlightingFor(view.state, [tag]) ?? "");
        if (token.type === "parameter") classes.push("cm-teaide-sem-parameter");
        if (token.modifiers.includes("deprecated")) classes.push("cm-teaide-sem-deprecated");
        const from = offsetOf(doc, token.line, token.column);
        const to = offsetOf(doc, token.line, token.endColumn);
        if (to > from) ranges.push(Decoration.mark({ class: classes.join(" ").trim() }).range(from, to));
      }
      view.dispatch({ effects: tokened.of(Decoration.set(ranges, true)) });
    });
  const highlighter = ViewPlugin.fromClass(
    class {
      constructor() {
        this.timer = 0;
      }
      update(update) {
        if (!update.selectionSet && !update.docChanged) return;
        clearTimeout(this.timer);
        const view = update.view;
        this.timer = setTimeout(() => {
          const selection = view.state.selection.main;
          const doc = view.state.doc;
          const line = doc.lineAt(selection.head);
          const near = line.text.slice(Math.max(0, selection.head - line.from - 1), selection.head - line.from + 1);
          if (!selection.empty || !/[\w$]/.test(near)) {
            if (view.state.field(occurrences).size > 0) view.dispatch({ effects: lit.of(Decoration.none) });
            return;
          }
          quietly(call("lsp", "lsp_document_highlight", { path: editor.path, ...placeOf(doc, selection.head), text: doc.toString() })).then((result) => {
            if (result === null || view.state.doc !== doc || view.state.selection.main.head !== selection.head) return;
            const ranges = result.highlights
              .map((found) => ({ from: offsetOf(doc, found.line, found.column), to: offsetOf(doc, found.endLine, found.endColumn), kind: found.kind }))
              .filter((found) => found.to > found.from)
              .map((found) => Decoration.mark({ class: `cm-teaide-occurrence cm-teaide-occurrence-${found.kind}` }).range(found.from, found.to));
            view.dispatch({ effects: lit.of(Decoration.set(ranges, true)) });
          });
        }, 200);
      }
      destroy() {
        clearTimeout(this.timer);
      }
    },
  );
  editor.commands.inlayHints = () => {
    const view = editor.view;
    const next = view.state.field(shownHints) === "on" ? "off" : "on";
    view.dispatch({ effects: [hinting.of(next), hinted.of(Decoration.none)] });
    if (next === "on") fetchHints(view, visible(view, 60), view.state.doc);
    return true;
  };
  return [look, hints, tokens, occurrences, shownHints, ranged(fetchHints, 60, 500), ranged(fetchTokens, 100, 300), highlighter];
};
