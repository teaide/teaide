import { EditorView, keymap, lineNumbers, highlightActiveLine, drawSelection } from "@codemirror/view";
import { EditorState, Compartment } from "@codemirror/state";
import { defaultKeymap, history, historyKeymap, indentWithTab } from "@codemirror/commands";
import { StreamLanguage, syntaxHighlighting } from "@codemirror/language";
import { oCaml } from "@codemirror/legacy-modes/mode/mllike";
import { elm } from "@codemirror/legacy-modes/mode/elm";
import { javascript } from "@codemirror/legacy-modes/mode/javascript";
import { oneDarkHighlightStyle } from "@codemirror/theme-one-dark";

const look = EditorView.theme(
  {
    "&": { height: "100%", backgroundColor: "var(--cds-layer-01)", color: "var(--cds-text-primary)", fontSize: "13px" },
    ".cm-content": { fontFamily: "\"IBM Plex Mono\", monospace", caretColor: "var(--cds-focus)" },
    ".cm-gutters": { backgroundColor: "var(--cds-layer-01)", color: "var(--cds-text-secondary)", border: "none" },
    ".cm-activeLine": { backgroundColor: "var(--cds-layer-hover-01)" },
    ".cm-scroller": { overflow: "auto" },
  },
  { dark: true },
);

const languages = [
  ["ocaml", /\.mli?$/, () => StreamLanguage.define(oCaml)],
  ["elm", /\.elm$/, () => StreamLanguage.define(elm)],
  ["javascript", /\.m?js$/, () => StreamLanguage.define(javascript)],
];

export const languageOf = (path, language) => {
  const found = languages.find(([name, pattern]) => name === language || (language === "" && pattern.test(path)));
  return found ? [found[2]()] : [];
};

export const create = (parent, onSave, onChange) => {
  const editable = new Compartment();
  const language = new Compartment();
  const undo = new Compartment();
  const view = new EditorView({
    parent,
    root: parent.getRootNode(),
    state: EditorState.create({
      doc: "",
      extensions: [
        lineNumbers(),
        undo.of([history(), keymap.of(historyKeymap)]),
        drawSelection(),
        highlightActiveLine(),
        syntaxHighlighting(oneDarkHighlightStyle),
        look,
        language.of([]),
        editable.of([EditorState.readOnly.of(true), EditorView.editable.of(false)]),
        keymap.of([{ key: "Mod-s", preventDefault: true, run: (v) => (onSave(v.state.doc.toString()), true) }, indentWithTab, ...defaultKeymap]),
        EditorView.updateListener.of((update) => {
          if (update.docChanged && update.transactions.some((t) => t.isUserEvent("input") || t.isUserEvent("delete") || t.isUserEvent("undo") || t.isUserEvent("redo"))) onChange(update.state.doc.toString());
        }),
      ],
    }),
  });
  return { view, editable, language, undo };
};

export const open = (editor, path, text, language) => {
  editor.view.dispatch({
    changes: { from: 0, to: editor.view.state.doc.length, insert: text },
    effects: editor.language.reconfigure(languageOf(path, language)),
  });
};

export const read = (editor) =>
  editor.view.dispatch({ effects: editor.editable.reconfigure([EditorState.readOnly.of(true), EditorView.editable.of(false)]) });

export const edit = (editor) => {
  editor.view.dispatch({ effects: editor.editable.reconfigure([]) });
  setTimeout(() => editor.view.focus(), 0);
};

export const destroy = (editor) => editor.view.destroy();
