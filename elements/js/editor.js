import {
  EditorView,
  keymap,
  lineNumbers,
  highlightActiveLine,
  highlightActiveLineGutter,
  highlightSpecialChars,
  drawSelection,
  dropCursor,
  rectangularSelection,
  tooltips,
} from "@codemirror/view";
import { EditorState, Compartment, StateEffect } from "@codemirror/state";
import { defaultKeymap, history, historyKeymap, indentWithTab, addCursorAbove, addCursorBelow, cursorMatchingBracket } from "@codemirror/commands";
import { StreamLanguage, syntaxHighlighting, foldGutter, foldKeymap, indentOnInput, bracketMatching, foldAll, unfoldAll } from "@codemirror/language";
import { closeBrackets, closeBracketsKeymap } from "@codemirror/autocomplete";
import {
  search,
  searchKeymap,
  highlightSelectionMatches,
  SearchQuery,
  setSearchQuery,
  getSearchQuery,
  findNext,
  findPrevious,
  replaceNext,
  replaceAll,
  closeSearchPanel,
  selectNextOccurrence,
  selectSelectionMatches,
} from "@codemirror/search";
import { oCaml } from "@codemirror/legacy-modes/mode/mllike";
import { elm } from "@codemirror/legacy-modes/mode/elm";
import { javascript } from "@codemirror/lang-javascript";
import { json } from "@codemirror/lang-json";
import { css } from "@codemirror/lang-css";
import { markdown } from "@codemirror/lang-markdown";
import { python } from "@codemirror/lang-python";
import { carbon } from "./syntax.js";
import { sticky } from "./sticky.js";

const look = EditorView.theme(
  {
    "&": { height: "100%", backgroundColor: "var(--x-editor-ground, var(--cds-layer-01))", color: "var(--cds-text-primary)", fontSize: "14px" },
    ".cm-content": { fontFamily: "\"IBM Plex Mono\", monospace", lineHeight: "20px", caretColor: "var(--cds-focus)" },
    ".cm-cursor, .cm-dropCursor": { borderLeftColor: "var(--cds-focus)" },
    "&.cm-focused": { outline: "none" },
    ".cm-gutters": { backgroundColor: "var(--x-editor-ground, var(--cds-layer-01))", color: "var(--cds-text-secondary)", border: "none" },
    ".cm-activeLine": { backgroundColor: "var(--cds-layer-hover-01)" },
    ".cm-activeLineGutter": { backgroundColor: "var(--cds-layer-hover-01)", color: "var(--cds-text-primary)" },
    ".cm-scroller": { overflow: "auto" },
    "&.cm-focused .cm-selectionBackground, .cm-selectionBackground, ::selection": { backgroundColor: "var(--cds-highlight)" },
    ".cm-selectionMatch": { backgroundColor: "var(--cds-layer-selected-01)" },
    ".cm-searchMatch": { backgroundColor: "var(--cds-layer-selected-hover-01)", outline: "1px solid var(--cds-border-strong-01)" },
    ".cm-searchMatch-selected": { backgroundColor: "var(--cds-highlight)" },
    "&.cm-focused .cm-matchingBracket": { backgroundColor: "var(--cds-layer-selected-01)", outline: "1px solid var(--cds-border-strong-01)" },
    ".cm-foldPlaceholder": { backgroundColor: "var(--cds-layer-02)", border: "none", color: "var(--cds-text-secondary)" },
    ".cm-panels": { backgroundColor: "var(--cds-layer-02)", color: "var(--cds-text-primary)" },
    ".cm-panels-top": { borderBottom: "1px solid var(--cds-border-subtle-01)" },
    ".cm-teaide-find": { display: "flex", flexWrap: "wrap", alignItems: "end", gap: "var(--cds-spacing-03)", padding: "var(--cds-spacing-03) var(--cds-spacing-05)" },
    ".cm-teaide-find cds-text-input": { inlineSize: "16rem" },
  },
  { dark: true },
);

