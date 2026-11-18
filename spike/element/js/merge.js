import { MergeView } from "@codemirror/merge";
import { EditorView, lineNumbers } from "@codemirror/view";
import { EditorState } from "@codemirror/state";

const readOnly = [lineNumbers(), EditorState.readOnly.of(true), EditorView.editable.of(false)];

const acceptButton = () => {
  const button = document.createElement("button");
  button.textContent = "принять";
  button.className = "x-diff-accept";
  return button;
};

export const create = (parent, onAccept) => {
  const view = new MergeView({
    a: { doc: "", extensions: readOnly },
    b: { doc: "", extensions: readOnly },
    parent,
    revertControls: "a-to-b",
    renderRevertControl: acceptButton,
    collapseUnchanged: { margin: 2, minSize: 4 },
  });
  view.dom.addEventListener(
    "mousedown",
    (event) => {
      const button = event.target.closest("[data-chunk]");
      if (button === null) return;
      event.preventDefault();
      event.stopPropagation();
      onAccept(Number(button.dataset.chunk));
    },
    true,
  );
  return view;
};

const replaceDoc = (editor, text) => {
  if (editor.state.doc.toString() === text) return;
  editor.dispatch({ changes: { from: 0, to: editor.state.doc.length, insert: text } });
};

export const show = (view, before, after) => {
  replaceDoc(view.a, before);
  replaceDoc(view.b, after);
};

export const destroy = (view) => view.destroy();
