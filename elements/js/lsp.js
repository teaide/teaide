import { Decoration, EditorView, hoverTooltip, keymap, showTooltip, ViewPlugin } from "@codemirror/view";
import { StateField, StateEffect, Prec } from "@codemirror/state";
import { autocompletion, closeCompletion } from "@codemirror/autocomplete";
import { linter, lintGutter, lintKeymap, forceLinting, forEachDiagnostic } from "@codemirror/lint";
import { language, syntaxTree } from "@codemirror/language";
import { highlightCode } from "@lezer/highlight";
import { oneDarkHighlightStyle } from "@codemirror/theme-one-dark";
import { call } from "./tools.js";
import { offsetOf, placeOf, revealAt, replaced } from "./editor.js";
import { valueAt } from "./debug.js";

const look = EditorView.theme({
  ".cm-tooltip": { backgroundColor: "var(--cds-layer-02)", color: "var(--cds-text-primary)", border: "1px solid var(--cds-border-subtle-01)" },
  ".cm-tooltip-hover, .cm-teaide-signature": { maxInlineSize: "40rem", maxBlockSize: "20rem", overflow: "auto", padding: "var(--cds-spacing-03) var(--cds-spacing-04)" },
  ".cm-teaide-code": { margin: "0", fontFamily: "\"IBM Plex Mono\", monospace", fontSize: "12px", whiteSpace: "pre-wrap" },
  ".cm-teaide-prose": { margin: "var(--cds-spacing-03) 0 0", fontSize: "12px", color: "var(--cds-text-secondary)", whiteSpace: "pre-wrap" },
  ".cm-teaide-active": { fontWeight: "600", color: "var(--cds-link-primary)" },
  ".cm-tooltip.cm-tooltip-autocomplete > ul": { fontFamily: "\"IBM Plex Mono\", monospace", fontSize: "12px", maxBlockSize: "16rem" },
  ".cm-tooltip.cm-tooltip-autocomplete > ul > li[aria-selected]": { backgroundColor: "var(--cds-layer-selected-02)", color: "var(--cds-text-primary)" },
  ".cm-completionDetail": { color: "var(--cds-text-secondary)", fontStyle: "normal" },
  ".cm-completionMatchedText": { textDecoration: "none", color: "var(--cds-link-primary)" },
  ".cm-teaide-rename": { padding: "var(--cds-spacing-03)", inlineSize: "18rem" },
  ".cm-diagnostic": { padding: "var(--cds-spacing-03) var(--cds-spacing-04)", fontSize: "12px" },
  ".cm-diagnostic-error": { borderLeft: "3px solid var(--cds-support-error)" },
  ".cm-diagnostic-warning": { borderLeft: "3px solid var(--cds-support-warning)" },
  ".cm-diagnostic-info, .cm-diagnostic-hint": { borderLeft: "3px solid var(--cds-support-info)" },
  ".cm-lintRange-error": { backgroundImage: "none", textDecoration: "underline wavy var(--cds-support-error)", textUnderlineOffset: "3px" },
  ".cm-lintRange-warning": { backgroundImage: "none", textDecoration: "underline wavy var(--cds-support-warning)", textUnderlineOffset: "3px" },
  ".cm-lintRange-info, .cm-lintRange-hint": { backgroundImage: "none", textDecoration: "underline dotted var(--cds-support-info)", textUnderlineOffset: "3px" },
  ".cm-gutter-lint": { inlineSize: "1rem" },
  ".cm-teaide-link, .cm-teaide-link *": { color: "var(--cds-link-primary) !important", textDecoration: "underline", textUnderlineOffset: "3px", cursor: "pointer" },
  ".cm-teaide-definition": { maxInlineSize: "40rem", padding: "var(--cds-spacing-03) var(--cds-spacing-04)" },
  ".cm-teaide-definition-path": { margin: "0 0 var(--cds-spacing-02)", fontSize: "12px", color: "var(--cds-text-secondary)" },
});

const kinds = {
  method: "method",
  function: "function",
  constructor: "class",
  field: "property",
  variable: "variable",
  class: "class",
  interface: "interface",
  module: "namespace",
  property: "property",
  unit: "constant",
  value: "constant",
  enum: "enum",
  keyword: "keyword",
  constant: "constant",
  struct: "class",
  enumMember: "enum",
  typeParameter: "type",
};

