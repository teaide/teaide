import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop, widgetSource } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, existsSync, readFileSync, writeFileSync, rmdirSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
const budget = (name, measured, limit) => check(`${name} < ${limit} ms`, measured !== null && measured < limit, measured === null ? "not measured" : `${measured.toFixed(1)} ms`);

const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}
const modules = join(tmpdir(), "teaide-taxonomy-modules");
if (!existsSync(join(modules, "node_modules/typescript/package.json"))) {
  console.log("installing the taxonomy dependencies once into " + modules);
  mkdirSync(modules, { recursive: true });
  copyFileSync(join(source, "package.json"), join(modules, "package.json"));
  execFileSync("npm", ["install", "--no-audit", "--no-fund", "--ignore-scripts", "--legacy-peer-deps"], { cwd: modules, stdio: "ignore" });
}
const project = mkdtempSync(join(tmpdir(), "teaide-workbench-"));
rmdirSync(project);
execFileSync("git", ["clone", "-q", source, project]);
symlinkSync(join(modules, "node_modules"), join(project, "node_modules"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\nnode_modules\nlib/shapes.ts\n", { flag: "a" });
writeFileSync(
  join(project, "lib/shapes.ts"),
  "export interface Shape {\n  area(): number\n}\n\nexport class Square implements Shape {\n  constructor(private side: number) {}\n  area() {\n    return this.side * this.side\n  }\n}\n\nexport class Circle implements Shape {\n  constructor(private radius: number) {}\n  area() {\n    return Math.PI * this.radius * this.radius\n  }\n}\n\nexport const unit: Shape = new Square(1)\n",
);
const docs = "config/docs.ts";
const original = readFileSync(join(project, docs), "utf8");
const edited = original.replace('      title: "Documentation",\n      href: "/docs",', '      title: "Docs",\n      href: "/docs",').replace('          title: "Introduction",\n          href: "/docs",', '          title: "Introduction",\n          href: "/docs/introduction",');
writeFileSync(join(project, docs), edited);
mkdirSync(join(project, "widgets"));
for (const file of ["22-Changes.elm", "26-SourceControl.elm"]) writeFileSync(join(project, "widgets", file.replace(/^\d+-/, "")), widgetSource(root, file));

const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy" },
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1600, height: 1000 } });
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
const cdp = await page.context().newCDPSession(page);
console.log(`workspace: ${chrome.mode}`);
await page.goto(chrome.address(url));
await chrome.drawn(page);

const mod = process.platform === "darwin" ? "Meta" : "Control";
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const group = (number) => `#code .code-group[data-group="${number}"]`;
const editorsOf = (number) => (chrome.packed ? `#code .wb-layer [data-surface][data-group="${number}"]` : group(number));
const shownIn = (number) => `${editorsOf(number)} .code-editor:not([hidden])`;
const focusedGroup = () => page.evaluate(() => document.querySelector("#code .code-group-focused")?.dataset.group ?? "");
const groupCount = () => page.evaluate(() => document.querySelectorAll("#code .code-group").length);
const lineOf = (path, needle) => readFileSync(join(project, path), "utf8").split("\n").findIndex((line) => line.includes(needle)) + 1;
const inView = (selector, act, arg) =>
  page.evaluate(
    ({ selector, act, arg }) => {
      const content = document.querySelector(`${selector} .cm-merge-b .cm-content`) ?? document.querySelector(`${selector} .cm-content`);
      const view = content.cmTile.root.view;
      return new Function("view", "arg", act)(view, arg);
    },
    { selector, act, arg },
  );
const textOf = (selector) => inView(selector, "return view.state.doc.toString()");
const goTo = async (selector, line, column) => {
  await inView(
    selector,
    "const at = view.state.doc.line(arg.line).from + arg.column - 1; view.dispatch({ selection: { anchor: at }, scrollIntoView: true }); view.focus();",
    { line, column },
  );
};
const openFile = (path, line) =>
  page.evaluate(
    ({ path, line }) => document.querySelector("#code").dispatchEvent(new CustomEvent("teaide-open-file", { detail: { path, line, column: 1 }, bubbles: true })),
    { path, line },
  );
