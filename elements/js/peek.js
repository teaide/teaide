import { EditorView, Decoration, WidgetType, keymap, lineNumbers } from "@codemirror/view";
import { EditorState, StateField, StateEffect, Prec } from "@codemirror/state";
import { syntaxHighlighting } from "@codemirror/language";
import { oneDarkHighlightStyle } from "@codemirror/theme-one-dark";
import { call } from "./tools.js";
import { languageOf, offsetOf } from "./editor.js";

const peeked = StateEffect.define();

const look = EditorView.theme({
  ".cm-teaide-peek": {
    margin: "var(--cds-spacing-02) 0",
    backgroundColor: "var(--cds-layer-02)",
    borderBlock: "2px solid var(--cds-border-interactive)",
    fontFamily: "\"IBM Plex Sans\", sans-serif",
  },
  ".cm-teaide-peek-bar": { display: "flex", alignItems: "center", gap: "var(--cds-spacing-03)", padding: "var(--cds-spacing-02) var(--cds-spacing-04)" },
  ".cm-teaide-peek-title": { flex: "1", fontSize: "12px", color: "var(--cds-text-secondary)", fontFamily: "\"IBM Plex Mono\", monospace" },
  ".cm-teaide-peek-body": { display: "flex", blockSize: "14rem", borderBlockStart: "1px solid var(--cds-border-subtle-01)" },
  ".cm-teaide-peek-code": { flex: "1", minInlineSize: "0" },
  ".cm-teaide-peek-code .cm-editor": { blockSize: "100%" },
  ".cm-teaide-peek-list": { flex: "none", inlineSize: "18rem", overflow: "auto", borderInlineStart: "1px solid var(--cds-border-subtle-01)" },
  ".cm-teaide-peek-target": { backgroundColor: "var(--cds-highlight)" },
});

const inner = EditorView.theme(
  {
    "&": { backgroundColor: "var(--cds-layer-01)", color: "var(--cds-text-primary)", fontSize: "13px" },
    ".cm-content": { fontFamily: "\"IBM Plex Mono\", monospace" },
    ".cm-gutters": { backgroundColor: "var(--cds-layer-01)", color: "var(--cds-text-secondary)", border: "none" },
    ".cm-scroller": { overflow: "auto" },
  },
  { dark: true },
);

class Peek extends WidgetType {
  constructor(value, act) {
    super();
    this.value = value;
    this.act = act;
  }
  eq(other) {
    return other.value.locations === this.value.locations && other.value.index === this.value.index && other.value.title === this.value.title;
  }
  toDOM() {
    const { title, locations, index } = this.value;
    const target = locations[index];
    const dom = document.createElement("div");
    dom.className = "cm-teaide-peek";
    const bar = document.createElement("div");
    bar.className = "cm-teaide-peek-bar";
    const heading = document.createElement("span");
    heading.className = "cm-teaide-peek-title";
    heading.textContent = `${title} · ${target.path}:${target.line}${locations.length > 1 ? ` · ${index + 1} of ${locations.length}` : ""}`;
    const button = (label, name, act) => {
      const pressed = document.createElement("cds-button");
      pressed.setAttribute("kind", "ghost");
      pressed.setAttribute("size", "sm");
      pressed.className = `cm-teaide-peek-${name}`;
      pressed.textContent = label;
      pressed.addEventListener("click", act);
      return pressed;
    };
    bar.append(heading, button("Open", "open", () => this.act.open(target)), button("Close", "close", () => this.act.close()));
    const body = document.createElement("div");
    body.className = "cm-teaide-peek-body";
    const code = document.createElement("div");
    code.className = "cm-teaide-peek-code";
    body.append(code);
    if (locations.length > 1) {
      const list = document.createElement("cds-contained-list");
      list.className = "cm-teaide-peek-list";
      list.setAttribute("size", "sm");
      list.setAttribute("label", `${locations.length} places`);
      locations.forEach((location, at) => {
        const item = document.createElement("cds-contained-list-item");
        item.setAttribute("clickable", "");
        if (at === index) item.setAttribute("selected", "");
        item.textContent = `${location.path}:${location.line}  ${location.text.trim()}`;
        item.addEventListener("click", () => this.act.pick(at));
        list.append(item);
      });
      body.append(list);
    }
    dom.append(bar, body);
    this.act.preview(target).then((text) => {
      if (dom.gone === true) return;
      const state = EditorState.create({
        doc: text,
        extensions: [lineNumbers(), inner, syntaxHighlighting(oneDarkHighlightStyle), languageOf(target.path, ""), EditorState.readOnly.of(true), EditorView.editable.of(false)],
      });
      const view = new EditorView({ state, parent: code });
      const line = state.doc.line(Math.min(Math.max(1, target.line), state.doc.lines));
      view.dispatch({
        effects: [EditorView.scrollIntoView(offsetOf(state.doc, target.line, target.column), { y: "center" }), StateEffect.appendConfig.of(EditorView.decorations.of(Decoration.set([Decoration.line({ class: "cm-teaide-peek-target" }).range(line.from)])))],
      });
      dom.peekView = view;
    });
    return dom;
  }
  destroy(dom) {
    dom.gone = true;
    dom.peekView?.destroy();
  }
  ignoreEvent() {
    return true;
  }
}

export const assist = (editor, host) => {
  const emit = (name, detail) => host.dispatchEvent(new CustomEvent(name, { detail, bubbles: true }));
  const act = {
    close: () => {
      editor.view.dispatch({ effects: peeked.of(null) });
      editor.view.focus();
    },
    open: (target) => {
      editor.view.dispatch({ effects: peeked.of(null) });
      emit("editor-open", { path: target.path, line: target.line, column: target.column });
    },
    pick: (index) => {
      const value = editor.view.state.field(peek);
      if (value !== null) editor.view.dispatch({ effects: peeked.of({ ...value, index }) });
    },
    preview: (target) =>
      target.path === editor.path
        ? Promise.resolve(editor.view.state.doc.toString())
        : call("workspace", "read_file", { path: target.path }).then(
            (result) => result.text,
            () => `${"\n".repeat(Math.max(0, target.line - 1))}${target.text}`,
          ),
  };
  const peek = StateField.define({
    create: () => null,
    update(value, transaction) {
      for (const effect of transaction.effects) if (effect.is(peeked)) return effect.value;
      return value !== null && transaction.docChanged ? { ...value, at: transaction.changes.mapPos(value.at) } : value;
    },
    provide: (self) =>
      EditorView.decorations.from(self, (value) =>
        value === null ? Decoration.none : Decoration.set([Decoration.widget({ widget: new Peek(value, act), block: true, side: 1 }).range(value.at)]),
      ),
  });
  editor.peek = (title, locations) => {
    const view = editor.view;
    if (locations.length === 0) return;
    const at = view.state.doc.lineAt(view.state.selection.main.head).to;
    view.dispatch({ effects: peeked.of({ title, locations, index: 0, at }) });
  };
  return [look, peek, Prec.high(keymap.of([{ key: "Escape", run: (view) => (view.state.field(peek) === null ? false : (act.close(), true)) }]))];
};