const languages = [
  [/\.(ml|mli|mll|mly)$/, "ocaml", () => StreamLanguage.define(oCaml)],
  [/\.elm$/, "elm", () => StreamLanguage.define(elm)],
  [/\.(ts|mts|cts)$/, "typescript", () => javascript({ typescript: true })],
  [/\.tsx$/, "tsx", () => javascript({ typescript: true, jsx: true })],
  [/\.(js|mjs|cjs)$/, "javascript", () => javascript()],
  [/\.jsx$/, "jsx", () => javascript({ jsx: true })],
  [/\.json$/, "json", () => json()],
  [/\.(css|scss)$/, "css", () => css()],
  [/\.mdx?$/, "markdown", () => markdown()],
  [/\.pyi?$/, "python", () => python()],
];

export const stored = StateEffect.define();

export const languageOf = (path, language) => {
  const found = languages.find(([pattern]) => pattern.test(path)) ?? languages.find(([, name]) => name === language);
  return found ? [found[2]()] : [];
};

const finder = (view) => {
  const field = (label, value) => {
    const input = document.createElement("cds-text-input");
    input.setAttribute("size", "sm");
    input.setAttribute("label", label);
    input.value = value;
    return input;
  };
  const button = (label, act) => {
    const pressed = document.createElement("cds-button");
    pressed.setAttribute("kind", "ghost");
    pressed.setAttribute("size", "sm");
    pressed.textContent = label;
    pressed.addEventListener("click", () => act(view));
    return pressed;
  };
  const query = getSearchQuery(view.state);
  const sought = field("Find", query.search);
  const replacement = field("Replace", query.replace);
  sought.setAttribute("main-field", "");
  const commit = () => {
    const next = new SearchQuery({ search: sought.value ?? "", replace: replacement.value ?? "", caseSensitive: false });
    if (!next.eq(getSearchQuery(view.state))) view.dispatch({ effects: setSearchQuery.of(next) });
  };
  for (const input of [sought, replacement]) {
    input.addEventListener("input", commit);
    input.addEventListener("keydown", (event) => {
      if (event.key === "Enter") {
        event.preventDefault();
        commit();
        (input === sought ? (event.shiftKey ? findPrevious : findNext) : replaceNext)(view);
      } else if (event.key === "Escape") {
        event.preventDefault();
        closeSearchPanel(view);
        view.focus();
      }
    });
  }
  const dom = document.createElement("div");
  dom.className = "cm-teaide-find";
  dom.append(
    sought,
    button("Previous", findPrevious),
    button("Next", findNext),
    replacement,
    button("Replace", replaceNext),
    button("Replace all", replaceAll),
    button("Close", (view) => {
      closeSearchPanel(view);
      view.focus();
    }),
  );
  return {
    dom,
    top: true,
    mount: () =>
      customElements.whenDefined("cds-text-input").then(() =>
        sought.updateComplete?.then(() => {
          const inner = sought.shadowRoot?.querySelector("input");
          inner?.focus();
          inner?.select();
        }),
      ),
    update: (update) => {
      for (const transaction of update.transactions)
        for (const effect of transaction.effects)
          if (effect.is(setSearchQuery) && !effect.value.eq(new SearchQuery({ search: sought.value ?? "", replace: replacement.value ?? "" }))) {
            sought.value = effect.value.search;
            replacement.value = effect.value.replace;
          }
    },
  };
};

export const named = (label) => EditorView.contentAttributes.of({ "aria-label": label });

export const title = (host, label) => {
  if (!host.hasAttribute("role")) host.setAttribute("role", "group");
  if (host.getAttribute("aria-label") !== label) host.setAttribute("aria-label", label);
};