const palette = async (query) => {
  if (chrome.packed) return chrome.command(page, query);
  await page.mouse.click(800, 10);
  await page.keyboard.press(`${mod}+Shift+P`);
  await page.waitForSelector("#finder", { timeout: 5000 });
  await page.locator("#file-search input").fill(`>${query}`);
  await settled((query) => [...document.querySelectorAll("#finder [role=option]")].some((option) => option.innerText.includes(query)), query, 5000);
  await page.locator("#finder [role=option]", { hasText: query }).first().click();
  await settled(() => !document.querySelector("#finder"), null, 5000);
};
const crumbs = (number) => page.evaluate((selector) => [...document.querySelectorAll(`${selector} .code-crumbs cds-breadcrumb-item`)].map((item) => item.innerText.trim()), group(number));

const sorted = (values) => [...values].sort((a, b) => a - b);
const percentile = (values, p) => sorted(values)[Math.min(values.length - 1, Math.floor(values.length * p))];
const traced = async (text) => {
  await cdp.send("Tracing.start", { categories: "devtools.timeline,disabled-by-default-devtools.timeline", transferMode: "ReturnAsStream" });
  await page.keyboard.type(text, { delay: 40 });
  const complete = new Promise((r) => cdp.once("Tracing.tracingComplete", r));
  await cdp.send("Tracing.end");
  const { stream } = await complete;
  let raw = "";
  for (;;) {
    const { data, eof } = await cdp.send("IO.read", { handle: stream });
    raw += data;
    if (eof) break;
  }
  await cdp.send("IO.close", { handle: stream });
  const events = JSON.parse(raw).traceEvents ?? JSON.parse(raw);
  const main = events.find((event) => event.name === "thread_name" && event.args?.name === "CrRendererMain" && events.some((other) => other.tid === event.tid && other.name === "EventDispatch"));
  const onMain = events.filter((event) => main && event.pid === main.pid && event.tid === main.tid && event.ph === "X").sort((a, b) => a.ts - b.ts);
  const keydowns = onMain.filter((event) => event.name === "EventDispatch" && event.args?.data?.type === "keydown");
  const latencies = keydowns
    .map((keydown, index) => {
      const next = keydowns[index + 1]?.ts ?? Infinity;
      const input = onMain.filter((event) => event.name === "EventDispatch" && event.ts >= keydown.ts && event.ts < next && ["input", "textInput", "keypress", "beforeinput"].includes(event.args?.data?.type)).at(-1) ?? keydown;
      const paint = onMain.find((event) => (event.name === "Paint" || event.name === "PaintImage" || event.name === "Commit") && event.ts >= input.ts + input.dur);
      if (paint === undefined) return null;
      const end = paint.ts + paint.dur;
      const busy = onMain
        .filter((event) => event.name === "RunTask" && event.ts < end && event.ts + event.dur > keydown.ts)
        .reduce((total, event) => total + Math.min(end, event.ts + event.dur) - Math.max(keydown.ts, event.ts), 0);
      return { wall: (end - keydown.ts) / 1000, busy: busy / 1000 };
    })
    .filter((value) => value !== null);
  const result = { wall: latencies.map((value) => value.wall), busy: latencies.map((value) => value.busy) };
  console.log(`keystrokes traced: ${result.wall.length}, main-thread work p95 ${percentile(result.busy, 0.95)?.toFixed(2)} ms, max ${Math.max(...result.busy).toFixed(2)} ms; input to paint p50 ${percentile(result.wall, 0.5)?.toFixed(2)} ms, p95 ${percentile(result.wall, 0.95)?.toFixed(2)} ms`);
  return result;
};

check(
  "the Code screen is in the side navigation",
  await settled((packed) => (packed ? !!document.querySelector("#code .wb-editors") : [...document.querySelectorAll("cds-side-nav-link")].some((n) => n.innerText.trim() === "Code")), chrome.packed, 30000),
);
await chrome.go(page, "Code");
await openFile("lib/utils.ts", 1);
check("a file opens in the first editor group", await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("export function cn"), shownIn(1), 20000));