const word = /[\w$']+/;

const rendered = (view, contents) => {
  const dom = document.createElement("div");
  const parser = view.state.facet(language)?.parser;
  contents.split(/```[\w-]*\n?/).forEach((part, index) => {
    const text = part.replace(/\n+$/, "");
    if (text.trim() === "") return;
    if (index % 2 === 1) {
      const code = document.createElement("pre");
      code.className = "cm-teaide-code";
      if (parser === undefined) code.textContent = text;
      else
        highlightCode(
          text,
          parser.parse(text),
          oneDarkHighlightStyle,
          (piece, classes) => {
            const span = document.createElement("span");
            span.textContent = piece;
            if (classes) span.className = classes;
            code.append(span);
          },
          () => code.append("\n"),
        );
      dom.append(code);
    } else {
      const prose = document.createElement("p");
      prose.className = "cm-teaide-prose";
      prose.textContent = text.trim();
      dom.append(prose);
    }
  });
  return dom;
};

const signed = (signature) => {
  const dom = document.createElement("div");
  const code = document.createElement("pre");
  code.className = "cm-teaide-code";
  const label = signature.label;
  const open = label.indexOf("(");
  const parts = [];
  if (open >= 0) {
    let depth = 0;
    let start = open + 1;
    for (let at = open + 1; at < label.length; at += 1) {
      const character = label[at];
      if ("([{<".includes(character)) depth += 1;
      else if (")]}>".includes(character)) {
        if (depth === 0) {
          parts.push([start, at]);
          break;
        }
        depth -= 1;
      } else if (character === "," && depth === 0) {
        parts.push([start, at]);
        start = at + 1;
      }
    }
  }
  const active = parts[signature.activeParameter ?? -1];
  if (active === undefined) code.textContent = label;
  else {
    const strong = document.createElement("span");
    strong.className = "cm-teaide-active";
    strong.textContent = label.slice(active[0], active[1]);
    code.append(label.slice(0, active[0]), strong, label.slice(active[1]));
  }
  dom.append(code);
  if (signature.documentation) {
    const prose = document.createElement("p");
    prose.className = "cm-teaide-prose";
    prose.textContent = signature.documentation;
    dom.append(prose);
  }
  return dom;
};

const showSignature = StateEffect.define();

const signatures = StateField.define({
  create: () => null,
  update(value, transaction) {
    for (const effect of transaction.effects) if (effect.is(showSignature)) return effect.value;
    if (value === null) return null;
    const head = transaction.state.selection.main.head;
    const moved = transaction.docChanged ? { ...value, pos: transaction.changes.mapPos(value.pos) } : value;
    return transaction.state.doc.lineAt(head).number === transaction.state.doc.lineAt(moved.pos).number ? moved : null;
  },
  provide: (field) =>
    showTooltip.from(field, (value) =>
      value === null ? null : { pos: value.pos, above: true, create: () => ({ dom: Object.assign(signed(value.signature), { className: "cm-teaide-signature" }) }) },
    ),
});

const renaming = StateEffect.define();

const linked = StateEffect.define();

const links = StateField.define({
  create: () => null,
  update(value, transaction) {
    for (const effect of transaction.effects) if (effect.is(linked)) return effect.value;
    return transaction.docChanged ? null : value;
  },
  provide: (self) => [
    EditorView.decorations.from(self, (value) => (value === null ? Decoration.none : Decoration.set([Decoration.mark({ class: "cm-teaide-link" }).range(value.from, value.to)]))),
    showTooltip.from(self, (value) => (value === null || value.preview === null ? null : { pos: value.from, end: value.to, above: true, create: () => ({ dom: value.preview }) })),
  ],
});

export const assist = (editor, host, documents) => {
  const emit = (name, detail) => host.dispatchEvent(new CustomEvent(name, { detail, bubbles: true }));
  const ask = (tool, doc, position, extra = {}) => documents.ask(editor, tool, { ...placeOf(doc, position), ...extra }, doc);
  const moved = (view, doc, location) => {
    if (location.path !== editor.path) return location;
    const changes = documents.since(view, doc);
    return changes === null ? null : { ...location, ...placeOf(view.state.doc, changes.mapPos(offsetOf(doc, location.line, location.column))) };
  };
  const wordAt = (view, position) => {
    const line = view.state.doc.lineAt(position);
    const offset = position - line.from;
    let from = offset;
    let to = offset;
    while (from > 0 && word.test(line.text[from - 1])) from -= 1;
    while (to < line.text.length && word.test(line.text[to])) to += 1;
    return { from: line.from + from, to: line.from + to, text: line.text.slice(from, to) };
  };
  const quietly = (promise) => promise.catch(() => null);
  const passing = new Set(["server_timeout", "server_unready", "server_stopped", "silent"]);
  const code = (problem) => {
    try {
      const report = JSON.parse(problem?.report ?? "null");
      return report?.code ?? report?.error ?? null;
    } catch {
      return null;
    }
  };

  const completions = async (context) => {
    const typed = context.matchBefore(word);
    const before = context.state.sliceDoc(Math.max(0, context.pos - 1), context.pos);
    if (!context.explicit && typed === null && !/[.>:/"'@<]/.test(before)) return null;
    const from = typed === null ? context.pos : typed.from;
    const prefix = (typed === null ? "" : typed.text).toLowerCase();
    const attempt = (left) =>
      ask("lsp_completion", context.state.doc, context.pos).catch((problem) =>
        left > 0 && passing.has(code(problem)) && !context.aborted ? new Promise((resolve) => setTimeout(resolve, 500)).then(() => attempt(left - 1)) : null,
      );
    const result = await attempt(4);
    if (context.aborted) return null;
    if (result === null) return { from, options: [] };
    return {
      from,
      options: result.items.map((item, index) => ({
        label: item.label,
        type: kinds[item.kind] ?? "text",
        detail: item.detail === "" ? undefined : item.detail,
        apply: item.insertText,
        boost: Math.max(-99, 50 - index),
      })),
      ...(result.list === "incomplete" ? {} : { validFor: (text) => /^[\w$']*$/.test(text) && text.toLowerCase().startsWith(prefix) }),
    };
  };

  const hover = hoverTooltip(
    async (view, position) => {
      if (editor.holding === "held") return null;
      const doc = view.state.doc;
      const value = await valueAt(view, position);
      if (value !== null) return value;
      const result = await quietly(ask("lsp_hover", doc, position));
      const changes = documents.since(view, doc);
      if (result === null || !result.contents || changes === null) return null;
      const range = result.range;
      return {
        pos: changes.mapPos(range ? offsetOf(doc, range.line, range.column) : position),
        end: changes.mapPos(range ? offsetOf(doc, range.endLine, range.endColumn) : position),
        above: true,
        create: () => ({ dom: rendered(view, result.contents) }),
      };
    },
    { hoverTime: 250 },
  );

  const signature = (view) => {
    const doc = view.state.doc;
    const position = view.state.selection.main.head;
    quietly(ask("lsp_signature_help", doc, position)).then((result) => {
      const first = result?.signatures?.[0];
      const changes = documents.since(view, doc);
      if (changes === null || view.state.selection.main.head !== changes.mapPos(position)) return;
      view.dispatch({ effects: showSignature.of(first === undefined ? null : { pos: changes.mapPos(position), signature: first }) });
    });
  };

  const signing = ViewPlugin.define((view) => ({
    update(update) {
      if (!update.docChanged || !update.transactions.some((t) => t.isUserEvent("input.type"))) return;
      let typed = "";
      update.changes.iterChanges((_, __, ___, ____, inserted) => (typed += inserted.toString()));
      if (/[(,]/.test(typed)) setTimeout(() => signature(view), 0);
      else if (typed.includes(")")) setTimeout(() => view.dispatch({ effects: showSignature.of(null) }), 0);
    },
  }));

  const kept = (view) => {
    const found = [];
    forEachDiagnostic(view.state, (diagnostic, from, to) => found.push({ ...diagnostic, from, to }));
    return found;
  };

  const problems = linter(
    async (view) => {
      const doc = view.state.doc;
      const result = await quietly(documents.ask(editor, "lsp_diagnostics", {}, doc));
      if (result === null || view.state.doc !== doc) return kept(view);
      if (result.state === "pending") {
        setTimeout(() => view.state.doc === doc && forceLinting(view), 500);
        return kept(view);
      }
      const found = result.diagnostics.map((item) => {
        const from = offsetOf(doc, item.line, item.column);
        return {
          from,
          to: Math.max(from, offsetOf(doc, item.endLine, item.endColumn)),
          severity: ["error", "warning", "info", "hint"].includes(item.severity) ? item.severity : "error",
          message: item.message,
          source: item.source || undefined,
        };
      });
      emit("editor-problems", {
        path: editor.path,
        items: result.diagnostics.map((item) => ({ line: item.line, column: item.column, severity: item.severity, message: item.message })),
      });
      return found;
    },
    { delay: 400 },
  );

  const outline = ViewPlugin.define((view) => {
    let timer = 0;
    const fetch = () => {
      const doc = view.state.doc;
      quietly(documents.ask(editor, "lsp_document_symbols", {}, doc)).then((result) => {
        if (result !== null && view.state.doc === doc) emit("editor-symbols", { path: editor.path, symbols: result.symbols });
      });
    };
    timer = setTimeout(fetch, 50);
    return {
      update(update) {
        if (!update.docChanged) return;
        clearTimeout(timer);
        timer = setTimeout(fetch, 900);
      },
      destroy: () => clearTimeout(timer),
    };
  });

  const went = (target) => {
    if (target.path === editor.path) revealAt(editor, offsetOf(editor.view.state.doc, target.line, target.column));
    else emit("editor-open", { path: target.path, line: target.line, column: target.column });
  };

  const located = (view, doc, result) => (result?.locations ?? []).map((location) => moved(view, doc, location)).filter((location) => location !== null);

  const definition = (view, position) => {
    const doc = view.state.doc;
    quietly(ask("lsp_definition", doc, position)).then((result) => {
      const target = located(view, doc, result)[0];
      if (target !== undefined) went(target);
    });
    return true;
  };

  const navigate = (tool, title) => (view) => {
    const doc = view.state.doc;
    quietly(ask(tool, doc, view.state.selection.main.head)).then((result) => {
      const found = located(view, doc, result);
      if (found.length === 1) went(found[0]);
      else if (found.length > 1) editor.peek(title, found);
    });
    return true;
  };

  const switched = () => {
    quietly(call("lsp", "lsp_switch_file", { path: editor.path })).then((result) => {
      const found = (result?.paths ?? []).find((counterpart) => counterpart.state === "exists");
      if (found !== undefined) emit("editor-open", { path: found.path, line: 1, column: 1 });
    });
    return true;
  };

  const peeking = (tool, title) => (view) => {
    const doc = view.state.doc;
    quietly(ask(tool, doc, view.state.selection.main.head)).then((result) => editor.peek(title, located(view, doc, result)));
    return true;
  };

  const hierarchy = (tool, family, direction) => (view) => {
    const doc = view.state.doc;
    const position = view.state.selection.main.head;
    const place = { path: editor.path, ...placeOf(doc, position), family, direction };
    ask(tool, doc, position, { direction }).then(
      (result) => emit("editor-hierarchy", { ...place, result }),
      (problem) => emit("editor-hierarchy", { ...place, problem: code(problem) ?? "failed" }),
    );
    return true;
  };

  const references = (view) => {
    const doc = view.state.doc;
    const position = view.state.selection.main.head;
    const symbol = wordAt(view, position).text;
    quietly(ask("lsp_references", doc, position)).then((result) => {
      if (result !== null) emit("editor-references", { path: editor.path, symbol, locations: located(view, doc, result) });
    });
    return true;
  };

  const format = (view) => {
    const doc = view.state.doc;
    quietly(documents.ask(editor, "lsp_format", {}, doc)).then((result) => {
      if (result !== null && view.state.doc === doc) replaced(view, result.text, "input.format");
    });
    return true;
  };

  const actions = (view) => {
    const doc = view.state.doc;
    const position = view.state.selection.main.head;
    quietly(ask("lsp_code_actions", doc, position)).then((result) => {
      if (result !== null) emit("editor-actions", { path: editor.path, ...placeOf(doc, position), actions: result.actions });
    });
    return true;
  };

  const prompt = StateField.define({
    create: () => null,
    update(value, transaction) {
      for (const effect of transaction.effects) if (effect.is(renaming)) return effect.value;
      return value !== null && transaction.docChanged ? null : value;
    },
    provide: (field) =>
      showTooltip.from(field, (value) =>
        value === null
          ? null
          : {
              pos: value.from,
              above: false,
              create: (view) => {
                const input = document.createElement("cds-text-input");
                input.setAttribute("size", "sm");
                input.setAttribute("label", `Rename ${value.text}`);
                input.value = value.text;
                const close = () => {
                  view.dispatch({ effects: renaming.of(null) });
                  view.focus();
                };
                input.addEventListener("keydown", (event) => {
                  event.stopPropagation();
                  if (event.key !== "Enter" && event.key !== "Escape") return;
                  event.preventDefault();
                  if (event.key === "Escape") return close();
                  const name = (input.value ?? "").trim();
                  close();
                  if (name === "" || name === value.text) return;
                  quietly(ask("lsp_rename", view.state.doc, value.from, { newName: name })).then((result) => {
                    if (result !== null) emit("editor-rename", { path: editor.path, from: value.text, to: name, edits: result.edits });
                  });
                });
                const dom = document.createElement("div");
                dom.className = "cm-teaide-rename";
                dom.append(input);
                return {
                  dom,
                  mount: () =>
                    customElements.whenDefined("cds-text-input").then(() =>
                      input.updateComplete?.then(() => {
                        const inner = input.shadowRoot?.querySelector("input");
                        inner?.focus();
                        inner?.select();
                      }),
                    ),
                };
              },
            },
      ),
  });

  editor.commands.format = () => format(editor.view);
  editor.commands.switchFile = switched;
  editor.commands.typeDefinition = () => navigate("lsp_type_definition", "Type definition")(editor.view);
  editor.commands.implementation = () => navigate("lsp_implementation", "Implementations")(editor.view);
  editor.commands.peekDefinition = () => peeking("lsp_definition", "Definition")(editor.view);
  editor.commands.peekReferences = () => peeking("lsp_references", "References")(editor.view);
  editor.commands.callers = () => hierarchy("lsp_call_hierarchy", "calls", "incoming")(editor.view);
  editor.commands.callees = () => hierarchy("lsp_call_hierarchy", "calls", "outgoing")(editor.view);
  editor.commands.supertypes = () => hierarchy("lsp_type_hierarchy", "types", "supertypes")(editor.view);
  editor.commands.subtypes = () => hierarchy("lsp_type_hierarchy", "types", "subtypes")(editor.view);

  const linking = ViewPlugin.define((view) => {
    const found = new Map();
    const files = new Map();
    let pointer = null;
    let probe = null;
    let timer = 0;
    const held = (event) => event.metaKey || event.ctrlKey;
    const clear = () => {
      clearTimeout(timer);
      probe = null;
      if (view.state.field(links) !== null) view.dispatch({ effects: linked.of(null) });
    };
    const textOf = (target) =>
      target.path === editor.path
        ? Promise.resolve(view.state.doc.toString())
        : files.get(target.path) ??
          files
            .set(
              target.path,
              quietly(call("workspace", "read_file", { path: target.path })).then((result) => result?.text ?? null),
            )
            .get(target.path);
    const previewOf = (target, text) => {
      const lines = text.split("\n").slice(target.line - 1, target.line + 9);
      while (lines.length > 1 && lines[lines.length - 1].trim() === "") lines.pop();
      const indent = Math.min(...lines.filter((line) => line.trim() !== "").map((line) => line.match(/^\s*/)[0].length));
      const dom = document.createElement("div");
      dom.className = "cm-teaide-definition";
      const where = document.createElement("p");
      where.className = "cm-teaide-definition-path";
      where.textContent = `${target.path}:${target.line}`;
      dom.append(where, rendered(view, "```\n" + lines.map((line) => line.slice(indent)).join("\n") + "\n```"));
      return dom;
    };
    const spotAt = (position) => {
      const node = syntaxTree(view.state).resolveInner(position, 1);
      const line = view.state.doc.lineAt(position);
      const spot =
        /String/.test(node.name) && node.to - node.from > 2 && node.from >= line.from && node.to <= line.to
          ? { from: node.from + 1, to: node.to - 1, text: view.state.sliceDoc(node.from + 1, node.to - 1) }
          : wordAt(view, position);
      return { ...spot, doc: view.state.doc };
    };
    const definitionOf = (spot) => {
      const key = `${spot.from}:${spot.text}`;
      if (!found.has(key)) found.set(key, quietly(ask("lsp_definition", spot.doc, spot.from)).then((result) => result?.locations?.[0] ?? null));
      return found.get(key);
    };
    const look = () => {
      if (pointer === null) return clear();
      const position = view.posAtCoords(pointer, false);
      const spot = position === null ? null : spotAt(position);
      if (spot === null || spot.text === "" || /^\d/.test(spot.text)) return clear();
      if (probe !== null && probe.from === spot.from && probe.text === spot.text) return;
      probe = spot;
      clearTimeout(timer);
      timer = setTimeout(() => {
        if (probe !== spot) return;
        definitionOf(spot).then((target) => {
          if (probe !== spot) return;
          if (target === null) return view.state.field(links) !== null && view.dispatch({ effects: linked.of(null) });
          const doc = spot.doc;
          const { from, to } =
            target.origin === undefined
              ? spot
              : { from: offsetOf(doc, target.origin.line, target.origin.column), to: offsetOf(doc, target.origin.endLine, target.origin.endColumn) };
          view.dispatch({ effects: linked.of({ from, to, preview: null, target }) });
          if (target.path === editor.path && placeOf(doc, from).line === target.line) return;
          textOf(target).then((text) => {
            if (probe === spot && text !== null) view.dispatch({ effects: linked.of({ from, to, preview: previewOf(target, text), target }) });
          });
        });
      }, 30);
    };
    const moved = (event) => {
      const inside = view.dom.contains(event.target);
      pointer = inside ? { x: event.clientX, y: event.clientY } : null;
      editor.holding = held(event) ? "held" : "free";
      if (inside && held(event)) look();
      else if (probe !== null) clear();
    };
    const pressed = (event) => {
      if (event.key !== "Meta" && event.key !== "Control") return;
      editor.holding = "held";
      if (pointer !== null) look();
    };
    const released = (event) => {
      if (event.key !== "Meta" && event.key !== "Control") return;
      editor.holding = "free";
      clear();
    };
    const left = () => {
      pointer = null;
      editor.holding = "free";
      clear();
    };
    window.addEventListener("mousemove", moved, { passive: true });
    window.addEventListener("keydown", pressed);
    window.addEventListener("keyup", released);
    window.addEventListener("blur", left);
    view.dom.addEventListener("mouseleave", left);
    editor.linkedAt = (position) => {
      const value = view.state.field(links);
      return value !== null && value.from <= position && position <= value.to ? value.target : null;
    };
    return {
      update(update) {
        if (update.docChanged) {
          clearTimeout(timer);
          found.clear();
          files.clear();
          probe = null;
        }
      },
      destroy() {
        clearTimeout(timer);
        window.removeEventListener("mousemove", moved);
        window.removeEventListener("keydown", pressed);
        window.removeEventListener("keyup", released);
        window.removeEventListener("blur", left);
        view.dom.removeEventListener("mouseleave", left);
      },
    };
  });

  const rename = (view) => {
    const found = wordAt(view, view.state.selection.main.head);
    if (found.text === "") return false;
    view.dispatch({ effects: renaming.of(found) });
    return true;
  };

  return [
    look,
    autocompletion({ override: [completions], activateOnTypingDelay: 60, icons: false, closeOnBlur: false }),
    hover,
    signatures,
    signing,
    problems,
    lintGutter(),
    outline,
    prompt,
    links,
    linking,
    EditorView.domEventHandlers({
      blur(event, view) {
        if (event.relatedTarget instanceof Node && view.dom.contains(event.relatedTarget)) return false;
        setTimeout(() => view.hasFocus || closeCompletion(view), 10);
        return false;
      },
      keydown(event, view) {
        if (!event.altKey || event.metaKey || event.ctrlKey) return false;
        const chosen = (event.shiftKey ? { KeyF: format, KeyH: hierarchy("lsp_call_hierarchy", "calls", "incoming") } : { KeyO: switched })[event.code];
        if (chosen === undefined) return false;
        event.preventDefault();
        return chosen(view);
      },
      mousedown(event, view) {
        if (event.button !== 0 || !(event.metaKey || event.ctrlKey)) return false;
        const position = view.posAtCoords({ x: event.clientX, y: event.clientY });
        if (position === null) return false;
        event.preventDefault();
        view.dispatch({ selection: { anchor: position }, effects: linked.of(null) });
        const target = editor.linkedAt?.(position) ?? null;
        if (target === null) return definition(view, position);
        went(target);
        return true;
      },
    }),
    Prec.high(
      keymap.of([
        { key: "F12", run: (view) => definition(view, view.state.selection.main.head) },
        { key: "Shift-F12", run: references },
        { key: "Alt-F12", run: peeking("lsp_definition", "Definition") },
        { key: "Shift-Alt-F12", run: peeking("lsp_references", "References") },
        { key: "Mod-F12", run: navigate("lsp_implementation", "Implementations") },
        { key: "F2", run: rename },
        { key: "Mod-.", run: actions },
        { key: "Mod-Shift-Space", run: (view) => (signature(view), true) },
        { key: "Mod-t", run: () => (emit("editor-command", "symbols"), true) },
        { key: "Escape", run: (view) => (view.state.field(signatures) === null ? false : (view.dispatch({ effects: showSignature.of(null) }), true)) },
        ...lintKeymap,
      ]),
    ),
  ];
};