export const create = (parent, onSave, onChange, onDirty, onCursor) => {
  const editable = new Compartment();
  const language = new Compartment();
  const undo = new Compartment();
  const assistant = new Compartment();
  const differ = new Compartment();
  const label = new Compartment();
  const editor = { view: null, merge: null, parent, editable, language, undo, assistant, differ, label, path: "", lineBreak: "\n", baseline: null, pending: null, dirty: "clean", commands: {} };
  editor.settle = (doc) => {
    const dirty = editor.baseline !== null && !doc.eq(editor.baseline) ? "dirty" : "clean";
    if (dirty === editor.dirty) return;
    editor.dirty = dirty;
    onDirty(dirty);
  };
  let cursorTimer = 0;
  let cursorLine = 0;
  let askTimer = 0;
  const kept = (compartment, state, fallback) => compartment.of(state === null ? fallback : (compartment.get(state) ?? fallback));
  editor.extensions = (state) => [
    lineNumbers(),
    foldGutter(),
    highlightActiveLineGutter(),
    highlightSpecialChars(),
    kept(undo, state, [history(), keymap.of(historyKeymap)]),
    drawSelection(),
    dropCursor(),
    EditorState.allowMultipleSelections.of(true),
    EditorView.clickAddsSelectionRange.of((event) => event.altKey && !event.shiftKey),
    indentOnInput(),
    bracketMatching(),
    closeBrackets(),
    rectangularSelection({ eventFilter: (event) => event.altKey && event.shiftKey }),
    highlightActiveLine(),
    highlightSelectionMatches(),
    tooltips({ tooltipSpace: (view) => view.scrollDOM.getBoundingClientRect() }),
    search({ top: true, createPanel: finder }),
    syntaxHighlighting(carbon),
    look,
    sticky(),
    kept(language, state, []),
    kept(editable, state, [EditorState.readOnly.of(true), EditorView.editable.of(false)]),
    kept(assistant, state, []),
    kept(differ, state, []),
    kept(label, state, named("Editor")),
    EditorView.domEventObservers({
      keydown: (event) => {
        clearTimeout(askTimer);
        if ((event.metaKey || event.ctrlKey) && !event.altKey && !event.shiftKey && event.key.toLowerCase() === "k")
          askTimer = setTimeout(() => editor.commands.ask(), 700);
      },
    }),
    keymap.of([
      {
        key: "Mod-s",
        preventDefault: true,
        run: () => editor.commands.save(),
      },
      ...["Mod-1", "Mod-2", "Mod-3", "Mod-\\"].map((key) => ({ key, preventDefault: true, run: () => false })),
      ...[["Ctrl-Mod-ArrowRight", "next"], ["Ctrl-Mod-ArrowLeft", "previous"]].map(([key, towards]) => ({
        key,
        run: () => (parent.dispatchEvent(new CustomEvent("editor-arrange", { detail: towards, bubbles: true })), true),
      })),
      { key: "Mod-k Mod-0", run: foldAll },
      { key: "Mod-k Mod-j", run: unfoldAll },
      indentWithTab,
      ...closeBracketsKeymap,
      ...searchKeymap,
      ...foldKeymap,
      ...defaultKeymap,
    ]),
    EditorView.updateListener.of((update) => {
      if (update.selectionSet || update.docChanged) {
        clearTimeout(cursorTimer);
        cursorTimer = setTimeout(() => {
          const line = editor.view.state.doc.lineAt(editor.view.state.selection.main.head).number;
          if (line === cursorLine) return;
          cursorLine = line;
          onCursor(String(line));
        }, 120);
      }
      if (!update.docChanged) return;
      if (update.transactions.some((t) => t.isUserEvent("input") || t.isUserEvent("delete") || t.isUserEvent("undo") || t.isUserEvent("redo")))
        onChange(update.state.doc.toString());
      editor.settle(update.state.doc);
    }),
  ];
  editor.view = new EditorView({ parent, root: parent.getRootNode(), state: EditorState.create({ doc: "", extensions: editor.extensions(null) }) });
  editor.commands.save = () => {
    editor.pending = editor.view.state.doc;
    onSave(textOf(editor.view.state.doc, editor.lineBreak));
    return true;
  };
  editor.commands.nextOccurrence = () => selectNextOccurrence(editor.view);
  editor.commands.allOccurrences = () => selectSelectionMatches(editor.view);
  editor.commands.cursorAbove = () => addCursorAbove(editor.view);
  editor.commands.cursorBelow = () => addCursorBelow(editor.view);
  editor.commands.matchingBracket = () => cursorMatchingBracket(editor.view);
  editor.commands.ask = () => {
    const state = editor.view.state;
    const range = state.selection.main;
    if (range.empty) return false;
    const first = state.doc.lineAt(range.from).number;
    const last = state.doc.lineAt(range.to).number;
    parent.dispatchEvent(
      new CustomEvent("teaide-ask", { detail: { kind: "selection", path: editor.path, first, last, text: state.sliceDoc(range.from, range.to) }, bubbles: true, composed: true }),
    );
    return true;
  };
  editor.commands.foldAll = () => foldAll(editor.view);
  editor.commands.unfoldAll = () => unfoldAll(editor.view);
  return editor;
};

