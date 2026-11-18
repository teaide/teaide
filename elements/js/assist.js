import * as lsp from "./lsp.js";
import * as debug from "./debug.js";
import * as git from "./git.js";

export const enable = (editor, host) =>
  editor.view.dispatch({ effects: editor.assistant.reconfigure([lsp.assist(editor, host), debug.assist(editor, host), git.assist(editor, host)]) });

export const disable = (editor) => editor.view.dispatch({ effects: editor.assistant.reconfigure([]) });