const formatLine = lineOf("lib/utils.ts", "export function formatDate");
await goTo(shownIn(1), formatLine + 2, 5);
check(
  "breadcrumbs show the path and the symbols around the cursor",
  await settled((selector) => {
    const items = [...document.querySelectorAll(`${selector} .code-crumbs cds-breadcrumb-item`)].map((item) => item.innerText.trim());
    return items[0] === "lib" && items[1] === "utils.ts" && items.includes("formatDate");
  }, group(1), 20000),
  JSON.stringify(await crumbs(1)),
);
await goTo(shownIn(1), 1, 1);
await goTo(shownIn(1), formatLine + 2, 5);
await settled((selector) => !!document.querySelector(`${selector} .code-crumbs .code-crumb-symbol`), group(1), 5000);
await inView(shownIn(1), "view.dispatch({ selection: { anchor: 0 } })");
await page.evaluate((selector) => [...document.querySelectorAll(`${selector} .code-crumbs .code-crumb-symbol`)].find((link) => link.textContent.trim() === "formatDate")?.click(), group(1));
check("a symbol crumb moves the cursor to the symbol", await settled((selector) => {
  const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
  return view.state.doc.lineAt(view.state.selection.main.head).text.includes("export function formatDate");
}, shownIn(1), 5000));
await page.evaluate((selector) => document.querySelector(`${selector} .code-crumbs .code-crumb-folder`)?.click(), group(1));
check("a folder crumb opens the palette on that folder", await settled(() => !!document.querySelector("#finder") && document.querySelector("#file-search")?.value === "lib/", null, 5000), await page.evaluate(() => document.querySelector("#file-search")?.value ?? "no palette"));
await page.keyboard.press("Escape");
await settled(() => !document.querySelector("#finder"), null, 5000);

check("inlay hints show the inferred return type", await settled((selector) => [...document.querySelectorAll(`${selector} .cm-teaide-hint`)].some((hint) => hint.textContent.includes(": string")), shownIn(1), 30000), await page.evaluate((selector) => [...document.querySelectorAll(`${selector} .cm-teaide-hint`)].map((hint) => hint.textContent).join(" | "), shownIn(1)));
check("semantic tokens mark functions and parameters", await settled((selector) => !!document.querySelector(`${selector} .cm-teaide-sem-function`) && !!document.querySelector(`${selector} .cm-teaide-sem-parameter`), shownIn(1), 20000));
const cnLine = lineOf("lib/utils.ts", "export function cn");
await goTo(shownIn(1), cnLine, 24);
check("document highlight marks the other occurrences of the symbol", await settled((selector) => document.querySelectorAll(`${selector} .cm-teaide-occurrence`).length >= 2, shownIn(1), 15000), String(await page.evaluate((selector) => document.querySelectorAll(`${selector} .cm-teaide-occurrence`).length, shownIn(1))));

const ranges = (selector) => inView(selector, "return view.state.selection.ranges.length");
await goTo(shownIn(1), cnLine, 24);
await page.keyboard.press(`${mod}+d`);
await page.keyboard.press(`${mod}+d`);
check("⌘D adds the next occurrence to the selection", (await ranges(shownIn(1))) === 2, String(await ranges(shownIn(1))));
await goTo(shownIn(1), cnLine, 24);
await page.keyboard.press(`${mod}+d`);
await page.keyboard.press(`${mod}+Shift+l`);
check("⌘⇧L selects all occurrences", (await ranges(shownIn(1))) === 2, String(await ranges(shownIn(1))));
await goTo(shownIn(1), cnLine, 1);
await page.keyboard.press(`${mod}+Alt+ArrowDown`);
check("⌥⌘↓ adds a cursor below", (await ranges(shownIn(1))) === 2, String(await ranges(shownIn(1))));
await page.keyboard.press("Escape");
await goTo(shownIn(1), cnLine, 1);
const below = await inView(shownIn(1), "const box = view.coordsAtPos(view.state.doc.line(arg).from + 2); return { x: box.left + 1, y: (box.top + box.bottom) / 2 };", cnLine + 4);
await page.keyboard.down("Alt");
await page.mouse.click(below.x, below.y);
await page.keyboard.up("Alt");
check("⌥-click adds a cursor", (await ranges(shownIn(1))) === 2, String(await ranges(shownIn(1))));
await page.keyboard.press("Escape");
const opening = readFileSync(join(project, "lib/utils.ts"), "utf8").split("\n")[cnLine - 1].indexOf("{") + 2;
await goTo(shownIn(1), cnLine, opening);
await palette("Go to the matching bracket");
check("go to matching bracket jumps to the closing brace", (await inView(shownIn(1), "return view.state.doc.lineAt(view.state.selection.main.head).text")) === "}", await inView(shownIn(1), "return view.state.doc.lineAt(view.state.selection.main.head).text"));
await palette("Fold all");
check("fold all folds the functions", await settled((selector) => document.querySelectorAll(`${selector} .cm-foldPlaceholder`).length >= 3, shownIn(1), 5000));
await palette("Unfold all");
check("unfold all opens them again", await settled((selector) => document.querySelectorAll(`${selector} .cm-foldPlaceholder`).length === 0, shownIn(1), 5000));