export const rebuild = (editor, build) => {
  const old = editor.view;
  const focused = old.hasFocus;
  const config = { doc: old.state.doc, selection: old.state.selection, extensions: editor.extensions(old.state) };
  if (editor.merge === null) old.destroy();
  else editor.merge.destroy();
  editor.merge = null;
  editor.view = build(config);
  if (focused) editor.view.focus();
};

export const run = (editor, name) => editor.commands[name]?.();

export const lineBreakOf = (text) => (text.includes("\r\n") ? "\r\n" : "\n");

export const textOf = (doc, lineBreak) => doc.sliceString(0, doc.length, lineBreak);

export const open = (editor, path, text, language) => {
  editor.path = path;
  editor.lineBreak = lineBreakOf(text);
  title(editor.parent, path === "" ? "Editor" : `Editor: ${path}`);
  editor.view.dispatch({
    changes: { from: 0, to: editor.view.state.doc.length, insert: text },
    effects: [editor.language.reconfigure(languageOf(path, language)), editor.label.reconfigure(named(path === "" ? "Editor" : path)), stored.of(null)],
  });
  editor.baseline = editor.view.state.doc;
  editor.pending = null;
  editor.settle(editor.view.state.doc);
};

export const replaced = (view, after, userEvent) => {
  const before = view.state.doc.toString();
  if (before === after) return;
  let start = 0;
  while (start < before.length && start < after.length && before[start] === after[start]) start += 1;
  let end = 0;
  while (end < before.length - start && end < after.length - start && before[before.length - 1 - end] === after[after.length - 1 - end]) end += 1;
  view.dispatch({ changes: { from: start, to: before.length - end, insert: after.slice(start, after.length - end) }, userEvent });
};

export const saved = (editor) => {
  editor.baseline = editor.pending ?? editor.view.state.doc;
  editor.pending = null;
  editor.dirty = "unknown";
  editor.settle(editor.view.state.doc);
  editor.view.dispatch({ effects: stored.of(null) });
};

export const offsetOf = (doc, line, column) => {
  const found = doc.line(Math.min(Math.max(1, line), doc.lines));
  let units = 0;
  let characters = 1;
  for (const character of found.text) {
    if (characters >= column) break;
    units += character.length;
    characters += 1;
  }
  return found.from + units;
};

export const placeOf = (doc, position) => {
  const found = doc.lineAt(position);
  return { line: found.number, column: [...found.text.slice(0, position - found.from)].length + 1 };
};

export const reveal = (editor, line, column) => revealAt(editor, offsetOf(editor.view.state.doc, line, column));

export const revealAt = (editor, position) => {
  editor.view.dispatch({ selection: { anchor: position }, effects: EditorView.scrollIntoView(position, { y: "center" }) });
  if (editor.view.dom.getClientRects().length > 0) editor.view.focus();
};

export const apply = (editor, edits) => {
  const doc = editor.view.state.doc;
  const changes = edits
    .map((edit) => ({ from: offsetOf(doc, edit.line, edit.column), to: offsetOf(doc, edit.endLine, edit.endColumn), insert: edit.newText }))
    .sort((a, b) => a.from - b.from);
  editor.view.dispatch({ changes, userEvent: "input.edits" });
};

export const read = (editor) =>
  editor.view.dispatch({ effects: editor.editable.reconfigure([EditorState.readOnly.of(true), EditorView.editable.of(false)]) });

export const edit = (editor) => {
  editor.view.dispatch({ effects: editor.editable.reconfigure([]) });
  setTimeout(() => editor.view.dom.getClientRects().length > 0 && editor.view.focus(), 0);
};

export const destroy = (editor) => editor.view.destroy();
