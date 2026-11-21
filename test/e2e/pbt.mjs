import fc from "fast-check";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { isDeepStrictEqual } from "node:util";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const runs = 100 * Math.max(1, Number(process.env.PBT_COUNT ?? 1));
const seed = Number(process.env.PBT_SEED ?? Date.now() % 2 ** 31);
console.log(`PBT_SEED=${seed}`);

const oracle = join(build, "test/pbt/oracle/oracle.exe");
const ask = (...requests) =>
  execFileSync(oracle, { input: requests.map((request) => JSON.stringify(request)).join("\n") + "\n", encoding: "utf8" })
    .trim()
    .split("\n")
    .map((line) => JSON.parse(line));

const esbuild = (await import(pathToFileURL(join(root, "shell/node_modules/esbuild/lib/main.js")))).default;
const bundle = join(mkdtempSync(join(tmpdir(), "teaide-pbt-")), "editor.mjs");
await esbuild.build({
  stdin: {
    contents: `export { offsetOf, placeOf, lineBreakOf, textOf } from "./editor.js"; export { registry } from "./documents.js"; export { EditorState, ChangeSet } from "@codemirror/state"; export { history, undo, redo } from "@codemirror/commands"; export * as Y from "yjs";`,
    resolveDir: join(root, "elements/js"),
  },
  nodePaths: [join(root, "shell/node_modules")],
  bundle: true,
  format: "esm",
  platform: "node",
  outfile: bundle,
  logLevel: "error",
});
const editor = await import(pathToFileURL(bundle));

const connect = readFileSync(join(root, "shell/www/connect.js"), "utf8");
const from = connect.indexOf("const trees = new Map();");
const until = connect.indexOf("\nconst open = ");
if (from < 0 || until < 0) throw new Error("connect.js no longer has trees … open");
const shell = () => new Function(`${connect.slice(from, until)}\nreturn { patched, settled, trees };`)();

const results = [];
const property = (name, arbitrary, predicate) => {
  const outcome = fc.check(fc.property(arbitrary, predicate), { numRuns: runs, seed });
  results.push(!outcome.failed);
  console.log(outcome.failed ? `FAIL  ${name}\n${fc.defaultReportMessage(outcome)}` : `ok    ${name}`);
};
const asyncProperty = async (name, arbitrary, predicate) => {
  const outcome = await fc.check(fc.asyncProperty(arbitrary, predicate), { numRuns: runs, seed });
  results.push(!outcome.failed);
  console.log(outcome.failed ? `FAIL  ${name}\n${fc.defaultReportMessage(outcome)}` : `ok    ${name}`);
};

const key = fc.oneof(fc.constantFrom("a", "b", "tag", "value", "__proto__", "constructor", "toString", "0"), fc.string({ maxLength: 4 }));
const leaf = fc.oneof(
  fc.constant(null),
  fc.boolean(),
  fc.integer({ min: -1000, max: 1000 }),
  fc.double({ noNaN: true, noDefaultInfinity: true }),
  fc.constantFrom(2 ** 53 + 2, -(2 ** 63), 1e21),
  fc.string({ unit: "binary", maxLength: 6 }),
);
const { tree } = fc.letrec((tie) => ({
  tree: fc.oneof({ depthSize: "small", withCrossShrink: true }, leaf, fc.array(tie("tree"), { maxLength: 5 }), fc.dictionary(key, tie("tree"), { maxKeys: 5 })),
}));
const mutated = (value) =>
  fc.oneof(
    { weight: 3, arbitrary: Array.isArray(value)
        ? fc.tuple(...value.map(mutated), fc.array(fc.tuple(fc.nat(value.length), tree), { maxLength: 2 }), fc.array(fc.nat(Math.max(0, value.length - 1)), { maxLength: 2 }))
            .map(([...parts]) => {
              const inserts = parts[value.length];
              const drops = parts[value.length + 1];
              const items = parts.slice(0, value.length).filter((_, index) => !drops.includes(index));
              for (const [at, item] of inserts) items.splice(Math.min(at, items.length), 0, item);
              return items;
            })
        : value !== null && typeof value === "object"
          ? fc.tuple(...Object.keys(value).map((name) => mutated(value[name]).map((item) => [name, item])), fc.dictionary(key, tree, { maxKeys: 2 }))
              .map((parts) => ({ ...Object.fromEntries(parts.slice(0, -1)), ...parts[parts.length - 1] }))
          : fc.constant(value) },
    { weight: 1, arbitrary: tree },
  );
