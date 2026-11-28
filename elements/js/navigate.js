// Code navigation in a review's diff: the language server reads the change's own text (lsp tools with reading: review,
// so an editor holding the file keeps it), hovering a name shows its type and documentation, ⌘- or Ctrl-click goes to
// its definition (the shell opens the code panel there), ⌥-click peeks the definition in place, and ⇧⌥-click lists
// the references in the same peek. The view is read-only, so everything starts from the pointer.
import { hoverTooltip, EditorView } from "@codemirror/view";
import { call } from "./tools.js";
import { offsetOf, placeOf } from "./editor.js";
import { rendered } from "./lsp.js";
import { assist as peeking } from "./peek.js";

const look = EditorView.theme({
  ".cm-tooltip-hover": { maxInlineSize: "40rem", maxBlockSize: "20rem", overflow: "auto", padding: "var(--cds-spacing-03) var(--cds-spacing-04)" },
  "&.cm-teaide-pointing .cm-content": { cursor: "pointer" },
});

export const navigation = (host, path, view) => {
  const emit = (name, detail) => host.dispatchEvent(new CustomEvent(name, { detail, bubbles: true }));
  const editor = { path, view };
  const ask = (tool, position) =>
    call("lsp", tool, { path, ...placeOf(view.state.doc, position), text: view.state.doc.toString(), reading: "review" }).catch(() => null);
  const hover = hoverTooltip(
    async (shown, position) => {
      const doc = shown.state.doc;
      const result = await ask("lsp_hover", position);
      if (result === null || !result.contents || shown.state.doc !== doc) return null;
      const range = result.range;
      return {
        pos: range ? offsetOf(doc, range.line, range.column) : position,
        end: range ? offsetOf(doc, range.endLine, range.endColumn) : position,
        above: true,
        create: () => ({ dom: rendered(shown, result.contents) }),
      };
    },
    { hoverTime: 250 },
  );
  const definition = (position) =>
    ask("lsp_definition", position).then((result) => {
      const target = result?.locations?.[0];
      if (target !== undefined) emit("editor-open", { path: target.path, line: target.line, column: target.column, from: "review" });
    });
  const peeked = (tool, title) => (position) =>
    ask(tool, position).then((result) => {
      const found = result?.locations ?? [];
      if (found.length === 0) return;
      view.dispatch({ selection: { anchor: position } });
      editor.peek(title, found);
    });
  const peek = peeked("lsp_definition", "Definition");
  const references = peeked("lsp_references", "References");
  const pointing = (event) => view.dom.classList.toggle("cm-teaide-pointing", event.metaKey || event.ctrlKey || event.altKey);
  return [
    look,
    hover,
    peeking(editor, host),
    EditorView.domEventHandlers({
      mousemove: (event) => (pointing(event), false),
      mouseleave: () => (view.dom.classList.remove("cm-teaide-pointing"), false),
      mousedown(event, shown) {
        if (event.button !== 0 || !(event.metaKey || event.ctrlKey || event.altKey)) return false;
        const position = shown.posAtCoords({ x: event.clientX, y: event.clientY });
        if (position === null) return false;
        event.preventDefault();
        if (event.altKey && event.shiftKey) references(position);
        else if (event.altKey) peek(position);
        else definition(position);
        return true;
      },
    }),
  ];
};