await goTo(shownIn(1), 1, 1);
const single = await traced("// typed into one view");
budget("keystroke to paint with every editor feature on, main-thread work of the slowest keystroke", single.busy.length > 0 ? Math.max(...single.busy) : null, 16);
budget("keystroke to paint with every editor feature on, input to painted frame (p95)", percentile(single.wall, 0.95) ?? null, 16);
await inView(shownIn(1), "const text = view.state.doc.toString(); view.dispatch({ changes: { from: text.indexOf(arg), to: text.indexOf(arg) + arg.length } })", "// typed into one view");
await goTo(shownIn(1), cnLine, 1);
await page.keyboard.press(`${mod}+Backslash`);
check("⌘\\ splits the editor right into a second group", await settled(() => document.querySelectorAll("#code .code-groups-beside > .code-group").length === 2, null, 5000), String(await groupCount()));
check("the new group shows the same file and has the focus", (await focusedGroup()) === "2" && (await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("export function cn"), shownIn(2), 15000)));
await goTo(shownIn(2), 1, 1);
await page.keyboard.type("// shared buffer\n");
check("an edit in one group shows in the other: one buffer", await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("// shared buffer"), shownIn(1), 5000));
check("both tabs are marked unsaved", await settled(() => document.querySelectorAll('#code cds-tab[value="lib/utils.ts"] .code-dirty').length === 2, null, 5000));

const split = await traced("// typed into a split view of one buffer");
check("every keystroke in the split view was traced to a paint", split.wall.length >= 30, String(split.wall.length));
budget("keystroke to paint with two views of one buffer, main-thread work of the slowest keystroke", split.busy.length > 0 ? Math.max(...split.busy) : null, 16);
budget("keystroke to paint with two views of one buffer, input to painted frame (p95)", percentile(split.wall, 0.95) ?? null, 16);
check("the other group follows every keystroke", await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("// typed into a split view of one buffer"), shownIn(1), 5000));
await inView(
  shownIn(2),
  "const text = view.state.doc.toString(); view.dispatch({ changes: arg.map((piece) => ({ from: text.indexOf(piece), to: text.indexOf(piece) + piece.length })) })",
  ["// shared buffer\n", "// typed into a split view of one buffer"],
);
check("taking the edits back leaves both views clean", await settled(() => document.querySelectorAll('#code cds-tab[value="lib/utils.ts"] .code-dirty').length === 0, null, 5000) && !(await textOf(shownIn(1))).includes("shared buffer"));

