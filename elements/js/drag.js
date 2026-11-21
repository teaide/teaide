// Dragging in the workbench, with nothing reaching Elm while the pointer moves. An editor tab onto a tab strip: the
// page marks where it would land and allows the drop at frame rate, and tells the shell once, on the drop, with a
// `tab-drop` event on the strip ({before: the tab key it lands before, or null for the end}). A view, by its header or
// its tab, onto a stack's header or tab strip, or onto a dock's edge zone: the zones show while it moves, and the drop
// tells the shell once with a `view-drop` event ({view, stack: the stack's key or the dock's name}).

const strip = (node) => node?.closest?.("[data-tab-strip]") ?? null;
const tab = (node) => node?.closest?.("[data-tab-key]") ?? null;
const viewOf = (node) => node?.closest?.("[data-view-drag]") ?? null;
const landing = (node) => node?.closest?.("[data-view-drop]") ?? null;
let marked = null;
let target = null;
let dragging = null;

const mark = (found) => {
  if (marked === found) return;
  if (marked !== null) delete marked.dataset.dropBefore;
  marked = found;
  if (marked !== null) marked.dataset.dropBefore = "";
};

const aim = (found) => {
  if (target === found) return;
  if (target !== null) delete target.dataset.dropTarget;
  target = found;
  if (target !== null) target.dataset.dropTarget = "";
};

const finish = () => {
  mark(null);
  aim(null);
  dragging = null;
  delete document.documentElement.dataset.dragging;
};

document.addEventListener("dragstart", (event) => {
  if (event.dataTransfer === null) return;
  const dragged = tab(event.target);
  if (dragged !== null) {
    dragging = { tab: dragged.dataset.tabKey };
    event.dataTransfer.effectAllowed = "move";
    event.dataTransfer.setData("text/plain", dragged.dataset.tabKey);
    return;
  }
  const view = viewOf(event.target);
  if (view === null) return;
  dragging = { view: view.dataset.viewDrag };
  event.dataTransfer.effectAllowed = "move";
  event.dataTransfer.setData("text/plain", view.dataset.viewDrag);
  requestAnimationFrame(() => {
    if (dragging?.view) document.documentElement.dataset.dragging = "view";
  });
});

document.addEventListener("dragover", (event) => {
  if (dragging?.view) {
    const over = landing(event.target);
    aim(over);
    if (over === null) return;
    event.preventDefault();
    if (event.dataTransfer !== null) event.dataTransfer.dropEffect = "move";
    return;
  }
  const over = strip(event.target);
  if (over === null || dragging === null) return;
  event.preventDefault();
  if (event.dataTransfer !== null) event.dataTransfer.dropEffect = "move";
  mark(tab(event.target) ?? over);
});

document.addEventListener("dragleave", (event) => {
  if (dragging?.view) {
    if (landing(event.relatedTarget) === null) aim(null);
    return;
  }
  if (strip(event.relatedTarget) === null) mark(null);
});

document.addEventListener("dragend", finish);

document.addEventListener("drop", (event) => {
  if (dragging?.view) {
    const over = landing(event.target);
    const view = dragging.view;
    finish();
    if (over === null) return;
    event.preventDefault();
    over.dispatchEvent(new CustomEvent("view-drop", { detail: { view, stack: over.dataset.viewDrop }, bubbles: true }));
    return;
  }
  const over = strip(event.target);
  if (over === null) return;
  event.preventDefault();
  const before = tab(event.target);
  finish();
  over.dispatchEvent(new CustomEvent("tab-drop", { detail: { before: before === null ? null : before.dataset.tabKey }, bubbles: true }));
});
