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
    contents: `export { offsetOf, placeOf, lineBreakOf, textOf } from "./editor.js"; export { EditorState } from "@codemirror/state"; export * as Y from "yjs";`,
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