await page.keyboard.press(`${mod}+1`);
check("⌘1 focuses the first group", await settled(() => document.querySelector("#code .code-group-focused")?.dataset.group === "1", null, 5000), await focusedGroup());
await page.keyboard.press(`${mod}+2`);
check("⌘2 focuses the second group", await settled(() => document.querySelector("#code .code-group-focused")?.dataset.group === "2", null, 5000), await focusedGroup());
await page.keyboard.press(`${mod}+1`);
await settled(() => document.querySelector("#code .code-group-focused")?.dataset.group === "1", null, 5000);
await openFile("components/ui/button.tsx", 1);
await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("buttonVariants"), shownIn(1), 15000);
await goTo(shownIn(1), 1, 1);
await page.keyboard.press("Control+Meta+ArrowRight");
check(
  "⌃⌘→ moves the editor into the next group",
  await settled(
    (groups) => !!document.querySelector(`${groups[1]} cds-tab[value="components/ui/button.tsx"]`) && !document.querySelector(`${groups[0]} cds-tab[value="components/ui/button.tsx"]`) && document.querySelector("#code .code-group-focused")?.dataset.group === "2",
    [group(1), group(2)],
    5000,
  ),
);
check("the moved editor shows its file in the new group", await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("buttonVariants"), shownIn(2), 15000));
await palette("Split the editor down");
check("split down stacks the groups", await settled(() => document.querySelectorAll("#code .code-groups-below > .code-group").length === 3, null, 5000), String(await groupCount()));
if (shots) await page.screenshot({ path: join(shots, "workbench-groups.png") });
await page.locator(`${group(3)} cds-tab[value="components/ui/button.tsx"]`).evaluate((tab) => tab.shadowRoot.querySelector(".cds--tabs__nav-item--close").click());
check("closing the last tab of a group closes the group", await settled(() => document.querySelectorAll("#code .code-group").length === 2, null, 5000), String(await groupCount()));

await page.keyboard.press(`${mod}+2`);
await settled(() => document.querySelector("#code .code-group-focused")?.dataset.group === "2", null, 5000);
const usage = lineOf("components/ui/button.tsx", "cn(buttonVariants");
const usageColumn = readFileSync(join(project, "components/ui/button.tsx"), "utf8").split("\n")[usage - 1].indexOf("cn(") + 2;
await goTo(shownIn(2), usage, usageColumn);
await page.keyboard.press("Alt+F12");
check(
  "⌥F12 peeks the definition inline",
  await settled((selector) => /Definition · lib\/utils\.ts:6/.test(document.querySelector(`${selector} .cm-teaide-peek-title`)?.textContent ?? "") && (document.querySelector(`${selector} .cm-teaide-peek-code .cm-content`)?.innerText ?? "").includes("export function cn"), shownIn(2), 20000),
  await page.evaluate((selector) => document.querySelector(`${selector} .cm-teaide-peek`)?.innerText.slice(0, 200) ?? "no peek", shownIn(2)),
);
if (shots) await page.screenshot({ path: join(shots, "workbench-peek.png") });
await goTo(shownIn(2), usage, usageColumn);
await page.keyboard.press("Escape");
check("Escape closes the peek", await settled((selector) => !document.querySelector(`${selector} .cm-teaide-peek`), shownIn(2), 5000));
await goTo(shownIn(2), usage, usageColumn);
await page.keyboard.press("Shift+Alt+F12");
check("⇧⌥F12 peeks the references with a list of places", await settled((selector) => document.querySelectorAll(`${selector} .cm-teaide-peek-list cds-contained-list-item`).length >= 5, shownIn(2), 20000));
await page.locator(`${shownIn(2)} .cm-teaide-peek-list cds-contained-list-item`, { hasText: "components/ui/toast.tsx" }).first().click();
check("picking a place shows it in the peek", await settled((selector) => /References · components\/ui\/toast\.tsx/.test(document.querySelector(`${selector} .cm-teaide-peek-title`)?.textContent ?? ""), shownIn(2), 5000));
await page.locator(`${shownIn(2)} .cm-teaide-peek-open`).click();
check("Open in the peek opens the place", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "components/ui/toast.tsx", null, 10000));

