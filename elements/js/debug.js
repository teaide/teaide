import { EditorView, Decoration, GutterMarker, gutter, keymap, showTooltip } from "@codemirror/view";
import { StateField, StateEffect, RangeSet, Prec } from "@codemirror/state";
import { call } from "./tools.js";

export const marked = StateEffect.define();
const asking = StateEffect.define();

const look = EditorView.theme({
  ".cm-teaide-breakpoints": { inlineSize: "1rem", cursor: "pointer" },
  ".cm-teaide-breakpoints .cm-gutterElement": { display: "flex", alignItems: "center", justifyContent: "center" },
  ".cm-teaide-breakpoint": { inlineSize: "0.625rem", blockSize: "0.625rem", borderRadius: "50%", backgroundColor: "var(--cds-support-error)" },
  ".cm-teaide-breakpoint-unbound, .cm-teaide-breakpoint-pending": { backgroundColor: "transparent", border: "1px solid var(--cds-support-error)" },
  ".cm-teaide-breakpoint-conditional": { borderRadius: "1px" },
  ".cm-teaide-here": {
    inlineSize: "0",
    blockSize: "0",
    borderBlock: "0.3125rem solid transparent",
    borderInlineStart: "0.5rem solid var(--cds-support-warning)",
  },
  ".cm-teaide-stopped": { backgroundColor: "color-mix(in srgb, var(--cds-support-warning) 22%, transparent)" },
  ".cm-teaide-condition": { padding: "var(--cds-spacing-03)", inlineSize: "20rem" },
  ".cm-teaide-value": { margin: "0", fontFamily: "\"IBM Plex Mono\", monospace", fontSize: "12px", whiteSpace: "pre-wrap" },
  ".cm-teaide-value-type": { color: "var(--cds-text-secondary)" },
});

export const marks = StateField.define({
  create: () => ({ breakpoints: [], stopped: null }),
  update(value, transaction) {
    for (const effect of transaction.effects) if (effect.is(marked)) return effect.value;
    return value;
  },
  provide: (field) =>
    EditorView.decorations.from(field, (value) => {
      if (value.stopped === null) return Decoration.none;
      return (view) => {
        const doc = view.state.doc;
        if (value.stopped.line < 1 || value.stopped.line > doc.lines) return Decoration.none;
        return Decoration.set([Decoration.line({ class: "cm-teaide-stopped" }).range(doc.line(value.stopped.line).from)]);
      };
    }),
});

class Dot extends GutterMarker {
  constructor(breakpoint) {
    super();
    this.breakpoint = breakpoint;
  }
  eq(other) {
    return other.breakpoint.state === this.breakpoint.state && other.breakpoint.condition === this.breakpoint.condition;
  }
  toDOM() {
    const dot = document.createElement("span");
    dot.className = `cm-teaide-breakpoint cm-teaide-breakpoint-${this.breakpoint.state}${this.breakpoint.condition ? " cm-teaide-breakpoint-conditional" : ""}`;
    dot.title = this.breakpoint.condition ? `Breakpoint when ${this.breakpoint.condition} · ${this.breakpoint.state}` : `Breakpoint · ${this.breakpoint.state}`;
    dot.dataset.line = String(this.breakpoint.line);
    return dot;
  }
}

class Here extends GutterMarker {
  toDOM() {
    const arrow = document.createElement("span");
    arrow.className = "cm-teaide-here";
    arrow.title = "The program is paused here";
    return arrow;
  }
}

const here = new Here();

const prompt = StateField.define({
  create: () => null,
  update(value, transaction) {
    for (const effect of transaction.effects) if (effect.is(asking)) return effect.value;
    return value !== null && transaction.docChanged ? null : value;
  },
});

export const valueAt = async (view, position) => {
  const stopped = view.state.field(marks, false)?.stopped;
  if (!stopped) return null;
  const line = view.state.doc.lineAt(position);
  const offset = position - line.from;
  let from = offset;
  let to = offset;
  while (from > 0 && /[\w$.]/.test(line.text[from - 1])) from -= 1;
  while (to < line.text.length && /[\w$]/.test(line.text[to])) to += 1;
  const expression = line.text.slice(from, to).replace(/^\.+|\.+$/g, "");
  if (expression === "" || /^\d/.test(expression)) return null;
  const result = await call("debug", "debug_evaluate", { session: stopped.session, frame: stopped.frame, expression }).catch(() => null);
  if (result === null || typeof result.result !== "string") return null;
  return {
    pos: line.from + from,
    end: line.from + to,
    above: true,
    create: () => {
      const dom = document.createElement("pre");
      dom.className = "cm-teaide-value";
      dom.append(`${expression} = ${result.result}`);
      if (result.type) {
        const type = document.createElement("span");
        type.className = "cm-teaide-value-type";
        type.textContent = `  : ${result.type}`;
        dom.append(type);
      }
      return { dom };
    },
  };
};

