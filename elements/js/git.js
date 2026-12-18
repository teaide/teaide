import { EditorView, Decoration, GutterMarker, gutter, ViewPlugin, WidgetType } from "@codemirror/view";
import { StateField, StateEffect, RangeSet } from "@codemirror/state";
import { call } from "./tools.js";
import { stored } from "./editor.js";

const changed = StateEffect.define();
const peeked = StateEffect.define();
const blamed = StateEffect.define();
const blaming = StateEffect.define();

const look = EditorView.theme({
  ".cm-teaide-changes": { inlineSize: "0.375rem", cursor: "pointer" },
  ".cm-teaide-changes .cm-gutterElement": { padding: "0" },
  ".cm-teaide-change": { display: "block", inlineSize: "0.1875rem", blockSize: "100%", marginInlineStart: "0.125rem" },
  ".cm-teaide-change-added": { backgroundColor: "var(--cds-support-success)" },
  ".cm-teaide-change-modified": { backgroundColor: "var(--cds-support-info)" },
  ".cm-teaide-change-deleted": {
    blockSize: "0",
    borderBlock: "0.25rem solid transparent",
    borderInlineStart: "0.375rem solid var(--cds-support-error)",
    inlineSize: "0",
    marginInlineStart: "0",
  },
  ".cm-teaide-hunk": {
    margin: "var(--cds-spacing-02) 0",
    backgroundColor: "var(--cds-layer-02)",
    borderBlock: "1px solid var(--cds-border-subtle-01)",
    fontFamily: "\"IBM Plex Sans\", sans-serif",
  },
  ".cm-teaide-hunk-bar": { display: "flex", alignItems: "center", gap: "var(--cds-spacing-03)", padding: "var(--cds-spacing-02) var(--cds-spacing-04)" },
  ".cm-teaide-hunk-header": { flex: "1", color: "var(--cds-text-secondary)", fontFamily: "\"IBM Plex Mono\", monospace", fontSize: "12px" },
  ".cm-teaide-hunk-lines": { margin: "0", padding: "0 0 var(--cds-spacing-02)", fontFamily: "\"IBM Plex Mono\", monospace", fontSize: "12px" },
  ".cm-teaide-hunk-line": { paddingInlineStart: "var(--cds-spacing-04)", whiteSpace: "pre" },
  ".cm-teaide-hunk-added": { backgroundColor: "color-mix(in srgb, var(--cds-support-success) 20%, transparent)" },
  ".cm-teaide-hunk-removed": { backgroundColor: "color-mix(in srgb, var(--cds-support-error) 20%, transparent)" },
  ".cm-teaide-blame": { color: "var(--cds-text-secondary)", fontFamily: "\"IBM Plex Sans\", sans-serif", fontSize: "12px", paddingInlineStart: "var(--cds-spacing-07)" },
});

const changes = StateField.define({
  create: () => [],
  update(value, transaction) {
    for (const effect of transaction.effects) if (effect.is(changed)) return effect.value;
    if (!transaction.docChanged) return value;
    return value.map((mark) => ({ ...mark, from: transaction.changes.mapPos(mark.from), to: transaction.changes.mapPos(mark.to) }));
  },
});

class Bar extends GutterMarker {
  constructor(kind) {
    super();
    this.kind = kind;
  }
  eq(other) {
    return other.kind === this.kind;
  }
  toDOM() {
    const bar = document.createElement("span");
    bar.className = `cm-teaide-change cm-teaide-change-${this.kind}`;
    bar.title = { added: "Added lines: click to see the change", modified: "Changed lines: click to see the change", deleted: "Deleted lines: click to see the change" }[this.kind];
    return bar;
  }
}

const bars = { added: new Bar("added"), modified: new Bar("modified"), deleted: new Bar("deleted") };

