import { EditorView, ViewPlugin } from "@codemirror/view";
import { syntaxTree } from "@codemirror/language";
import { highlightTree } from "@lezer/highlight";
import { carbon } from "./syntax.js";

const most = 5;
const reach = 2000;

const look = EditorView.theme({
  ".cm-teaide-sticky": {
    flex: "none",
    overflow: "hidden",
    backgroundColor: "var(--x-editor-ground, var(--cds-layer-01))",
    borderBlockEnd: "1px solid var(--cds-border-subtle-01)",
    fontFamily: "\"IBM Plex Mono\", monospace",
    cursor: "pointer",
  },
  ".cm-teaide-sticky-line": { display: "flex", whiteSpace: "pre", overflow: "hidden" },
  ".cm-teaide-sticky-line:hover": { backgroundColor: "var(--cds-layer-hover-01)" },
  ".cm-teaide-sticky-number": { flex: "none", boxSizing: "border-box", textAlign: "end", color: "var(--cds-text-secondary)", paddingInlineEnd: "var(--cds-spacing-03)" },
  ".cm-teaide-sticky-text": { paddingInlineStart: "6px" },
});

const indentOf = (text) => {
  let width = 0;
  for (const character of text) {
    if (character === " ") width += 1;
    else if (character === "\t") width += 4 - (width % 4);
    else return width;
  }
  return -1;
};

const headers = (doc, top) => {
  let line = top;
  let indent = indentOf(doc.line(line).text);
  while (indent < 0 && line < doc.lines) {
    line += 1;
    indent = indentOf(doc.line(line).text);
  }
  const found = [];
  for (let at = top - 1; at >= Math.max(1, top - reach) && indent > 0; at -= 1) {
    const width = indentOf(doc.line(at).text);
    if (width < 0 || width >= indent) continue;
    found.unshift(at);
    indent = width;
  }
  return found.slice(-most);
};

const painted = (view, number) => {
  const line = view.state.doc.line(number);
  const text = document.createElement("span");
  text.className = "cm-teaide-sticky-text";
  let at = line.from;
  const piece = (to, classes) => {
    if (to <= at) return;
    const span = document.createElement("span");
    span.textContent = view.state.sliceDoc(at, to);
    if (classes) span.className = classes;
    text.append(span);
    at = to;
  };
  highlightTree(syntaxTree(view.state), carbon, (from, to, classes) => {
    piece(Math.max(from, line.from), "");
    piece(Math.min(to, line.to), classes);
  }, line.from, line.to);
  piece(line.to, "");
  return text;
};

export const sticky = () => [
  look,
  ViewPlugin.fromClass(
    class {
      constructor(view) {
        this.view = view;
        this.shown = "";
        this.dom = document.createElement("div");
        this.dom.className = "cm-teaide-sticky";
        this.dom.hidden = true;
        this.dom.addEventListener("mousedown", (event) => {
          const row = event.target.closest?.("[data-line]");
          if (!row) return;
          event.preventDefault();
          const position = view.state.doc.line(Number(row.dataset.line)).from;
          view.dispatch({ selection: { anchor: position }, effects: EditorView.scrollIntoView(position, { y: "start" }) });
          view.focus();
        });
        view.dom.insertBefore(this.dom, view.scrollDOM);
        this.scrolled = () => this.schedule();
        view.scrollDOM.addEventListener("scroll", this.scrolled, { passive: true });
        this.schedule();
      }
      schedule() {
        this.view.requestMeasure({
          key: this,
          read: (view) => {
            const scroller = view.scrollDOM;
            if (scroller.scrollTop <= 0 || view.state.doc.length === 0 || view.dom.querySelector(".cm-teaide-peek") !== null) return null;
            const doc = view.state.doc;
            const top = doc.lineAt(view.lineBlockAtHeight(scroller.getBoundingClientRect().top - view.documentTop).from).number;
            const gutter = view.dom.querySelector(".cm-gutters");
            return { lines: headers(doc, top), height: view.defaultLineHeight, gutter: gutter ? gutter.getBoundingClientRect().width : 0 };
          },
          write: (measured, view) => {
            const key = measured === null ? "" : `${measured.lines.join(",")}|${measured.gutter}|${measured.height}`;
            if (key === this.shown && (measured === null || this.doc === view.state.doc)) return;
            this.shown = key;
            this.doc = view.state.doc;
            if (measured === null || measured.lines.length === 0) {
              this.dom.hidden = true;
              this.dom.replaceChildren();
              return;
            }
            this.dom.hidden = false;
            this.dom.replaceChildren(
              ...measured.lines.map((number) => {
                const row = document.createElement("div");
                row.className = "cm-teaide-sticky-line";
                row.dataset.line = String(number);
                row.style.blockSize = `${measured.height}px`;
                row.style.lineHeight = `${measured.height}px`;
                const label = document.createElement("span");
                label.className = "cm-teaide-sticky-number";
                label.style.inlineSize = `${measured.gutter}px`;
                label.textContent = String(number);
                row.append(label, painted(view, number));
                return row;
              }),
            );
          },
        });
      }
      update(update) {
        if (update.docChanged || update.geometryChanged || update.viewportChanged) this.schedule();
      }
      destroy() {
        this.view.scrollDOM.removeEventListener("scroll", this.scrolled);
        this.dom.remove();
      }
    },
  ),
];