const normal = (value) => JSON.parse(JSON.stringify(value));
const pair = tree.chain((old) => fc.tuple(fc.constant(normal(old)), mutated(normal(old)).map(normal)));

property("connect.js applying diff a b to a gives b, keys like __proto__ included", pair, ([old, fresh]) => {
  const [{ edits }] = ask({ diff: [JSON.stringify(old), JSON.stringify(fresh)] });
  const { patched } = shell();
  const before = JSON.stringify(old);
  return isDeepStrictEqual(normal(patched(JSON.parse(before), edits)), fresh) && JSON.stringify(old) === before;
});

property(
  "connect.js ends on the last tree whichever mix of full trees and patches arrives",
  fc.array(tree, { minLength: 1, maxLength: 6 }).chain((trees) => fc.tuple(fc.constant(trees.map(normal)), fc.array(fc.boolean(), { minLength: trees.length, maxLength: trees.length }))),
  ([trees, full]) => {
    const { settled, trees: known } = shell();
    if (settled({ event: { kind: "widget.patch", payload: { widget: "w", version: 1, edits: [] } } }) !== null) return false;
    return trees.every((tree, index) => {
      const frame =
        index === 0 || full[index]
          ? { event: { kind: "widget.tree", payload: { widget: "w", tree } } }
          : { event: { kind: "widget.patch", payload: { widget: "w", version: index, ...ask({ diff: [JSON.stringify(trees[index - 1]), JSON.stringify(tree)] })[0] } } };
      const out = settled(JSON.parse(JSON.stringify(frame)));
      return out.event.kind === "widget.tree" && isDeepStrictEqual(normal(out.event.payload.tree), tree) && isDeepStrictEqual(normal(known.get("w").tree), tree);
    });
  },
);

const piece = fc.oneof(
  { weight: 6, arbitrary: fc.constantFrom("a", "b", "c", " ", "\t", "(", ")") },
  { weight: 2, arbitrary: fc.constantFrom("é", "ж", "中", "€", "\u{FEFF}", " ") },
  { weight: 2, arbitrary: fc.constantFrom("😀", "𝄞", "👩‍💻", "\u{10FFFF}") },
  { weight: 2, arbitrary: fc.constant("\n") },
);
const text = fc.tuple(fc.array(piece, { maxLength: 40 }), fc.constantFrom("\n", "\r\n")).map(([pieces, separator]) => pieces.join("").replaceAll("\n", separator));
const placed = text.chain((text) => {
  const doc = editor.EditorState.create({ doc: text }).doc;
  return fc.integer({ min: 1, max: doc.lines }).chain((line) =>
    fc.tuple(fc.constant(text), fc.constant(line), fc.integer({ min: 1, max: [...doc.line(line).text].length + 1 }), fc.integer({ min: 0, max: doc.line(line).length })),
  );
});

property("offsetOf agrees with the core's LSP position on lines and UTF-16 units", placed, ([text, line, column]) => {
  const doc = editor.EditorState.create({ doc: text }).doc;
  const [position] = ask({ position: [text, line, column] });
  return position.line === line - 1 && position.character === editor.offsetOf(doc, line, column) - doc.line(line).from;
});

property("placeOf agrees with the core's place, inside surrogate pairs too", placed, ([text, line, _, units]) => {
  const doc = editor.EditorState.create({ doc: text }).doc;
  const [place] = ask({ place: [text, line - 1, units] });
  return isDeepStrictEqual(editor.placeOf(doc, doc.line(line).from + units), place);
});

property("a file opened in the editor and saved untouched keeps its bytes, CRLF included", text, (text) => {
  const doc = editor.EditorState.create({ doc: text }).doc;
  return editor.textOf(doc, editor.lineBreakOf(text)) === text;
});