await openFile("components/ui/button.tsx", usage);
await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("buttonVariants"), shownIn(2), 15000);
await goTo(shownIn(2), usage, usageColumn);
await palette("Go to implementations");
check("go to implementations opens the one implementation", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "lib/utils.ts", null, 15000));
await openFile("lib/shapes.ts", 19);
await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("export const unit"), shownIn(2), 15000);
await goTo(shownIn(2), 19, 15);
await palette("Go to type definition");
check("go to type definition reaches the interface of the constant", await settled((selector) => {
  const view = document.querySelector(`${selector} .cm-content`)?.cmTile.root.view;
  return !!view && view.state.doc.lineAt(view.state.selection.main.head).text.startsWith("export interface Shape");
}, shownIn(2), 15000));
await goTo(shownIn(2), 2, 4);
await page.keyboard.press(`${mod}+F12`);
check("⌘F12 on an interface method peeks its two implementations", await settled((selector) => /Implementations/.test(document.querySelector(`${selector} .cm-teaide-peek-title`)?.textContent ?? "") && document.querySelectorAll(`${selector} .cm-teaide-peek-list cds-contained-list-item`).length === 2, shownIn(2), 15000));
await page.keyboard.press("Escape");
const form = "components/user-auth-form.tsx";
await openFile(form, 1);
await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("UserAuthForm"), shownIn(2), 15000);
const deep = lineOf(form, "<Icons.spinner") || 90;
await inView(shownIn(2), "view.dispatch({ effects: (view.constructor.scrollIntoView)(view.state.doc.line(arg).from, { y: 'start' }) })", deep);
check("sticky scroll pins the enclosing function above a deep line", await settled((selector) => [...document.querySelectorAll(`${selector} .cm-teaide-sticky-line`)].some((line) => line.textContent.includes("export function UserAuthForm")), shownIn(2), 5000), await page.evaluate((selector) => document.querySelector(`${selector} .cm-teaide-sticky`)?.innerText ?? "none", shownIn(2)));
if (shots) await page.screenshot({ path: join(shots, "workbench-sticky.png") });
await page.locator(`${shownIn(2)} .cm-teaide-sticky-line`, { hasText: "export function UserAuthForm" }).click();
check("clicking a sticky line goes to it", await settled((selector) => {
  const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
  return view.state.doc.lineAt(view.state.selection.main.head).text.startsWith("export function UserAuthForm");
}, shownIn(2), 5000));

await openFile("lib/utils.ts", cnLine);
await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("export function cn"), shownIn(2), 15000);
await goTo(shownIn(2), cnLine, 18);
await page.keyboard.press("Shift+Alt+KeyH");
check("⇧⌥H shows the callers of cn in the Hierarchy pane", await settled(() => !!document.querySelector('#code-hierarchy cds-tree-node[label^="cn "]') && !!document.querySelector('#code-hierarchy cds-tree-node[label^="RootLayout"]'), null, 20000), await page.evaluate(() => document.querySelector("#code-side")?.outerHTML.replace(/<!---->/g, "").slice(0, 1500) ?? ""));
if (shots) await page.screenshot({ path: join(shots, "workbench-hierarchy.png") });
const caller = page.locator('#code-hierarchy cds-tree-node[label^="UserAuthForm"]').first();
await caller.evaluate((node) => node.shadowRoot.querySelector(".cds--tree-parent-node__toggle")?.click());
check("expanding a caller asks for its own callers", await settled(() => {
  const node = document.querySelector('#code-hierarchy cds-tree-node[label^="UserAuthForm"]');
  return !!node && [...node.querySelectorAll(":scope > cds-tree-node")].some((child) => !child.getAttribute("label").startsWith("…") && !child.getAttribute("label").startsWith("Asking"));
}, null, 20000), await page.evaluate(() => [...(document.querySelector('#code-hierarchy cds-tree-node[label^="UserAuthForm"]')?.children ?? [])].map((c) => c.getAttribute("label")).join(" | ")));
await goTo(shownIn(2), cnLine, 18);
await palette("Show call hierarchy: calls");
check("the outgoing calls of cn list clsx", await settled(() => !!document.querySelector('#code-hierarchy cds-tree-node[label^="clsx"]'), null, 20000));
await goTo(shownIn(2), cnLine, 18);
await palette("Show type hierarchy: supertypes");
check("a language server without type hierarchies says so", await settled(() => /cannot show this hierarchy/.test(document.querySelector("#code-hierarchy-problem")?.getAttribute("subtitle") ?? ""), null, 15000));

