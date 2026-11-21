import * as lsp from "./lsp.js";
import * as debug from "./debug.js";
import * as git from "./git.js";
import * as lens from "./lens.js";
import * as peek from "./peek.js";
import { ViewPlugin } from "@codemirror/view";
import { call } from "./tools.js";
import { registry } from "./documents.js";

const documents = registry((tool, args) => call("lsp", tool, args));

export const enable = (editor, host) =>
  editor.view.dispatch({
    effects: editor.assistant.reconfigure([
      ViewPlugin.define((view) => documents.watch(editor, view)),
      peek.assist(editor, host),
      lsp.assist(editor, host, documents),
      lens.assist(editor, documents),
      debug.assist(editor, host),
      git.assist(editor, host),
    ]),
  });

export const disable = (editor) => editor.view.dispatch({ effects: editor.assistant.reconfigure([]) });