const editing = fc.oneof(
  { weight: 4, arbitrary: fc.record({ kind: fc.constant("type"), at: fc.nat(), removed: fc.nat(4), inserted: fc.array(piece, { maxLength: 4 }).map((pieces) => pieces.join("")) }) },
  { weight: 2, arbitrary: fc.record({ kind: fc.constantFrom("undo", "redo") }) },
);
const edited = (view, op) => {
  const state = view.state;
  let transaction = null;
  if (op.kind === "type") {
    const from = op.at % (state.doc.length + 1);
    transaction = state.update({ changes: { from, to: Math.min(state.doc.length, from + op.removed), insert: op.inserted }, userEvent: "input.type" });
  } else (op.kind === "undo" ? editor.undo : editor.redo)({ state, dispatch: (made) => (transaction = made) });
  if (transaction === null) return null;
  view.state = transaction.state;
  return { docChanged: transaction.docChanged, startState: state, state: transaction.state, changes: transaction.changes };
};
const quiet = { later: () => null, cancel: () => {} };

property(
  "an answer about an older state of the document maps into the current one, never past its end, and an untouched character keeps its place",
  fc.tuple(
    text,
    fc.array(
      fc.oneof(
        { weight: 4, arbitrary: editing },
        { weight: 2, arbitrary: fc.record({ kind: fc.constant("ask"), at: fc.nat() }) },
        { weight: 2, arbitrary: fc.record({ kind: fc.constant("answer"), which: fc.nat() }) },
      ),
      { maxLength: 40 },
    ),
  ),
  ([initial, ops]) => {
    const documents = editor.registry(() => new Promise(() => {}), quiet);
    const view = { state: editor.EditorState.create({ doc: initial, extensions: [editor.history()] }) };
    const watcher = documents.watch({ path: "a.ts" }, view);
    const asked = [];
    return ops.every((op) => {
      if (op.kind === "ask") {
        const doc = view.state.doc;
        const place = editor.placeOf(doc, op.at % (doc.length + 1));
        asked.push({ doc, offset: editor.offsetOf(doc, place.line, place.column) });
        return true;
      }
      if (op.kind === "answer") {
        if (asked.length === 0) return true;
        const [{ doc, offset }] = asked.splice(op.which % asked.length, 1);
        const changes = documents.since(view, doc);
        if (changes === null) return false;
        const now = view.state.doc;
        const mapped = changes.mapPos(offset);
        editor.placeOf(now, mapped);
        const kept = offset === doc.length || changes.touchesRange(offset, offset + 1) !== false || doc.sliceString(offset, offset + 1) === now.sliceString(mapped, mapped + 1);
        return mapped >= 0 && mapped <= now.length && (doc !== now || mapped === offset) && kept;
      }
      const update = edited(view, op);
      if (update !== null) watcher.update(update);
      return true;
    });
  },
);

property(
  "positions mapped through random change sets, one by one or composed, stay inside the document and keep their order",
  fc.tuple(text, fc.array(fc.record({ at: fc.nat(), removed: fc.nat(6), inserted: fc.array(piece, { maxLength: 3 }).map((pieces) => pieces.join("")) }), { maxLength: 12 }), fc.nat()),
  ([initial, edits, probe]) => {
    let state = editor.EditorState.create({ doc: initial });
    const start = state.doc;
    const steps = edits.map((edit) => {
      const from = edit.at % (state.doc.length + 1);
      const transaction = state.update({ changes: { from, to: Math.min(state.doc.length, from + edit.removed), insert: edit.inserted } });
      state = transaction.state;
      return transaction.changes;
    });
    const composed = steps.reduce((all, step) => all.compose(step), editor.ChangeSet.empty(start.length));
    const position = probe % (start.length + 1);
    return [-1, 1].every((side) => {
      const ways = [(at) => composed.mapPos(at, side), (at) => steps.reduce((now, step) => step.mapPos(now, side), at)];
      return ways.every((mapped) => mapped(position) >= 0 && mapped(position) <= state.doc.length && mapped(Math.max(0, position - 1)) <= mapped(position));
    });
  },
);