class Hunk extends WidgetType {
  constructor(hunk, act) {
    super();
    this.hunk = hunk;
    this.act = act;
  }
  eq(other) {
    return other.hunk.header === this.hunk.header && other.hunk.index === this.hunk.index && other.act.standing === this.act.standing;
  }
  toDOM() {
    const dom = document.createElement("div");
    dom.className = "cm-teaide-hunk";
    const bar = document.createElement("div");
    bar.className = "cm-teaide-hunk-bar";
    const header = document.createElement("span");
    header.className = "cm-teaide-hunk-header";
    header.textContent = this.hunk.header;
    const button = (label, kind, act, standing) => {
      const pressed = document.createElement("cds-button");
      pressed.setAttribute("kind", kind);
      pressed.setAttribute("size", "sm");
      pressed.className = `cm-teaide-hunk-${label.toLowerCase()}`;
      if (standing === "dirty") {
        pressed.setAttribute("disabled", "");
        pressed.title = "Save the file first";
      }
      pressed.textContent = label;
      pressed.addEventListener("click", act);
      return pressed;
    };
    bar.append(
      header,
      button("Stage", "ghost", this.act.stage, "any"),
      button("Revert", "danger-ghost", this.act.revert, this.act.standing),
      button("Close", "ghost", this.act.close, "any"),
    );
    const lines = document.createElement("pre");
    lines.className = "cm-teaide-hunk-lines";
    for (const line of this.hunk.lines) {
      const row = document.createElement("div");
      row.className = `cm-teaide-hunk-line cm-teaide-hunk-${line.kind}`;
      row.textContent = `${line.kind === "added" ? "+" : line.kind === "removed" ? "-" : " "} ${line.text}`;
      lines.append(row);
    }
    dom.append(bar, lines);
    return dom;
  }
  ignoreEvent() {
    return true;
  }
}

const peek = StateField.define({
  create: () => null,
  update(value, transaction) {
    for (const effect of transaction.effects) if (effect.is(peeked)) return effect.value;
    return value !== null && transaction.docChanged ? null : value;
  },
  provide: (field) =>
    EditorView.decorations.from(field, (value) => {
      if (value === null) return Decoration.none;
      return Decoration.set([Decoration.widget({ widget: new Hunk(value.hunk, value.act), block: true, side: 1 }).range(value.at)]);
    }),
});

const blame = StateField.define({
  create: () => ({ shown: "off", lines: [] }),
  update(value, transaction) {
    let next = value;
    for (const effect of transaction.effects) {
      if (effect.is(blaming)) next = { ...next, shown: effect.value };
      if (effect.is(blamed)) next = { ...next, lines: effect.value };
    }
    return next;
  },
});

class Blame extends WidgetType {
  constructor(text) {
    super();
    this.text = text;
  }
  eq(other) {
    return other.text === this.text;
  }
  toDOM() {
    const dom = document.createElement("span");
    dom.className = "cm-teaide-blame";
    dom.textContent = this.text;
    return dom;
  }
}