export const assist = (editor, host) => {
  const emit = (name, detail) => host.dispatchEvent(new CustomEvent(name, { detail, bubbles: true }));
  const place = (view, breakpoints) => {
    const before = view.state.field(marks);
    view.dispatch({ effects: marked.of({ ...before, breakpoints }) });
    call("debug", "debug_set_breakpoints", {
      path: editor.path,
      lines: breakpoints.map((breakpoint) => (breakpoint.condition ? { line: breakpoint.line, condition: breakpoint.condition } : breakpoint.line)),
    }).catch(() => view.state.field(marks).breakpoints === breakpoints && view.dispatch({ effects: marked.of(before) }));
  };
  const toggle = (view, line) => {
    const breakpoints = view.state.field(marks).breakpoints;
    place(
      view,
      breakpoints.some((breakpoint) => breakpoint.line === line)
        ? breakpoints.filter((breakpoint) => breakpoint.line !== line)
        : [...breakpoints, { line, state: "pending" }],
    );
    return true;
  };
  const conditioned = (view, line) => {
    view.dispatch({ effects: asking.of({ line }) });
    return true;
  };
  const tip = showTooltip.compute([prompt], (state) => {
    const value = state.field(prompt);
    if (value === null || value.line > state.doc.lines) return null;
    return {
      pos: state.doc.line(value.line).from,
      above: false,
      create: (view) => {
        const existing = view.state.field(marks).breakpoints.find((breakpoint) => breakpoint.line === value.line);
        const input = document.createElement("cds-text-input");
        input.setAttribute("size", "sm");
        input.setAttribute("label", `Break at line ${value.line} when`);
        input.setAttribute("placeholder", "An expression, e.g. total > 3; empty for always");
        input.value = existing?.condition ?? "";
        const close = () => {
          view.dispatch({ effects: asking.of(null) });
          view.focus();
        };
        input.addEventListener("keydown", (event) => {
          event.stopPropagation();
          if (event.key !== "Enter" && event.key !== "Escape") return;
          event.preventDefault();
          if (event.key === "Escape") return close();
          const condition = (input.value ?? "").trim();
          close();
          const others = view.state.field(marks).breakpoints.filter((breakpoint) => breakpoint.line !== value.line);
          place(view, [...others, condition === "" ? { line: value.line, state: "pending" } : { line: value.line, condition, state: "pending" }]);
        });
        const dom = document.createElement("div");
        dom.className = "cm-teaide-condition";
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
    };
  });
  const dots = gutter({
    class: "cm-teaide-breakpoints",
    markers: (view) => {
      const { breakpoints, stopped } = view.state.field(marks);
      const doc = view.state.doc;
      const placed = breakpoints
        .filter((breakpoint) => breakpoint.line >= 1 && breakpoint.line <= doc.lines)
        .map((breakpoint) => new Dot(breakpoint).range(doc.line(breakpoint.line).from));
      const arrow = stopped !== null && stopped.line >= 1 && stopped.line <= doc.lines ? [here.range(doc.line(stopped.line).from)] : [];
      return RangeSet.of([...placed, ...arrow], true);
    },
    initialSpacer: () => here,
    domEventHandlers: {
      mousedown(view, block, event) {
        if (event.button === 2) return false;
        const line = view.state.doc.lineAt(block.from).number;
        event.preventDefault();
        return event.shiftKey ? conditioned(view, line) : toggle(view, line);
      },
      contextmenu(view, block, event) {
        event.preventDefault();
        return conditioned(view, view.state.doc.lineAt(block.from).number);
      },
    },
  });
  const stepping = (move) => () => (emit("editor-step", move), true);
  editor.commands.breakpoint = () => toggle(editor.view, editor.view.state.doc.lineAt(editor.view.state.selection.main.head).number);
  return [
    look,
    marks,
    prompt,
    tip,
    dots,
    Prec.high(
      keymap.of([
        { key: "F9", run: (view) => toggle(view, view.state.doc.lineAt(view.state.selection.main.head).number) },
        { key: "F5", run: stepping("continue") },
        { key: "Shift-F5", run: stepping("stop") },
        { key: "F6", run: stepping("pause") },
        { key: "F10", run: stepping("over") },
        { key: "F11", run: stepping("in") },
        { key: "Shift-F11", run: stepping("out") },
      ]),
    ),
  ];
};

export const mark = (editor, value) => {
  const breakpoints = Array.isArray(value?.breakpoints) ? value.breakpoints : [];
  const stopped = value?.stopped && typeof value.stopped.line === "number" ? value.stopped : null;
  if (editor.view.state.field(marks, false) === undefined) return;
  editor.view.dispatch({ effects: marked.of({ breakpoints, stopped }) });
};