await asyncProperty(
  "a request about one file reaches the server after the newest text of every other open file, and a quiet page leaves the server with every open file's text",
  fc.tuple(
    fc.scheduler(),
    fc.array(text, { minLength: 2, maxLength: 3 }),
    fc.array(
      fc.oneof(
        { weight: 5, arbitrary: fc.record({ kind: fc.constant("edit"), file: fc.nat(2), op: editing }) },
        { weight: 2, arbitrary: fc.record({ kind: fc.constant("ask"), file: fc.nat(2) }) },
        { weight: 4, arbitrary: fc.record({ kind: fc.constant("deliver") }) },
        { weight: 2, arbitrary: fc.record({ kind: fc.constant("tick") }) },
        { weight: 1, arbitrary: fc.record({ kind: fc.constantFrom("close", "rebuild"), file: fc.nat(2) }) },
      ),
      { maxLength: 40 },
    ),
  ),
  async ([scheduler, initial, ops]) => {
    const disk = initial.map((content, index) => [`f${index}.ts`, editor.EditorState.create({ doc: content }).doc.toString()]);
    const server = new Map();
    const shown = new Map(disk.map(([path, content]) => [path, [content]]));
    const timers = new Set();
    const wrong = [];
    let clock = 0;
    const held = (path) => server.get(path)?.text ?? new Map(disk).get(path);
    const handled = (tool, args) => {
      const before = server.get(args.path);
      if (tool === "lsp_release") {
        if (before !== undefined && before.stamp <= args.revision) server.delete(args.path);
        return {};
      }
      if (before === undefined || before.stamp <= args.revision) server.set(args.path, { stamp: args.revision, text: args.text });
      for (const [path, from] of args.probe ?? []) if (!shown.get(path).slice(from).includes(held(path))) wrong.push(`${tool} on ${args.path} saw ${JSON.stringify(held(path))} for ${path}`);
      return {};
    };
    const documents = editor.registry((tool, args) => scheduler.schedule(Promise.resolve(tool)).then(() => handled(tool, args)), {
      clock: () => (clock += 1),
      later: (act) => {
        const timer = { act };
        timers.add(timer);
        return timer;
      },
      cancel: (timer) => timers.delete(timer),
    });
    const opened = (path, state) => {
      const view = { state };
      return { editor: { path }, view, watcher: documents.watch({ path }, view) };
    };
    const files = disk.map(([path, content]) => opened(path, editor.EditorState.create({ doc: content, extensions: [editor.history()] })));
    const settle = () => new Promise((resolve) => setImmediate(resolve));
    for (const op of ops) {
      const index = (op.file ?? 0) % files.length;
      const [path, content] = disk[index];
      if (files[index] === null && (op.kind === "edit" || op.kind === "ask")) {
        files[index] = opened(path, editor.EditorState.create({ doc: content, extensions: [editor.history()] }));
        shown.get(path).push(content);
      }
      const file = files[index];
      if (op.kind === "edit") {
        const update = edited(file.view, op.op);
        if (update !== null) {
          file.watcher.update(update);
          if (update.docChanged) shown.get(path).push(update.state.doc.toString());
        }
      } else if (op.kind === "ask") {
        const probe = files.filter((other) => other !== null && other !== file).map((other) => [other.editor.path, shown.get(other.editor.path).length - 1]);
        documents.ask(file.editor, "lsp_definition", { probe }, file.view.state.doc).catch((problem) => wrong.push(String(problem)));
      } else if (op.kind === "deliver") {
        if (scheduler.count() > 0) await scheduler.waitOne();
      } else if (op.kind === "tick") {
        for (const timer of [...timers]) {
          timers.delete(timer);
          timer.act();
        }
      } else if (file !== null) {
        file.watcher.destroy();
        files[index] = op.kind === "rebuild" ? { ...file, watcher: documents.watch(file.editor, file.view) } : null;
        if (op.kind === "close") shown.get(path).push(content);
      }
      await settle();
    }
    for (let round = 0; round < 10 && (timers.size > 0 || scheduler.count() > 0); round += 1) {
      for (const timer of [...timers]) {
        timers.delete(timer);
        timer.act();
      }
      await settle();
      await scheduler.waitAll();
      await settle();
    }
    const stale = files.filter((file) => file !== null && held(file.editor.path) !== file.view.state.doc.toString()).map((file) => file.editor.path);
    return wrong.length === 0 && stale.length === 0;
  },
);

const Y = editor.Y;
const bytes = (encoded) => Uint8Array.from(Buffer.from(encoded, "base64"));
const base64 = (update) => Buffer.from(update).toString("base64");

