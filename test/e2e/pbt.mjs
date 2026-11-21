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

const displaySource = readFileSync(join(root, "shell/www/display.js"), "utf8");
const elementAt = displaySource.indexOf("\ncustomElements.define(");
if (elementAt < 0) throw new Error("display.js no longer defines x-surface after TeaideDisplay");
const display = () => new Function(`${displaySource.slice(0, elementAt)}\nreturn globalThis.TeaideDisplay;`)();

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
        ? fc.tuple(...value.map(mutated), fc.array(fc.tuple(fc.nat(value.length), tree), { maxLength: 2 }), fc.array(fc.nat(Math.max(0, value.length - 1)), { maxLength: 2 }), fc.option(fc.tuple(fc.nat(Math.max(0, value.length - 1)), fc.nat(Math.max(0, value.length - 1)))))
            .map(([...parts]) => {
              const inserts = parts[value.length];
              const drops = parts[value.length + 1];
              const move = parts[value.length + 2];
              const items = parts.slice(0, value.length).filter((_, index) => !drops.includes(index));
              for (const [at, item] of inserts) items.splice(Math.min(at, items.length), 0, item);
              if (move !== null && items.length > 1) items.splice(move[1] % items.length, 0, ...items.splice(move[0] % items.length, 1));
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
const history = (length) =>
  tree.chain((first) =>
    fc.array(fc.constant(null), { minLength: length, maxLength: length }).chain((slots) =>
      slots.reduce((sofar) => sofar.chain((trees) => mutated(trees[trees.length - 1]).map((next) => [...trees, normal(next)])), fc.constant([normal(first)])),
    ),
  );
const diffs = (pairs) => pairs.length === 0 ? [] : ask(...pairs.map(([old, fresh]) => ({ diff: [JSON.stringify(old), JSON.stringify(fresh)] }))).map((answer) => answer.edits);

property("display.js applying diff a b to a gives b, keys like __proto__ included", pair, ([old, fresh]) => {
  const [edits] = diffs([[old, fresh]]);
  const { patched } = display();
  const before = JSON.stringify(old);
  return isDeepStrictEqual(normal(patched(JSON.parse(before), edits)), fresh) && JSON.stringify(old) === before;
});

property("display.js keeps every object off the edits' paths: an unchanged subtree is the same object, so its lazy node is skipped", pair, ([old, fresh]) => {
  const [edits] = diffs([[old, fresh]]);
  const { patched } = display();
  const kept = new Set();
  const collect = (node) => {
    if (node !== null && typeof node === "object") {
      kept.add(node);
      for (const child of Object.values(node)) collect(child);
    }
  };
  collect(old);
  const touched = edits.map((edit) => JSON.stringify(edit.path).slice(0, -1));
  const allowed = (path) => {
    const written = JSON.stringify(path).slice(0, -1);
    return touched.some((prefix) => written.startsWith(prefix) || prefix.startsWith(written));
  };
  const walk = (node, path) => {
    if (node === null || typeof node !== "object") return true;
    if (!kept.has(node) && !allowed(path)) return false;
    return Object.entries(node).every(([name, child]) => walk(child, [...path, Array.isArray(node) ? Number(name) : name]));
  };
  return walk(patched(old, edits), []);
});

const surfaces = ["A", "B", "C"];
const play = fc
  .array(
    fc.oneof(
      { weight: 4, arbitrary: fc.record({ step: fc.constant("frame"), surface: fc.constantFrom(...surfaces), full: fc.boolean() }) },
      { weight: 2, arbitrary: fc.record({ step: fc.constant("tick") }) },
    ),
    { minLength: 1, maxLength: 24 },
  )
  .chain((steps) => {
    const counts = surfaces.map((surface) => steps.filter((step) => step.step === "frame" && step.surface === surface).length);
    return fc.tuple(fc.constant(steps), fc.tuple(...counts.map((count) => history(count))));
  });

property(
  "display.js hands Elm each changed surface once per animation frame, with its latest tree, and acknowledges just what it delivered on the next",
  play,
  ([steps, histories]) => {
    const scheduled = [];
    const sent = [];
    const delivered = [];
    const channel = display().create({ send: (command) => sent.push(command), deliver: (frames) => delivered.push(frames), frame: (callback) => scheduled.push(callback), soon: (callback) => callback() });
    const next = new Map(surfaces.map((surface) => [surface, 0]));
    const version = new Map();
    const latest = new Map();
    const needed = [];
    for (const step of steps)
      if (step.step === "frame") {
        const trees = histories[surfaces.indexOf(step.surface)];
        const at = next.get(step.surface);
        next.set(step.surface, at + 1);
        if (at > 0 && !step.full) needed.push([trees[at], trees[at + 1]]);
      }
    const answers = diffs(needed);
    next.forEach((_, surface) => next.set(surface, 0));
    let ok = true;
    const tick = () => {
      const due = scheduled.splice(0);
      const before = delivered.length;
      due.forEach((callback) => callback());
      for (const frames of delivered.slice(before)) {
        const named = frames.map((frame) => frame.surface);
        if (new Set(named).size !== named.length) ok = false;
        for (const frame of frames) if (!isDeepStrictEqual(normal(frame.tree), latest.get(frame.surface))) ok = false;
      }
    };
    for (const step of steps) {
      if (step.step === "tick") {
        tick();
        continue;
      }
      const trees = histories[surfaces.indexOf(step.surface)];
      const at = next.get(step.surface);
      next.set(step.surface, at + 1);
      const fresh = trees[at + 1];
      const base = at > 0 && !step.full ? version.get(step.surface) : 0;
      const edits = base === 0 ? [{ path: [], set: JSON.parse(JSON.stringify(fresh)) }] : answers.shift();
      const stamp = (version.get(step.surface) ?? 0) + 1;
      version.set(step.surface, stamp);
      latest.set(step.surface, fresh);
      channel.received({ surface: step.surface, version: stamp, base, edits: JSON.parse(JSON.stringify(edits)) });
    }
    tick();
    tick();
    const acked = new Map();
    for (const command of sent) if (command.kind === "display.acks") for (const { surface, version: painted } of command.payload.acks) acked.set(surface, painted);
    const lastDelivered = new Map();
    for (const frames of delivered) for (const frame of frames) lastDelivered.set(frame.surface, normal(frame.tree));
    return (
      ok &&
      sent.every((command) => command.kind === "display.acks") &&
      [...latest].every(([surface, fresh]) => isDeepStrictEqual(lastDelivered.get(surface), fresh) && acked.get(surface) === version.get(surface))
    );
  },
);

property("display.js asks for a full frame instead of applying one whose base it does not hold", fc.tuple(tree, fc.integer({ min: 2, max: 9 })), ([first, base]) => {
  const sent = [];
  const scheduled = [];
  const channel = display().create({ send: (command) => sent.push(command), deliver: () => {}, frame: (callback) => scheduled.push(callback), soon: (callback) => callback() });
  channel.received({ surface: "A", version: 1, base: 0, edits: [{ path: [], set: normal(first) }] });
  channel.received({ surface: "A", version: base + 1, base, edits: [{ path: [], set: 1 }] });
  return (
    isDeepStrictEqual(normal(channel.held.get("A").tree), normal(first)) &&
    channel.held.get("A").version === 1 &&
    sent.some((command) => command.kind === "display.attach" && command.payload.surfaces[0].surface === "A" && command.payload.surfaces[0].have === 1)
  );
});

property(
  "a surface is reported shown exactly while some marker of it is in the document, once per change",
  fc.array(fc.tuple(fc.constantFrom(...surfaces), fc.constantFrom("mount", "unmount"), fc.boolean()), { maxLength: 40 }),
  (steps) => {
    const sent = [];
    const pending = [];
    const channel = display().create({ send: (command) => sent.push(command), deliver: () => {}, frame: () => {}, soon: (callback) => pending.push(callback) });
    const mounted = new Map(surfaces.map((surface) => [surface, 0]));
    const told = new Map();
    let ok = true;
    const settle = () => {
      pending.splice(0).forEach((callback) => callback());
      for (const command of sent.splice(0)) {
        const { surface, visibility } = command.payload;
        if (told.get(surface) === visibility.tag) ok = false;
        told.set(surface, visibility.tag);
      }
      for (const surface of surfaces) if ((told.get(surface) ?? "hidden") !== (mounted.get(surface) > 0 ? "shown" : "hidden")) ok = false;
    };
    for (const [surface, change, flush] of steps) {
      if (change === "unmount" && mounted.get(surface) === 0) continue;
      mounted.set(surface, mounted.get(surface) + (change === "mount" ? 1 : -1));
      channel[change](surface);
      if (flush) settle();
    }
    settle();
    return ok;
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
