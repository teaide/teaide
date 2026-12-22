// The widget renderer under random trees and patch sequences (fast-check in headless Chrome): the shell's Widget module
// draws the tree the display channel patches (display.js copies only along the edits' paths, so unchanged subtrees keep
// their identity and their lazy nodes are skipped) next to the same tree drawn from scratch every step; the two DOMs
// must be equal after every frame, and from one patched frame to the next an item of a keyed list keeps its element when
// items move, come and go (a sequence's first tree is new, not a patch of the tree drawn before it).
// Usage: node render.mjs [build dir]. Needs $DARTEA (the renderer is compiled from test/e2e/render/Render.elm).
import "./lifetime.mjs";
import fc from "fast-check";
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { isDeepStrictEqual } from "node:util";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const runs = 60 * Math.max(1, Number(process.env.PBT_COUNT ?? 1));
const seed = Number(process.env.PBT_SEED ?? Date.now() % 2 ** 31);
console.log(`PBT_SEED=${seed}`);

const out = join(mkdtempSync(join(tmpdir(), "teaide-render-")), "render.js");
execFileSync(process.env.DARTEA ?? join(homedir(), "Home/dartea/_build/default/bin/main.exe"), ["make", "Render.elm", `--output=${out}`], { cwd: join(here, "render"), stdio: ["ignore", "ignore", "inherit"] });
const oracle = join(build, "test/pbt/oracle/oracle.exe");
const diffs = (pairs) =>
  pairs.length === 0
    ? []
    : execFileSync(oracle, { input: pairs.map(([old, fresh]) => JSON.stringify({ diff: [JSON.stringify(old), JSON.stringify(fresh)] })).join("\n") + "\n", encoding: "utf8" })
        .trim()
        .split("\n")
        .map((line) => JSON.parse(line).edits);

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
await page.setContent('<!doctype html><div id="main"></div>');
await page.addScriptTag({ content: readFileSync(out, "utf8") });
await page.addScriptTag({ path: join(build, "shell/www/host.js") });
await page.addScriptTag({ path: join(build, "shell/www/display.js") });
await page.evaluate(() => {
  window.app = Dartea.Render.init({ node: document.getElementById("main"), flags: { density: "roomy" } });
  window.painted = () => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)));
  window.keyedElements = () => {
    const found = new Map();
    for (const label of document.querySelectorAll("#patched .cds--type-heading-compact-01:first-child"))
      if (/^key-\d+$/.test(label.textContent)) found.set(label.textContent, [...(found.get(label.textContent) ?? []), label.parentElement]);
    return found;
  };
});