property(
  "a file shared in a room holds exactly what CodeMirror shows for it, whatever its line breaks",
  fc.tuple(fc.array(piece, { maxLength: 30 }), fc.constantFrom("\n", "\r\n", "\r")).map(([pieces, separator]) => pieces.join("").replaceAll("\n", separator)),
  (text) => {
    const doc = new Y.Doc();
    for (const update of ask({ room: text })[0]) Y.applyUpdate(doc, bytes(update));
    return doc.getText("text").toString() === editor.EditorState.create({ doc: text }).doc.toString();
  },
);

const edit = fc.record({ peer: fc.nat(2), at: fc.nat(), removed: fc.nat(3), inserted: fc.array(piece, { maxLength: 4 }).map((pieces) => pieces.join("")), heard: fc.nat(2) });
const session = fc.array(edit, { minLength: 1, maxLength: 12 }).chain((edits) => {
  const sent = [];
  const peers = [1, 2, 3].map((client) => {
    const doc = new Y.Doc();
    doc.clientID = client;
    doc.on("update", (update, origin) => {
      if (origin !== "relay") sent.push(base64(update));
    });
    return doc;
  });
  for (const { peer, at, removed, inserted, heard } of edits) {
    const text = peers[peer].getText("text");
    const from = at % (text.length + 1);
    peers[peer].transact(() => {
      text.delete(from, Math.min(removed, text.length - from));
      if (inserted !== "") text.insert(from, inserted);
    });
    Y.applyUpdate(peers[heard], Y.encodeStateAsUpdate(peers[peer]), "relay");
  }
  return fc.tuple(
    fc.constant(sent),
    fc.option(fc.shuffledSubarray(sent, { minLength: sent.length, maxLength: sent.length }), { nil: null }),
    fc.array(fc.tuple(fc.nat(sent.length), fc.nat(Math.max(0, sent.length - 1))), { maxLength: sent.length === 0 ? 0 : 3 }),
  );
});

property(
  "the relay's log covers what Yjs has integrated and replays to the same text; out of causal order it still holds every update",
  session,
  ([sent, shuffled, resent]) => {
    const arrived = (shuffled ?? sent).slice();
    for (const [at, index] of resent) arrived.splice(Math.min(Math.max(at, index + 1), arrived.length), 0, sent[index]);
    const [{ covered, updates }] = ask({ relay: arrived });
    const applied = (list) => {
      const doc = new Y.Doc();
      for (const update of list) Y.applyUpdate(doc, bytes(update));
      return doc;
    };
    const vector = (doc) => Y.decodeStateVector(Y.encodeStateVector(doc));
    const sorted = (clocks) => [...clocks.entries()].filter(([, clock]) => clock > 0).sort(([a], [b]) => a - b);
    const ours = Y.decodeStateVector(bytes(covered));
    const whole = applied(sent);
    const yjs = applied(arrived);
    return (
      sent.every((update) => updates.includes(update)) &&
      (shuffled === null
        ? isDeepStrictEqual(sorted(ours), sorted(vector(yjs))) && applied(updates).getText("text").toString() === whole.getText("text").toString()
        : isDeepStrictEqual(sorted(ours), sorted(vector(whole))) && [...vector(yjs).entries()].every(([client, clock]) => (ours.get(client) ?? 0) >= clock))
    );
  },
);