export const assist = (editor, host) => {
  const emit = (name, detail) => host.dispatchEvent(new CustomEvent(name, { detail, bubbles: true }));
  const fetchChanges = (view) =>
    call("git", "git_line_changes", { path: editor.path })
      .then((result) => {
        const doc = view.state.doc;
        const at = (line) => doc.line(Math.min(Math.max(1, line), doc.lines)).from;
        view.dispatch({
          effects: changed.of(
            (result.changes ?? []).map((mark) => ({ kind: mark.kind, start: mark.start, end: mark.end, from: at(mark.start), to: at(mark.end) })),
          ),
        });
      })
      .catch(() => view.dispatch({ effects: changed.of([]) }));
  const fetchBlame = (view) =>
    call("git", "git_blame", { path: editor.path })
      .then((result) => view.dispatch({ effects: blamed.of(result.lines ?? []) }))
      .catch(() => view.dispatch({ effects: blamed.of([]) }));
  const refresher = ViewPlugin.define((view) => {
    if (view.state.doc.length > 0) setTimeout(() => fetchChanges(view), 0);
    return {
      update(update) {
        if (!update.transactions.some((transaction) => transaction.effects.some((effect) => effect.is(stored)))) return;
        setTimeout(() => {
          fetchChanges(view);
          if (view.state.field(blame).shown === "on") fetchBlame(view);
        }, 0);
      },
    };
  });
  const opened = (view, mark) =>
    call("git", "git_hunks", { path: editor.path })
      .then((result) => {
        const hunk = (result.hunks ?? []).find((found) => found.newStart <= mark.start && mark.start <= found.newStart + Math.max(found.newLines, 1));
        if (hunk === undefined) return;
        const close = () => view.dispatch({ effects: peeked.of(null) });
        const act = {
          standing: editor.revisions.current(),
          close,
          stage: () =>
            call("git", "git_stage_hunk", { path: editor.path, index: hunk.index, header: hunk.header }).then(() => {
              close();
              fetchChanges(view);
            }, close),
          revert: () =>
            call("git", "git_discard_hunk", { path: editor.path, index: hunk.index, header: hunk.header }).then(() => {
              close();
              emit("editor-reload", editor.path);
            }, close),
        };
        view.dispatch({ effects: peeked.of({ hunk, act, at: view.state.doc.lineAt(Math.min(mark.to, view.state.doc.length)).to }) });
      })
      .catch(() => null);
  const marks = gutter({
    class: "cm-teaide-changes",
    markers: (view) => {
      const doc = view.state.doc;
      const ranges = [];
      for (const mark of view.state.field(changes)) {
        const first = doc.lineAt(Math.min(mark.from, doc.length)).number;
        const last = mark.kind === "deleted" ? first : doc.lineAt(Math.min(mark.to, doc.length)).number;
        for (let line = first; line <= last; line += 1) ranges.push(bars[mark.kind].range(doc.line(line).from));
      }
      return RangeSet.of(ranges, true);
    },
    domEventHandlers: {
      mousedown(view, block) {
        const doc = view.state.doc;
        const line = doc.lineAt(block.from).number;
        const mark = view.state.field(changes).find((found) => {
          const first = doc.lineAt(Math.min(found.from, doc.length)).number;
          const last = found.kind === "deleted" ? first : doc.lineAt(Math.min(found.to, doc.length)).number;
          return first <= line && line <= last;
        });
        if (mark === undefined) return false;
        opened(view, mark);
        return true;
      },
    },
  });
  const inline = ViewPlugin.fromClass(
    class {
      constructor(view) {
        this.decorations = this.drawn(view);
      }
      update(update) {
        if (update.docChanged || update.selectionSet || update.startState.field(blame) !== update.state.field(blame)) this.decorations = this.drawn(update.view);
      }
      drawn(view) {
        const { shown, lines } = view.state.field(blame);
        if (shown !== "on" || editor.revisions.current() === "dirty" || lines.length === 0) return Decoration.none;
        const line = view.state.doc.lineAt(view.state.selection.main.head);
        const found = lines.find((row) => row.line === line.number);
        if (found === undefined) return Decoration.none;
        const text = /^0+$/.test(found.hash) ? "You · not committed yet" : `${found.author} · ${found.date} · ${found.hash}`;
        return Decoration.set([Decoration.widget({ widget: new Blame(text), side: 1 }).range(line.to)]);
      }
    },
    { decorations: (plugin) => plugin.decorations },
  );
  const watching = ViewPlugin.define((view) => ({
    update(update) {
      if (update.transactions.some((transaction) => transaction.effects.some((effect) => effect.is(blaming) && effect.value === "on")) && update.state.field(blame).lines.length === 0)
        setTimeout(() => fetchBlame(view), 0);
    },
  }));
  return [look, changes, peek, blame, marks, refresher, inline, watching];
};

export const shown = (editor, mode) => {
  if (editor.view.state.field(blame, false) === undefined) return;
  if (editor.view.state.field(blame).shown !== mode) editor.view.dispatch({ effects: blaming.of(mode) });
};
