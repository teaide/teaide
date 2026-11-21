// Dragging an editor tab onto a tab strip: the page marks where it would land and allows the drop at frame rate, and
// tells the shell once, on the drop, with a `tab-drop` event on the strip ({before: the tab key it lands before, or
// null for the end}). Nothing reaches Elm while the pointer moves.

const strip = (node) => node?.closest?.("[data-tab-strip]") ?? null;
const tab = (node) => node?.closest?.("[data-tab-key]") ?? null;
let marked = null;

const mark = (target) => {
  if (marked === target) return;
  if (marked !== null) delete marked.dataset.dropBefore;
  marked = target;
  if (marked !== null) marked.dataset.dropBefore = "";
};

document.addEventListener("dragstart", (event) => {
  const dragged = tab(event.target);
  if (dragged === null || event.dataTransfer === null) return;
  event.dataTransfer.effectAllowed = "move";
  event.dataTransfer.setData("text/plain", dragged.dataset.tabKey);
});

document.addEventListener("dragover", (event) => {
  const over = strip(event.target);
  if (over === null) return;
  event.preventDefault();
  if (event.dataTransfer !== null) event.dataTransfer.dropEffect = "move";
  mark(tab(event.target) ?? over);
});

document.addEventListener("dragleave", (event) => {
  if (strip(event.relatedTarget) === null) mark(null);
});

document.addEventListener("dragend", () => mark(null));

document.addEventListener("drop", (event) => {
  const over = strip(event.target);
  if (over === null) return;
  event.preventDefault();
  const before = tab(event.target);
  mark(null);
  over.dispatchEvent(new CustomEvent("tab-drop", { detail: { before: before === null ? null : before.dataset.tabKey }, bubbles: true }));
});