const frames = new Map();
let frameCount = 0;
globalThis.requestAnimationFrame = (callback) => (frames.set(++frameCount, callback), frameCount);
globalThis.cancelAnimationFrame = (id) => frames.delete(id);
globalThis.getComputedStyle = (element) => ({ overflowY: element.overflowY });
const intersecting = [];
globalThis.IntersectionObserver = class {
  constructor(callback, options) {
    Object.assign(this, { callback, root: options.root, targets: new Set() });
    intersecting.push(this);
  }
  observe(target) {
    this.targets.add(target);
  }
  unobserve(target) {
    this.targets.delete(target);
  }
};
let resizing = null;
globalThis.ResizeObserver = class {
  constructor(callback) {
    Object.assign(this, { callback, targets: new Set() });
    resizing = this;
  }
  observe(target) {
    this.targets.add(target);
  }
  unobserve(target) {
    this.targets.delete(target);
  }
};
const lazy = await import(pathToFileURL(join(root, "elements/js/lazy.js")));
let world = 0;
const node = (parentElement, overflowY, scrollHeight) => {
  const props = new Map();
  return {
    parentElement,
    overflowY,
    scrollHeight,
    clientHeight: 500,
    isConnected: true,
    style: { props, setProperty: (name, value) => props.set(name, value), removeProperty: (name) => props.delete(name) },
  };
};
const step = fc.oneof(
  { weight: 4, arbitrary: fc.record({ kind: fc.constantFrom("watch", "near", "near", "leave", "far", "unmeasure"), host: fc.nat(1) }) },
  { weight: 2, arbitrary: fc.record({ kind: fc.constant("frame") }) },
  { weight: 3, arbitrary: fc.record({ kind: fc.constantFrom("measure", "reserve"), host: fc.nat(1), key: fc.nat(1) }) },
  { weight: 2, arbitrary: fc.record({ kind: fc.constant("resize"), host: fc.nat(1), size: fc.oneof(fc.constant(0), fc.integer({ min: 1, max: 900 })) }) },
);
property(
  "x-lazy: a card is revealed once, only after it was observed near its scroller and before it left; its skeleton takes the last height measured for its widget; one observer per scroller",
  fc.tuple(fc.constantFrom(1000, 100), fc.array(step, { maxLength: 40 })),
  ([placeHeight, steps]) => {
    world += 1;
    frames.clear();
    const place = node(null, "auto", placeHeight);
    const hosts = [0, 1].map(() => node(node(node(place, "visible", 0), "auto", 100), "visible", 0));
    const scroller = placeHeight > 500 ? place : null;
    const seen = [0, 0];
    const expected = [0, 0];
    const watches = new Map();
    const measures = new Map();
    const phase = new Map();
    const heights = new Map();
    const key = (number) => `w${world}-${number}`;
    const observing = (host) => intersecting.filter((observer) => observer.targets.has(host));
    const leave = (host) => {
      watches.get(host)?.disconnect();
      watches.delete(host);
      phase.delete(host);
    };
    return steps.every((action) => {
      const host = hosts[action.host];
      switch (action.kind) {
        case "watch":
          leave(host);
          watches.set(host, lazy.watch(host, () => (seen[action.host] += 1)));
          phase.set(host, "queued");
          return true;
        case "leave":
          leave(host);
          return observing(host).length === 0;
        case "frame": {
          const due = [...frames.values()];
          frames.clear();
          due.forEach((callback) => callback());
          for (const [waiting, now] of phase) if (now === "queued") phase.set(waiting, "observed");
          return hosts.every((one) => observing(one).length === (phase.get(one) === "observed" ? 1 : 0) && observing(one).every((observer) => observer.root === scroller));
        }
        case "near":
        case "far":
          observing(host).forEach((observer) => observer.callback([{ target: host, isIntersecting: action.kind === "near" }]));
          if (action.kind === "near" && phase.get(host) === "observed") {
            expected[action.host] += 1;
            phase.set(host, "revealed");
          }
          return isDeepStrictEqual(seen, expected) && observing(host).length === (phase.get(host) === "observed" ? 1 : 0);
        case "measure":
          measures.get(host)?.handle.disconnect();
          measures.set(host, { key: key(action.key), handle: lazy.measure(host, key(action.key)) });
          return true;
        case "unmeasure":
          measures.get(host)?.handle.disconnect();
          measures.delete(host);
          return !resizing.targets.has(host);
        case "resize":
          if (resizing.targets.has(host)) resizing.callback([{ target: host, borderBoxSize: [{ blockSize: action.size }] }]);
          if (measures.has(host) && action.size > 0) heights.set(measures.get(host).key, action.size);
          return true;
        case "reserve":
          lazy.reserve(host, key(action.key));
          return host.style.props.get("--w-lazy-size") === (heights.has(key(action.key)) ? `${heights.get(key(action.key))}px` : undefined);
      }
    }) && new Set(intersecting.filter((observer) => observer.root !== null).map((observer) => observer.root)).size === intersecting.filter((observer) => observer.root !== null).length;
  },
);

const failed = results.filter((ok) => !ok).length;
console.log(`${results.length - failed}/${results.length} properties hold`);
process.exit(failed === 0 ? 0 : 1);