const word = fc.constantFrom("alpha", "beta", "gamma", "a longer phrase of words", "delta", "x");
const leaf = fc.oneof(
  fc.tuple(fc.constantFrom("Normal", "Muted", "Accent", "Good", "Attention", "Danger"), word).map(([tone, text]) => ["Text", tone, text]),
  word.map((text) => ["Heading", text]),
  word.map((text) => ["Label", text]),
  word.map((text) => ["Code", text]),
  fc.tuple(fc.constantFrom("Running", "Queued", "Done", "NeedsYou", "Failed", "Stopped"), word).map(([state, text]) => ["Status", state, text]),
  fc.tuple(fc.constantFrom("Red", "Blue", "Green", "Gray"), word).map(([color, label]) => ["Tag", { color, label }]),
);
const menuItem = fc.oneof(
  word.map((label) => ["Pressing", { label, onPress: ["Tell", 0] }]),
  fc.tuple(word, fc.oneof(word, fc.constantFrom("/abs/notes/a b.txt", "notes/\"quoted\".md", "dir/ünïcode.ml", ""))).map(([label, text]) => ["Copying", { label, text }]),
);
const menu = fc.array(menuItem, { maxLength: 6 }).map((items) => ["OverflowMenu", items]);
const { widget } = fc.letrec((tie) => ({
  widget: fc.oneof(
    { depthSize: "small", withCrossShrink: true },
    leaf,
    menu,
    fc.tuple(fc.constantFrom("Row", "Column"), fc.array(tie("widget"), { maxLength: 4 })).map(([direction, children]) => ["Stack", direction, children]),
    fc.array(tie("widget"), { maxLength: 3 }).map((children) => ["Tile", children]),
    fc.tuple(word, tie("widget")).map(([title, body]) => ["Card", { title, body, footer: [] }]),
    fc.array(fc.tuple(fc.integer({ min: 1, max: 16 }), tie("widget")), { maxLength: 3 }).map((cells) => ["Grid", cells.map(([span, body]) => ({ span, body }))]),
    fc.array(fc.array(fc.oneof(leaf, fc.array(leaf, { maxLength: 3 }).map((items) => ["Stack", "Row", items])), { minLength: 2, maxLength: 2 }), { maxLength: 4 }).map((rows) => ["Table", { columns: ["One", "Two"], rows }]),
    fc.tuple(word, word, fc.array(tie("widget"), { maxLength: 3 })).map(([title, subtitle, rest]) => ["Stack", "Column", [["PageHeader", { title, subtitle, actions: [] }], ...rest]]),
    fc.tuple(word, fc.array(tie("widget"), { maxLength: 3 })).map(([title, rest]) => ["Screen", { title, body: ["Stack", "Column", rest] }]),
  ),
}));
const item = (key, body) => ({ key, body: ["Stack", "Column", [["Label", key], body]] });
const keys = fc.uniqueArray(fc.integer({ min: 0, max: 30 }).map((n) => `key-${n}`), { maxLength: 8 });
const start = fc.tuple(keys, widget, fc.array(widget, { maxLength: 3 })).chain(([names, rest, more]) =>
  fc.tuple(fc.array(widget, { minLength: names.length, maxLength: names.length }), fc.constant(names), fc.constant(rest), fc.constant(more)).map(([bodies, names, rest, more]) => [
    "Stack",
    "Column",
    [["Keyed", names.map((name, at) => item(name, bodies[at]))], rest, ...more],
  ]),
);
const change = (tree) => {
  const items = tree[2][0][1];
  return fc.oneof(
    fc.tuple(fc.nat(), fc.nat()).map(([from, to]) => {
      if (items.length < 2) return tree;
      const moved = items.slice();
      moved.splice(to % moved.length, 0, ...moved.splice(from % moved.length, 1));
      return ["Stack", "Column", [["Keyed", moved], ...tree[2].slice(1)]];
    }),
    fc.tuple(fc.nat(), fc.integer({ min: 31, max: 60 }), widget).map(([at, n, body]) => {
      const name = `key-${n}`;
      if (items.some((each) => each.key === name)) return tree;
      const grown = items.slice();
      grown.splice(at % (grown.length + 1), 0, item(name, body));
      return ["Stack", "Column", [["Keyed", grown], ...tree[2].slice(1)]];
    }),
    fc.nat().map((at) => (items.length === 0 ? tree : ["Stack", "Column", [["Keyed", items.filter((_, index) => index !== at % items.length)], ...tree[2].slice(1)]])),
    fc.tuple(fc.nat(), widget).map(([at, body]) =>
      items.length === 0 ? tree : ["Stack", "Column", [["Keyed", items.map((each, index) => (index === at % items.length ? item(each.key, body) : each))], ...tree[2].slice(1)]],
    ),
    widget.map((rest) => ["Stack", "Column", [tree[2][0], rest, ...tree[2].slice(2)]]),
  );
};
const sequence = start.chain((first) =>
  fc.integer({ min: 1, max: 6 }).chain((length) =>
    Array.from({ length }).reduce((sofar) => sofar.chain((trees) => change(trees[trees.length - 1]).map((next) => [...trees, next])), fc.constant([first])),
  ),
);

let failures = 0;
let step = 0;
const check = async (name, arbitrary, predicate) => {
  const outcome = await fc.check(fc.asyncProperty(arbitrary, predicate), { numRuns: runs, seed });
  if (outcome.failed) failures += 1;
  console.log(outcome.failed ? `FAIL  ${name}\n${fc.defaultReportMessage(outcome)}` : `ok    ${name}`);
};

