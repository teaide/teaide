import { EditorView } from "@codemirror/view";

// Touch has no hover: a long press on a symbol in an editor with language features peeks its definition inline, as
// ⌘/Ctrl + hover and ⌥F12 do with a mouse and a keyboard.
const held = 500;
const slack = 10;
let pressing = null;

const cancel = () => {
  if (pressing !== null) clearTimeout(pressing.timer);
  pressing = null;
};

document.addEventListener(
  "pointerdown",
  (event) => {
    if (event.pointerType !== "touch") return;
    const content = event.target.closest?.(".cm-content");
    const host = content?.closest("x-editor");
    if (!content || !host) return;
    cancel();
    const at = { x: event.clientX, y: event.clientY };
    pressing = {
      at,
      timer: setTimeout(() => {
        pressing = null;
        const view = EditorView.findFromDOM(content.closest(".cm-editor"));
        const position = view?.posAtCoords(at);
        if (view === null || position === null || position === undefined) return;
        view.dispatch({ selection: { anchor: position } });
        host.command = { stamp: Date.now(), name: "peekDefinition" };
      }, held),
    };
  },
  { passive: true },
);
document.addEventListener("pointermove", (event) => {
  if (pressing !== null && Math.hypot(event.clientX - pressing.at.x, event.clientY - pressing.at.y) > slack) cancel();
});
for (const name of ["pointerup", "pointercancel"]) document.addEventListener(name, cancel);
