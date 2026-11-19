import { EditorView, ViewPlugin } from "@codemirror/view";
import { syntaxTree } from "@codemirror/language";
import { highlightTree } from "@lezer/highlight";
import { oneDarkHighlightStyle } from "@codemirror/theme-one-dark";

const most = 5;
const reach = 2000;

const look = EditorView.theme({
  ".cm-teaide-sticky": {
    position: "absolute",
    insetInlineStart: "0",
    maxInlineSize: "100%",
    zIndex: "3",
    backgroundColor: "var(--cds-layer-01)",
    borderBlockEnd: "1px solid var(--cds-border-subtle-01)",
    boxShadow: "0 2px 4px color-mix(in srgb, var(--cds-background) 60%, transparent)",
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
  highlightTree(syntaxTree(view.state), oneDarkHighlightStyle, (from, to, classes) => {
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
        view.dom.append(this.dom);
        this.scrolled = () => this.schedule();
        view.scrollDOM.addEventListener("scroll", this.scrolled, { passive: true });
        this.schedule();
      }
      schedule() {
        this.view.requestMeasure({
          key: this,
          read: (view) => {
            const scroller = view.scrollDOM;
            if (scroller.scrollHeight <= scroller.clientHeight || view.state.doc.length === 0 || view.dom.querySelector(".cm-teaide-peek") !== null) return null;
            const height = view.defaultLineHeight;
            const top = scroller.scrollTop;
            const doc = view.state.doc;
            const lineAt = (offset) => doc.lineAt(view.lineBlockAtHeight(offset).from).number;
            let found = headers(doc, lineAt(top));
            for (let round = 0; round < 2; round += 1) found = headers(doc, lineAt(top + found.length * height));
            const gutter = view.dom.querySelector(".cm-gutters");
            return {
              lines: found.filter((number) => view.lineBlockAt(doc.line(number).from).top < top + found.indexOf(number) * height + 1),
              height,
              offset: scroller.offsetTop,
              gutter: gutter ? gutter.getBoundingClientRect().width : 0,
              width: scroller.clientWidth,
            };
          },
          write: (measured, view) => {
            const key = measured === null ? "" : `${measured.lines.join(",")}|${measured.gutter}|${measured.width}|${measured.offset}`;
            if (key === this.shown && (measured === null || this.doc === view.state.doc)) return;
            this.shown = key;
            this.doc = view.state.doc;
            if (measured === null || measured.lines.length === 0) {
              this.dom.hidden = true;
              this.dom.replaceChildren();
              return;
            }
            this.dom.hidden = false;
            this.dom.style.insetBlockStart = `${measured.offset}px`;
            this.dom.style.inlineSize = `${measured.width}px`;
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