await check("a tree patched frame by frame draws the same DOM as the same tree drawn from scratch, keyed items keeping their elements", sequence, async (trees) => {
  const edits = diffs(trees.slice(1).map((tree, at) => [trees[at], tree]));
  const verdicts = await page.evaluate(
    async ({ trees, edits, from }) => {
      const found = [];
      let held = JSON.parse(JSON.stringify(trees[0]));
      for (let at = 0; at < trees.length; at++) {
        if (at > 0) held = TeaideDisplay.patched(held, JSON.parse(JSON.stringify(edits[at - 1])));
        const before = at === 0 ? new Map() : window.keyedElements();
        app.ports.trees.send({ step: from + at, patched: held, fresh: JSON.parse(JSON.stringify(trees[at])) });
        await window.painted();
        const after = window.keyedElements();
        const kept = [...after].filter(([key]) => before.has(key)).every(([key, elements]) => elements.every((element, copy) => before.get(key)[copy] === element));
        const patchedHtml = document.getElementById("patched").innerHTML;
        const freshHtml = document.getElementById("fresh").innerHTML;
        found.push({ same: patchedHtml === freshHtml, kept, patchedHtml: patchedHtml.slice(0, 400), freshHtml: freshHtml.slice(0, 400) });
      }
      return found;
    },
    { trees, edits, from: step },
  );
  step += trees.length + 1;
  const bad = verdicts.find((verdict) => !verdict.same || !verdict.kept);
  if (bad !== undefined) console.log(JSON.stringify(bad));
  return bad === undefined;
});

await check(
  "any widget tree, a screen with a page header included, draws node by node exactly as it draws whole, also lifted into a dock (peeked, without its first part)",
  fc.array(fc.oneof(widget, fc.tuple(word, word, fc.array(widget, { maxLength: 4 })).map(([title, subtitle, rest]) => ["Screen", { title, body: ["Stack", "Column", [["PageHeader", { title, subtitle, actions: [] }], ...rest]] }])), { minLength: 1, maxLength: 4 }),
  async (trees) => {
    const edits = diffs(trees.slice(1).map((tree, at) => [trees[at], tree]));
    const same = await page.evaluate(
      async ({ trees, edits, from }) => {
        let held = JSON.parse(JSON.stringify(trees[0]));
        const found = [];
        for (let at = 0; at < trees.length; at++) {
          if (at > 0) held = TeaideDisplay.patched(held, JSON.parse(JSON.stringify(edits[at - 1])));
          app.ports.trees.send({ step: from + at, patched: held, fresh: JSON.parse(JSON.stringify(trees[at])) });
          await window.painted();
          found.push(
            document.getElementById("patched").innerHTML === document.getElementById("fresh").innerHTML &&
              document.getElementById("rooted").innerHTML === document.getElementById("rooted-whole").innerHTML,
          );
        }
        return found;
      },
      { trees, edits, from: step },
    );
    step += trees.length + 1;
    return same.every(Boolean);
  },
);

await check("applying the display channel's edits gives the tree the core drew", sequence, async (trees) => {
  const edits = diffs(trees.slice(1).map((tree, at) => [trees[at], tree]));
  const ends = await page.evaluate(
    ({ trees, edits }) => edits.reduce((held, edit) => TeaideDisplay.patched(held, edit), JSON.parse(JSON.stringify(trees[0]))),
    { trees, edits },
  );
  return isDeepStrictEqual(ends, trees[trees.length - 1]);
});

await check("a change inside one keyed item mutates only that item's elements", fc.tuple(start, fc.nat(), widget), async ([tree, at, body]) => {
  const items = tree[2][0][1];
  if (items.length === 0) return true;
  const index = at % items.length;
  const next = ["Stack", "Column", [["Keyed", items.map((each, place) => (place === index ? item(each.key, body) : each))], ...tree[2].slice(1)]];
  const [edits] = diffs([[tree, next]]);
  const outside = await page.evaluate(
    async ({ tree, edits, key, from }) => {
      const held = JSON.parse(JSON.stringify(tree));
      app.ports.trees.send({ step: from, patched: held, fresh: held });
      await window.painted();
      const targets = window.keyedElements().get(key) ?? [];
      const records = [];
      const observer = new MutationObserver((found) => records.push(...found));
      observer.observe(document.getElementById("patched"), { childList: true, subtree: true, attributes: true, characterData: true });
      app.ports.trees.send({ step: from, patched: TeaideDisplay.patched(held, edits), fresh: held });
      await window.painted();
      observer.disconnect();
      return records.filter((record) => !targets.some((target) => target.contains(record.target) || record.target === target.parentNode)).map((record) => `${record.type} ${record.target.nodeName}`);
    },
    { tree, edits, key: items[index].key, from: step },
  );
  step += 1;
  if (outside.length > 0) console.log(outside.slice(0, 5).join(", "));
  return outside.length === 0;
});