const errorsBefore = errors.length;
await inView(shownIn(2), "view.dispatch({ selection: { anchor: view.state.doc.length } }); view.focus();");
await page.keyboard.press("Enter");
await page.keyboard.type("// typed at the end, then taken back", { delay: 10 });
const typedAt = await inView(shownIn(2), "const box = view.coordsAtPos(view.state.doc.length - 4); return { x: box.left, y: (box.top + box.bottom) / 2 };");
await page.mouse.move(typedAt.x, typedAt.y);
await inView(
  shownIn(2),
  "const held = { metaKey: arg === 'Meta', ctrlKey: arg === 'Control' }; window.dispatchEvent(new KeyboardEvent('keydown', { key: arg, ...held })); view.contentDOM.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', code: 'KeyZ', keyCode: 90, ...held, bubbles: true, cancelable: true }));",
  mod,
);
await page.waitForTimeout(300);
await page.evaluate((key) => window.dispatchEvent(new KeyboardEvent("keyup", { key })), mod);
check(
  "⌘ pressed over typed text that the undo takes away asks nothing past the end of the document",
  errors.length === errorsBefore && !(await textOf(shownIn(2))).includes("taken back"),
  JSON.stringify(errors.slice(errorsBefore, errorsBefore + 2)),
);

if (chrome.packed) await page.locator("#command-centre").click();
else {
  await page.mouse.click(800, 10);
  await page.keyboard.press(`${mod}+Shift+P`);
}
await page.waitForSelector("#finder", { timeout: 5000 });
const tools =["lsp_inlay_hints", "lsp_semantic_tokens", "lsp_call_hierarchy", "lsp_type_hierarchy", "lsp_document_highlight", "lsp_type_definition", "lsp_implementation"];
const listed = [];
for (const tool of tools) {
  await page.locator("#file-search input").fill(`>${tool}`);
  if (await settled((tool) => [...document.querySelectorAll("#finder [role=option]")].some((option) => option.innerText.includes(tool)), tool, 10000)) listed.push(tool);
}
check("the palette lists every new lsp tool", listed.length === tools.length, JSON.stringify(listed));
await page.locator("#file-search input").fill(">lsp_call_hierarchy");
await settled(() => [...document.querySelectorAll("#finder [role=option]")].some((option) => option.innerText.includes("lsp_call_hierarchy")), null, 5000);
await page.keyboard.press("Enter");
await settled(() => document.querySelectorAll("#palette-tool [data-field]").length >= 4, null, 5000);
const filled = await page.evaluate(() => [...document.querySelectorAll("#palette-tool [data-field]")].map((node) => node.dataset.field));
check("lsp_call_hierarchy has a form from its schema", ["path", "line", "column", "direction"].every((name) => filled.includes(name)), JSON.stringify(filled));
await page.keyboard.press("Escape");
await settled(() => !document.querySelector("#finder") && !document.querySelector("#palette-tool"), null, 5000);
await page.keyboard.press("Escape");

