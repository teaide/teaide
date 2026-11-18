import * as lsp from "./lsp.js";
import * as debug from "./debug.js";
import * as git from "./git.js";
import * as lens from "./lens.js";
import * as peek from "./peek.js";

export const enable = (editor, host) =>
  editor.view.dispatch({ effects: editor.assistant.reconfigure([peek.assist(editor, host), lsp.assist(editor, host), lens.assist(editor), debug.assist(editor, host), git.assist(editor, host)]) });

export const disable = (editor) => editor.view.dispatch({ effects: editor.assistant.reconfigure([]) });