await check("an overflow menu draws its entries in order; a copy entry carries its text for the clipboard, a pressing entry none", menu, async (tree) => {
  const drawn = await page.evaluate(
    async ({ tree, from }) => {
      app.ports.trees.send({ step: from, patched: JSON.parse(JSON.stringify(tree)), fresh: null });
      await window.painted();
      return [...document.querySelectorAll("#patched cds-overflow-menu")].map((menu) =>
        [...menu.querySelectorAll(":scope > cds-menu > cds-menu-item")].map((item) => ({ label: item.getAttribute("label"), copy: item.hasAttribute("data-copy") ? item.dataset.copy : null })),
      );
    },
    { tree, from: step },
  );
  step += 1;
  const wanted = tree[1].map(([kind, entry]) => ({ label: entry.label, copy: kind === "Copying" ? entry.text : null }));
  const ok = drawn.length > 0 && drawn.every((items) => isDeepStrictEqual(items, wanted));
  if (!ok) console.log(JSON.stringify({ drawn, wanted }));
  return ok;
});

{
  const big = ["Stack", "Column", [["Keyed", Array.from({ length: 150 }, (_, n) => item(`key-${n}`, ["Stack", "Row", [["Text", "Normal", `row ${n}`], ["Table", { columns: ["One", "Two"], rows: Array.from({ length: 5 }, (_, r) => [["Text", "Muted", `cell ${n}.${r}`], ["Status", "Done", "ok"]]) }]]]))]]];
  const next = JSON.parse(JSON.stringify(big));
  next[2][0][1][75].body[2][1][2][0][2] = "row 75 changed";
  const [edits] = diffs([[big, next]]);
  const cdp = await page.context().newCDPSession(page);
  await cdp.send("Performance.enable");
  const scripted = async () => 1000 * (await cdp.send("Performance.getMetrics")).metrics.find((metric) => metric.name === "ScriptDuration").value;
  const timings = [];
  for (let round = 0; round < 7; round++) {
    await page.evaluate(async ({ big, from }) => {
      window.held = JSON.parse(JSON.stringify(big));
      app.ports.trees.send({ step: from, patched: window.held, fresh: null });
      await window.painted();
    }, { big, from: step });
    const before = await scripted();
    await page.evaluate(async (edits) => {
      app.ports.trees.send({ step: -1, patched: TeaideDisplay.patched(window.held, edits), fresh: null });
      await window.painted();
    }, edits);
    timings.push((await scripted()) - before);
    step += 1;
  }
  const whole = [];
  for (let round = 0; round < 3; round++) {
    const before = await scripted();
    await page.evaluate(async ({ big, from }) => {
      app.ports.trees.send({ step: from, patched: JSON.parse(JSON.stringify(big)), fresh: null });
      await window.painted();
    }, { big, from: step });
    whole.push((await scripted()) - before);
    step += 1;
  }
  const median = (values) => [...values].sort((a, b) => a - b)[Math.floor(values.length / 2)];
  console.log(`one leaf of a 150-item widget (~${JSON.stringify(big).length} bytes): script ${median(timings).toFixed(2)} ms median (${timings.map((t) => t.toFixed(1)).join(", ")}); the whole tree new: ${median(whole).toFixed(2)} ms`);
  const ok = median(timings) <= 1;
  if (!ok) failures += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  one leaf of one widget changes: render work <= 1 ms — ${median(timings).toFixed(2)} ms`);
}

// A pack's dock: widgets made for pages drawn Dense (xs rows, empty states as text, toolbars) in a .wb-view of any width from 16 rem
// (a dock narrower than its 17 rem default) to 45 rem, with tables of up to three columns of paths, tags, links and row actions, with Carbon's kit and the shell's styles: every table row is drawn, nothing scrolls
// sideways but a table inside its own box (its cells never wrap; decisions.md, dock-aware widgets), no box reaches past
// either edge of the dock and no line of text past its end, a table's content counting only as far as its box shows it
// (os.md 4.2, the container queries of the docks).
{
  const dock = await browser.newPage();
  dock.on("pageerror", (error) => errors.push(String(error)));
  await dock.setContent('<!doctype html><html><body style="margin:0"><div class="wb" style="position:static;display:block"><div id="dock" style="block-size:900px"><div id="main"></div></div></div></body></html>');
  for (const sheet of ["kit.css", "shell.css", "workbench.css"]) await dock.addStyleTag({ content: readFileSync(join(build, "shell/www", sheet), "utf8") });
  await dock.addScriptTag({ content: readFileSync(join(build, "shell/www/kit.js"), "utf8"), type: "module" });
  await dock.addScriptTag({ content: readFileSync(out, "utf8") });
  await dock.waitForFunction(() => !!customElements.get("cds-table") && !!customElements.get("cds-icon-button"), null, { timeout: 30000 });
  await dock.evaluate(() => {
    window.app = Dartea.Render.init({ node: document.getElementById("main"), flags: { density: "dense" } });
    window.painted = () => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(() => requestAnimationFrame(done))));
  });
  const text = fc.constantFrom("README.md", "x", "Stage", "app/(dashboard)/dashboard/settings/loading.tsx", "lib/a-very-long-file-name-without-any-break.ts", "a phrase of several words that wraps in a narrow dock", "+24 −1");
  const cell = fc.oneof(
    text.map((label) => ["Text", "Normal", label]),
    text.map((label) => ["Link", { label }]),
    fc.constantFrom("U", "M", "A", "D", "+24 −1").map((label) => ["Tag", { color: "Gray", label }]),
    fc.constantFrom("Stage", "Discard", "Dismiss").map((label) => ["IconButton", { icon: "AddIcon", label, run: ["Tell", 0] }]),
    fc.constantFrom("Open", "Push").map((label) => ["Button", { label, tone: "Muted" }]),
    fc.array(fc.constantFrom("Stage", "Discard"), { minLength: 1, maxLength: 2 }).map((labels) => ["Stack", "Row", labels.map((label) => ["IconButton", { icon: "RevertIcon", label, run: ["Tell", 0] }])]),
  );
  const table = fc.integer({ min: 2, max: 3 }).chain((width) =>
    fc.tuple(fc.array(fc.constantFrom("File", "", "Status", "Duration"), { minLength: width, maxLength: width }), fc.array(fc.array(cell, { minLength: width, maxLength: width }), { minLength: 1, maxLength: 8 })).map(([columns, rows]) => ["Table", { columns, rows }]),
  );
  const part = fc.oneof(
    table,
    fc.array(cell, { minLength: 1, maxLength: 6 }).map((items) => ["Stack", "Row", items]),
    fc.tuple(text, text).map(([title, body]) => ["EmptyState", { kind: "NoData", title, text: body, actions: [] }]),
    fc.tuple(table, table).map(([master, detail]) => ["Grid", [{ span: 6, body: master }, { span: 10, body: detail }]]),
    fc.array(fc.constantFrom("Acknowledge", "Resolve", "Open in Datadog", "Clone as draft"), { minLength: 1, maxLength: 6 }).map((labels) => ["Toolbar", labels.map((label) => ["Button", { label, tone: "Muted" }])]),
  );
  const docked = fc.array(part, { minLength: 1, maxLength: 4 }).map((parts) => ["Stack", "Column", parts]);
  const rowsOf = (node) =>
    Array.isArray(node)
      ? node[0] === "Table"
        ? node[1].rows.length
        : node.reduce((sum, child) => sum + rowsOf(child), 0)
      : node !== null && typeof node === "object"
        ? Object.values(node).reduce((sum, value) => sum + rowsOf(value), 0)
        : 0;
  await check("a widget made for a page, drawn Dense in a dock of any width, draws every row and nothing but a table's own box scrolls sideways or reaches past the edge", fc.tuple(docked, fc.integer({ min: 256, max: 720 })), async ([tree, width]) => {
    const found = await dock.evaluate(
      async ({ tree, width, from }) => {
        const view = document.getElementById("dock");
        view.style.inlineSize = `${width}px`;
        app.ports.trees.send({ step: from, patched: tree, fresh: null });
        await window.painted();
        const { left: start, right: edge } = view.getBoundingClientRect();
        const surface = document.getElementById("patched").firstElementChild;
        const patched = surface.firstElementChild;
        const past = [];
        const shown = (element, box) => {
          const table = element.parentElement?.closest("cds-table");
          if (!table) return box;
          const clip = table.getBoundingClientRect();
          return { width: Math.min(box.right, clip.right) - Math.max(box.left, clip.left), left: Math.max(box.left, clip.left), right: Math.min(box.right, clip.right) };
        };
        for (const element of patched.querySelectorAll("*")) {
          const box = shown(element, element.getBoundingClientRect());
          if (box.width > 0 && (box.right > edge + 1 || box.left < start - 1)) past.push(`${element.localName}.${String(element.className).split(" ")[0]} spans ${Math.round(box.left)} to ${Math.round(box.right)}`);
        }
        const walker = document.createTreeWalker(patched, NodeFilter.SHOW_TEXT);
        for (let node = walker.nextNode(); node; node = walker.nextNode()) {
          if (!node.textContent.trim()) continue;
          const range = document.createRange();
          range.selectNodeContents(node);
          for (const rect of [...range.getClientRects()].map((rect) => shown(node, rect))) if (rect.width > 0 && rect.right > edge + 1) past.push(`text "${node.textContent.trim().slice(0, 30)}" ends at ${Math.round(rect.right)}`);
        }
        return { past: past.slice(0, 4), sideways: view.scrollWidth > view.clientWidth + 1 || surface.scrollWidth > surface.clientWidth + 1, rows: patched.querySelectorAll("cds-table-row").length };
      },
      { tree, width, from: step },
    );
    step += 1;
    const ok = found.past.length === 0 && !found.sideways && found.rows === rowsOf(tree);
    if (!ok) console.log(JSON.stringify({ width, ...found, expected: rowsOf(tree) }));
    return ok;
  });

  // A screen opened as a document draws its page header Dense, as a bar under the tab that names the screen: the
  // header's own title when it says more than the screen's, what it says, every action as an sm button; no page header
  // and no bar when it would be empty.
  const screenTitle = fc.constantFrom("GitHub", "PR review", "Gallery");
  const action = fc.tuple(fc.constantFrom("Run all", "Replace all", "New issue", "Close pull request", "x"), fc.constantFrom("Muted", "Accent", "Danger")).map(([label, tone]) => ["Button", { label, tone }]);
  const header = fc.record({
    title: fc.constantFrom("", "GitHub", "PR review", "taxonomy-team/taxonomy", "Posts API: read author_id with a fallback #92 and a title long enough to need an ellipsis in a narrow document"),
    subtitle: fc.constantFrom("", "Open, merged and closed pull requests", "57 results in 24 files", "x"),
    actions: fc.uniqueArray(action, { maxLength: 4, selector: ([, { label }]) => label }),
  });
  await check("a screen opened as a pack document keeps its page header's title when it says more than the screen's, what it says and every action as sm buttons, in a bar that fits a document of any width and is not drawn empty", fc.tuple(screenTitle, header, fc.array(part, { maxLength: 2 }), fc.integer({ min: 256, max: 1200 })), async ([title, said, rest, width]) => {
    const tree = ["Screen", { title, body: ["Stack", "Column", [["PageHeader", said], ["Text", "Normal", "body"], ...rest]] }];
    const found = await dock.evaluate(
      async ({ tree, width, from }) => {
        const view = document.getElementById("dock");
        view.style.inlineSize = `${width}px`;
        app.ports.trees.send({ step: from, patched: tree, fresh: null });
        await window.painted();
        const page = document.querySelector("#patched .w-page");
        const bar = page?.querySelector(":scope > .w-page-bar") ?? null;
        const edge = view.getBoundingClientRect().right;
        return {
          header: !!page?.querySelector(".cds--page-header"),
          bar: bar !== null,
          named: bar?.querySelector(".w-page-bar-title")?.textContent ?? null,
          said: bar?.querySelector(".w-page-bar-said")?.textContent ?? null,
          buttons: [...(bar?.querySelectorAll(".w-page-bar-actions cds-button") ?? [])].map((button) => [button.textContent.trim(), button.getAttribute("size")]),
          past: [...(bar?.querySelectorAll("*") ?? [])].filter((element) => element.getBoundingClientRect().right > edge + 1).length,
        };
      },
      { tree, width, from: step },
    );
    step += 1;
    const named = said.title !== "" && said.title !== title ? said.title : null;
    const drawn = named !== null || said.subtitle !== "" || said.actions.length > 0;
    const ok =
      !found.header &&
      (drawn
        ? found.bar && found.named === named && found.said === said.subtitle && JSON.stringify(found.buttons) === JSON.stringify(said.actions.map(([, { label }]) => [label, "sm"])) && found.past === 0
        : !found.bar);
    if (!ok) console.log(JSON.stringify({ title, said, width, found }));
    return ok;
  });
  await dock.close();
}

console.log(errors.length === 0 ? "ok    no page errors" : `FAIL  page errors: ${errors.slice(0, 3).join(" | ")}`);
await browser.close();
process.exit(failures === 0 && errors.length === 0 ? 0 : 1);