await openFile(docs, 1);
await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("docsConfig"), shownIn(2), 15000);
await palette("Open changes against HEAD");
const diffEditor = `${editorsOf(2)} .code-editor[data-key="head:${docs}"]:not([hidden])`;
check("open changes against HEAD shows a side-by-side diff", await settled((selector) => !!document.querySelector(`${selector} .cm-mergeView`) && (document.querySelector(`${selector} .cm-merge-a .cm-content`)?.innerText ?? "").includes('title: "Documentation"') && (document.querySelector(`${selector} .cm-merge-b .cm-content`)?.innerText ?? "").includes('title: "Docs"'), diffEditor, 20000));
check("the diff marks the changed lines", await settled((selector) => document.querySelectorAll(`${selector} .cm-merge-b .cm-changedLine`).length >= 2, diffEditor, 5000));
check("each change has Stage and Revert", await settled((selector) => document.querySelectorAll(`${selector} .cm-teaide-chunk-stage`).length === 2, diffEditor, 10000), String(await page.evaluate((selector) => document.querySelectorAll(`${selector} .cm-teaide-chunk-stage`).length, diffEditor)));
if (shots) await page.screenshot({ path: join(shots, "workbench-diff.png") });
await page.locator(`${diffEditor} .code-diff-layout cds-content-switcher-item[value="inline"]`).click();
check("the inline toggle shows the diff in one editor", await settled((selector) => !document.querySelector(`${selector} .cm-mergeView`) && !!document.querySelector(`${selector} .cm-deletedChunk`), diffEditor, 10000));
await goTo(diffEditor, 1, 1);
await page.keyboard.press("F7");
check("F7 moves to the first change", (await inView(diffEditor, "return view.state.doc.lineAt(view.state.selection.main.head).number")) >= 5);
await page.locator(`${diffEditor} .cm-teaide-chunk-stage`).first().click();
check(
  "Stage on a change stages its hunk through git_stage_hunk",
  await (async () => {
    for (let attempt = 0; attempt < 50; attempt++) {
      if (execFileSync("git", ["diff", "--cached", "--name-only"], { cwd: project }).toString().includes(docs)) return true;
      await page.waitForTimeout(100);
    }
    return false;
  })(),
);
check("the staged change loses its Stage button", await settled((selector) => document.querySelectorAll(`${selector} .cm-teaide-chunk-stage`).length === 1, diffEditor, 10000));
await palette("Open changes against the index");
const indexEditor = `${editorsOf(2)} .code-editor[data-key="index:${docs}"]:not([hidden])`;
check("open changes against the index shows only the unstaged change", await settled((selector) => (document.querySelector(`${selector} .cm-merge-a .cm-content`)?.innerText ?? "").includes('title: "Docs"') && document.querySelectorAll(`${selector} .cm-teaide-chunk-revert`).length === 1, indexEditor, 20000));
await page.locator(`${indexEditor} .cm-teaide-chunk-revert`).click();
check(
  "Revert drops the unstaged change from the file",
  await (async () => {
    for (let attempt = 0; attempt < 50; attempt++) {
      if (!readFileSync(join(project, docs), "utf8").includes("/docs/introduction")) return true;
      await page.waitForTimeout(100);
    }
    return false;
  })(),
);
check("the editor reloads the reverted file", await settled((selector) => !(document.querySelector(`${selector} .cm-merge-b .cm-content`)?.innerText ?? "x/docs/introduction").includes("/docs/introduction"), indexEditor, 10000));

const sourceControl = chrome.packed ? '.wb-view[data-view="scm"]' : "#w-SourceControl";
const showSourceControl = () => (chrome.packed ? chrome.showView(page, "scm") : chrome.go(page, "Widgets"));
await showSourceControl();
await settled((at) => !!document.querySelector(at) && /config\/docs\.ts/.test(document.querySelector(at)?.innerText ?? ""), sourceControl, 60000);
await chrome.go(page, "Widgets");
writeFileSync(join(project, "config/site.ts"), readFileSync(join(project, "config/site.ts"), "utf8") + "\nexport const fromWidget = 1\n");
await settled(() => /config\/site\.ts/.test(document.querySelector("#w-Changes")?.innerText ?? ""), null, 30000);
await page.locator("#w-Changes").scrollIntoViewIfNeeded();
await page.locator("#w-Changes cds-table-row", { hasText: "config/site.ts" }).locator("cds-button", { hasText: "Open changes" }).click();
check("Open changes in the Changes widget opens the diff against HEAD", await settled(() => !document.querySelector("#code")?.hidden && document.querySelector("#code-tabs")?.getAttribute("value") === "head:config/site.ts", null, 20000), await page.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value")));
check("the widget's diff shows the new line", await settled(() => [...document.querySelectorAll('#code .code-editor[data-key="head:config/site.ts"] .cm-merge-b .cm-changedLine')].some((line) => line.textContent.includes("fromWidget")), null, 20000));
await showSourceControl();
await page.locator(sourceControl).scrollIntoViewIfNeeded();
await page.locator(sourceControl).getByText("config/site.ts", { exact: true }).first().click();
if (!chrome.packed) await page.locator(`${sourceControl} cds-button`, { hasText: "Open changes" }).first().click();
check(chrome.packed ? "picking a file in the Source control dock opens its unstaged diff in the main area" : "Open changes in the Source control widget opens the unstaged diff against the index", await settled(() => !document.querySelector("#code")?.hidden && document.querySelector("#code-tabs")?.getAttribute("value") === "index:config/site.ts", null, 20000), await page.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value")));

check("no page errors", errors.length === 0, JSON.stringify(errors.slice(0, 5)));
await browser.close();
stop(child);
process.exit(results.every((r) => r.ok) ? 0 : 1);
