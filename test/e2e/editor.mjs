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
const project = mkdtempSync(join(tmpdir(), "teaide-editor-"));
rmdirSync(project);
execFileSync("git", ["clone", "-q", source, project]);
symlinkSync(join(modules, "node_modules"), join(project, "node_modules"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\nnode_modules\nlib/generated.ts\n", { flag: "a" });
const generated = Array.from({ length: 2000 }, (_, at) => `export const value${at} = (input: number): number => input * ${at} + ${at % 7}`).join("\n") + "\n";
writeFileSync(join(project, "lib/generated.ts"), generated);
mkdirSync(join(project, "widgets"));
for (const file of ["20-Explorer.elm", "22-Changes.elm", "24-Search.elm", "29-Problems.elm", "50-Incident.elm"]) writeFileSync(join(project, "widgets", file.replace(/^\d+-/, "")), widgetSource(root, file));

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
await page.evaluate(() => {
  window.paintedWhen = (probe, timeout = 15000) =>
    new Promise((resolve) => {
      const done = () => {
        observer.disconnect();
        clearTimeout(timer);
        requestAnimationFrame(() => {
          const channel = new MessageChannel();
          channel.port1.onmessage = () => resolve(performance.now());
          channel.port2.postMessage(null);
        });
      };
      const observer = new MutationObserver(() => probe() && done());
      const timer = setTimeout(() => {
        observer.disconnect();
        resolve(null);
      }, timeout);
      observer.observe(document.body, { subtree: true, childList: true, characterData: true, attributes: true });
      if (probe()) done();
    });
  window.answered = (tool) => performance.getEntriesByName(`teaide:answered:${tool}`).at(-1)?.startTime ?? null;
});

const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const activeEditor = "#code .code-editor:not([hidden])";
const editorText = () => page.evaluate((selector) => document.querySelector(`${selector} .cm-content`)?.innerText ?? "", activeEditor);
const activeTab = () => page.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value") ?? "");
const showCode = () => chrome.go(page, "Code");
const explorerAt = chrome.packed ? '.wb-view[data-view="explorer"]' : "#w-Explorer";
const neutral = () => (chrome.packed ? page.evaluate(() => document.activeElement?.blur()) : page.mouse.click(1500, 980));
const selectTab = async (path) => {
  for (let attempt = 0; attempt < 3; attempt++) {
    await page.locator(`#code-tabs cds-tab[value="${path}"]`).click();
    const shown = await settled(
      (path) => document.querySelector("#code-tabs")?.getAttribute("value") === path && !!document.querySelector(`#code .code-editor[data-path="${path}"]:not([hidden]) .cm-content`)?.checkVisibility(),
      path,
      3000,
    );
    if (shown) return;
  }
};
const lineOf = (path, needle) => readFileSync(join(project, path), "utf8").split("\n").findIndex((line) => line.includes(needle)) + 1;
const goTo = async (line, column) => {
  await page.locator(`${activeEditor} .cm-content`).click();
  await page.evaluate(
    ({ selector, line, column }) => {
      const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
      const at = view.state.doc.line(line).from + column - 1;
      view.dispatch({ selection: { anchor: at }, scrollIntoView: true });
      view.focus();
    },
    { selector: activeEditor, line, column },
  );
};
const coordsOf = (line, column) =>
  page.evaluate(
    ({ selector, line, column }) => {
      const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
      const box = view.coordsAtPos(view.state.doc.line(line).from + column - 1);
      return { x: box.left + 2, y: (box.top + box.bottom) / 2 };
    },
    { selector: activeEditor, line, column },
  );

check(
  "the Code screen is in the side navigation",
  await settled((packed) => (packed ? !!document.querySelector("#code .wb-editors") : [...document.querySelectorAll("cds-side-nav-link")].some((n) => n.innerText.trim() === "Code")), chrome.packed, 30000),
);

if (!chrome.packed) await page.locator("cds-side-nav-link", { hasText: "Widgets" }).click();
const explorer = page.locator(explorerAt);
await settled((at) => !!document.querySelector(at), explorerAt, 60000);
await explorer.scrollIntoViewIfNeeded();
check("the Explorer draws the project tree", await settled((at) => !!document.querySelector(`${at} cds-tree-node[data-branch="lib"]`), explorerAt, 60000));
const lib = page.locator(`${explorerAt} cds-tree-node[data-branch="lib"]`);
await lib.locator(".cds--tree-parent-node__toggle").first().click();
check("expanding a folder shows its files", await settled((at) => !!document.querySelector(`${at} cds-tree-node[data-branch="lib/utils.ts"]`)?.checkVisibility(), explorerAt, 5000));
writeFileSync(join(project, "aaa-first.md"), "# first\n");
mkdirSync(join(project, "aab"));
writeFileSync(join(project, "aab/inside.ts"), 'export const inside: number = "one"\n');
const shifted = await settled((at) => !!document.querySelector(`${at} cds-tree-node[data-branch="aab"]`), explorerAt, 15000);
const expansion = await page.evaluate((at) => [...document.querySelectorAll(`${at} cds-tree-node`)].filter((node) => node.isExpanded).map((node) => node.dataset.branch), explorerAt);
check("a re-render that inserts entries keeps the expanded folder expanded, and only it", shifted && JSON.stringify(expansion) === JSON.stringify(["lib"]), JSON.stringify(expansion));
await page.locator(`${explorerAt} cds-tree-node[data-branch="lib/utils.ts"]`).locator("#label").click();
check("selecting a nested file in the Explorer opens it in the Code screen", await settled(() => !document.querySelector("#code")?.hidden && document.querySelector("#code-tabs")?.getAttribute("value") === "lib/utils.ts", null, 15000), await activeTab());
check("the opened file shows its text", await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("export function cn"), activeEditor, 10000));
if (shots) await page.screenshot({ path: join(shots, "editor-opened.png") });
await chrome.go(page, "Widgets");
await page.locator(`${explorerAt} cds-tree-node[data-branch="lib/utils.ts"]`).locator("#label").click();
check(
  "selecting the same file again brings the Code screen back",
  await settled((packed) => (packed ? document.querySelector("#code-tabs")?.getAttribute("value") === "lib/utils.ts" : !document.querySelector("#code")?.hidden), chrome.packed, 10000),
);
if (chrome.packed) {
  await chrome.showView(page, "search");
  await chrome.showView(page, "explorer");
} else {
  await page.locator("cds-side-nav-link", { hasText: "Agents" }).click();
  await page.locator("cds-side-nav-link", { hasText: "Widgets" }).click();
}
await explorer.scrollIntoViewIfNeeded();
check(
  "the Explorer keeps its expansion after it is drawn again",
  await settled((at) => document.querySelector(`${at} cds-tree-node[data-branch="lib"]`)?.isExpanded === true && !document.querySelector(`${at} cds-tree-node[data-branch="components"]`)?.isExpanded, explorerAt, 10000),
);
await showCode();

const utilsLine = lineOf("lib/utils.ts", "export function cn");
let hover = "";
for (let attempt = 0; attempt < 40 && !hover.includes("function cn(...inputs: ClassValue[]): string"); attempt++) {
  await page.mouse.move(5, 5);
  await page.waitForTimeout(200);
  const at = await coordsOf(utilsLine, 18);
  await page.mouse.move(at.x, at.y);
  await page.waitForSelector(".cm-tooltip-hover", { timeout: 4000 }).catch(() => {});
  hover = await page.evaluate(() => document.querySelector(".cm-tooltip-hover")?.innerText ?? "");
  if (!hover.includes("string")) await page.waitForTimeout(1000);
}
check("hover on cn shows its signature", hover.includes("function cn(...inputs: ClassValue[]): string"), JSON.stringify(hover));
check("the outline lists the file's symbols", await settled(() => ["cn", "formatDate", "absoluteUrl"].every((name) => !!document.querySelector(`#code-outline cds-tree-node[label="${name}"]`)), null, 15000));

await page.mouse.move(5, 5);
await page.keyboard.press("Escape");
if (chrome.packed) await neutral();
await page.keyboard.press(" ");
await page.waitForSelector("#finder", { timeout: 5000 });
await page.locator("#file-search input").fill("ui/button");
await settled(() => /components\/ui\/button\.tsx/.test(document.querySelector("#finder")?.innerText ?? ""), null, 5000);
await page.locator("#file-search input").press("Enter");
check("the finder opens a file in a new tab", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "components/ui/button.tsx", null, 10000), await activeTab());
await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("buttonVariants"), activeEditor, 10000);
await page.locator('#code-tabs cds-tab[value="lib/utils.ts"]').evaluate((tab) => tab.shadowRoot.querySelector(".cds--tabs__nav-item--close").click());
check("closing a tab removes it", await settled(() => !document.querySelector('#code-tabs cds-tab[value="lib/utils.ts"]'), null, 5000));
const usage = lineOf("components/ui/button.tsx", "cn(buttonVariants");
const usageColumn = readFileSync(join(project, "components/ui/button.tsx"), "utf8").split("\n")[usage - 1].indexOf("cn(") + 2;
await goTo(usage, usageColumn);
const definitionPainted = page.evaluate(() => paintedWhen(() => {
  const editor = document.querySelector('#code .code-editor[data-path="lib/utils.ts"]:not([hidden])');
  return (editor?.querySelector(".cm-activeLine")?.textContent ?? "").includes("export function cn");
}, 20000));
await page.keyboard.press("F12");
const definitionAt = await definitionPainted;
const definitionAnswer = await page.evaluate(() => answered("lsp_definition"));
check("F12 on a use of cn opens lib/utils.ts", (await activeTab()) === "lib/utils.ts", await activeTab());
const cursor = await page.evaluate((selector) => {
  const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
  const head = view.state.selection.main.head;
  return view.state.doc.lineAt(head).number;
}, activeEditor);
check("F12 puts the cursor on the definition, line 6", cursor === 6, `line ${cursor}`);
budget("go to definition: the answer to the new tab painted", definitionAt !== null && definitionAnswer !== null ? definitionAt - definitionAnswer : null, 200);

await selectTab("components/ui/button.tsx");
await goTo(usage, usageColumn);
const mod = process.platform === "darwin" ? "Meta" : "Control";
await page.locator('#code-tabs cds-tab[value="lib/utils.ts"]').evaluate((tab) => tab.shadowRoot.querySelector(".cds--tabs__nav-item--close").click());
await settled(() => !document.querySelector('#code-tabs cds-tab[value="lib/utils.ts"]'), null, 5000);
const keywordLine = lineOf("components/ui/button.tsx", "    return (");
const keywordAt = await coordsOf(keywordLine, 7);
await page.mouse.move(keywordAt.x, keywordAt.y);
await page.keyboard.down(mod);
const keywordProbed = await page.evaluate(() => answered("lsp_definition"));
await settled((before) => answered("lsp_definition") !== before, keywordProbed, 5000);
check(`${mod}+hover on a keyword without a definition shows no link`, await page.evaluate(() => document.querySelector(".cm-teaide-link") === null));
await page.keyboard.up(mod);
const clickAt = await coordsOf(usage, usageColumn);
await page.mouse.move(clickAt.x, clickAt.y);
await page.keyboard.down(mod);
check(`${mod}+hover underlines cn as a link`, await settled(() => document.querySelector(".cm-teaide-link")?.textContent === "cn", null, 10000), await page.evaluate(() => document.querySelector(".cm-teaide-link")?.textContent ?? "none"));
check(`${mod}+hover previews the definition of cn`, await settled(() => /lib\/utils\.ts:6[\s\S]*export function cn/.test(document.querySelector(".cm-teaide-definition")?.innerText ?? ""), null, 10000), await page.evaluate(() => document.querySelector(".cm-teaide-definition")?.innerText ?? "none"));
await page.keyboard.up(mod);
const specifierLine = lineOf("components/ui/button.tsx", '"@/lib/utils"');
const specifierColumn = readFileSync(join(project, "components/ui/button.tsx"), "utf8").split("\n")[specifierLine - 1].indexOf("lib/utils") + 2;
const revealedAt = async (line, column) => {
  await page.evaluate(
    ({ selector, line }) => {
      const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
      view.dispatch({ effects: view.constructor.scrollIntoView(view.state.doc.line(line).from, { y: "nearest" }) });
    },
    { selector: activeEditor, line },
  );
  await page.waitForTimeout(100);
  return coordsOf(line, column);
};
const specifierAt = await revealedAt(specifierLine, specifierColumn);
await page.mouse.move(specifierAt.x, specifierAt.y);
await page.keyboard.down(mod);
check(`${mod}+hover on a module path links the whole path, not one word of it`, await settled(() => (document.querySelector(".cm-teaide-link")?.textContent ?? "").replace(/["']/g, "") === "@/lib/utils", null, 10000), await page.evaluate(() => [...document.querySelectorAll(".cm-teaide-link")].map((link) => link.textContent).join("")));
await page.keyboard.up(mod);
const backAt = await revealedAt(usage, usageColumn);
await page.mouse.move(backAt.x, backAt.y);
await page.keyboard.down(mod);
await settled(() => document.querySelector(".cm-teaide-link")?.textContent === "cn", null, 10000);
await page.mouse.click(backAt.x, backAt.y);
await page.keyboard.up(mod);
check(`${mod}+click on a use of cn goes to its definition`, await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "lib/utils.ts", null, 10000), await activeTab());

await goTo(utilsLine, 18);
await page.keyboard.press("Shift+F12");
check("Shift+F12 lists the references of cn in the side pane", await settled(() => document.querySelectorAll("#code-references cds-contained-list-item").length >= 10, null, 15000), String(await page.evaluate(() => document.querySelectorAll("#code-references cds-contained-list-item").length)));
await page.locator("#code-references cds-contained-list-item", { hasText: "components/ui/toast.tsx" }).first().click();
check("a reference opens its file", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "components/ui/toast.tsx", null, 10000), await activeTab());

await selectTab("lib/utils.ts");
await goTo(utilsLine, 18);
await page.keyboard.press("F2");
await page.waitForSelector(".cm-teaide-rename cds-text-input", { timeout: 5000 });
await page.keyboard.press(`${mod}+a`);
await page.keyboard.type("classNames");
await page.keyboard.press("Enter");
check("F2 previews the rename across files", await settled(() => /Rename cn to classNames/.test(document.querySelector("#code-rename")?.innerText ?? "") && document.querySelectorAll("#code-rename cds-contained-list-item").length >= 5, null, 15000), await page.evaluate(() => document.querySelector("#code-rename")?.innerText.slice(0, 200) ?? "no preview"));
if (shots) await page.screenshot({ path: join(shots, "editor-rename.png") });
await page.locator("#code-rename cds-modal-footer-button", { hasText: "Cancel" }).click();
await settled(() => !document.querySelector("#code-rename"), null, 5000);

const formatLine = lineOf("lib/utils.ts", "export function formatDate");
await goTo(formatLine, 30);
await page.keyboard.press("F2");
await page.waitForSelector(".cm-teaide-rename cds-text-input", { timeout: 5000 });
await page.keyboard.press(`${mod}+a`);
await page.keyboard.type("value");
await page.keyboard.press("Enter");
await settled(() => /Rename input to value/.test(document.querySelector("#code-rename")?.innerText ?? ""), null, 15000);
await page.locator("#code-rename-apply").click();
check("applying a rename changes the open buffer", await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("new Date(value)"), activeEditor, 10000), (await editorText()).slice(0, 300));
check("the edited tab is marked unsaved", await settled(() => !!document.querySelector('#code-tabs cds-tab[value="lib/utils.ts"] .code-dirty'), null, 5000));

const toEnd = () =>
  page.evaluate((selector) => {
    const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
    view.dispatch({ selection: { anchor: view.state.doc.length } });
    view.focus();
  }, activeEditor);
await toEnd();
await page.keyboard.press("Enter");
await page.keyboard.type("const broken: number = ");
await page.keyboard.type('"text"');
check("a type error shows as a lint mark", await settled(() => !!document.querySelector("#code .cm-lintRange-error"), null, 20000));
const problemCount = (packed) => (packed ? document.getElementById(document.querySelector('.wb-status [data-status="problems"]')?.getAttribute("aria-describedby"))?.textContent : document.querySelector("#code .cds--page-header")?.innerText) ?? "";
check(
  "the problem count shows in the header",
  await settled(`/1 error\\b/.test((${problemCount})(${chrome.packed}))`, null, 10000),
  await page.evaluate(problemCount, chrome.packed),
);
if (chrome.packed) await page.locator('.wb-status [data-status="problems"]').click();
else await page.locator("#code-side cds-content-switcher-item", { hasText: "Problems" }).click();
check("the problems pane lists it", await settled(() => /not assignable to type 'number'/.test(document.querySelector("#code-problems")?.innerText ?? ""), null, 5000));
if (shots) await page.screenshot({ path: join(shots, "editor-problems.png") });

await toEnd();
await page.keyboard.press("Enter");
await page.evaluate(() => performance.clearMarks("teaide:answered:lsp_completion"));
const popupPainted = page.evaluate(() =>
  paintedWhen(() => [...document.querySelectorAll(".cm-tooltip-autocomplete li .cm-completionLabel")].some((label) => label.textContent === "cn"), 15000),
);
await page.keyboard.type("const total = cn");
const popupAt = await popupPainted;
const completionAnswer = await page.evaluate(
  (at) => performance.getEntriesByName("teaide:answered:lsp_completion").map((mark) => mark.startTime).filter((time) => at !== null && time <= at).at(-1) ?? null,
  popupAt,
);
check("completion offers cn while typing", popupAt !== null);
budget("completion popup painted after the server answers", popupAt !== null && completionAnswer !== null ? popupAt - completionAnswer : null, 150);
await page.keyboard.press("Enter");
await page.keyboard.type("(");
check("signature help shows the parameters of cn", await settled(() => /inputs: ClassValue\[\]/.test(document.querySelector(".cm-teaide-signature")?.innerText ?? ""), null, 10000));
await page.keyboard.type('"a")');

await page.evaluate((selector) => {
  const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
  window.typed = [];
  view.contentDOM.addEventListener(
    "keydown",
    (event) =>
      requestAnimationFrame(() => {
        const frame = performance.now();
        const channel = new MessageChannel();
        channel.port1.onmessage = () => window.typed.push({ start: event.timeStamp, frame, painted: performance.now() });
        channel.port2.postMessage(null);
      }),
    true,
  );
}, activeEditor);
await page.keyboard.press("Enter");
await cdp.send("Tracing.start", { categories: "devtools.timeline,disabled-by-default-devtools.timeline", transferMode: "ReturnAsStream" });
await page.keyboard.type("// a comment typed to time each keystroke from input to paint", { delay: 40 });
const traced = new Promise((r) => cdp.once("Tracing.tracingComplete", r));
await cdp.send("Tracing.end");
const { stream } = await traced;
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
const latencies = keydowns.map((keydown, index) => {
  const next = keydowns[index + 1]?.ts ?? Infinity;
  const input = onMain.filter((event) => event.name === "EventDispatch" && event.ts >= keydown.ts && event.ts < next && ["input", "textInput", "keypress", "beforeinput"].includes(event.args?.data?.type)).at(-1) ?? keydown;
  const paint = onMain.find((event) => (event.name === "Paint" || event.name === "PaintImage" || event.name === "Commit") && event.ts >= input.ts + input.dur);
  if (paint === undefined) return null;
  const end = paint.ts + paint.dur;
  const busy = onMain
    .filter((event) => event.name === "RunTask" && event.ts < end && event.ts + event.dur > keydown.ts)
    .reduce((total, event) => total + Math.min(end, event.ts + event.dur) - Math.max(keydown.ts, event.ts), 0);
  return { wall: (end - keydown.ts) / 1000, busy: busy / 1000 };
}).filter((value) => value !== null);
const sorted = (values) => [...values].sort((a, b) => a - b);
const percentile = (values, p) => sorted(values)[Math.min(values.length - 1, Math.floor(values.length * p))];
const busy = latencies.map((value) => value.busy);
const wall = latencies.map((value) => value.wall);
console.log(`keystrokes traced: ${latencies.length}, main-thread work p50 ${percentile(busy, 0.5)?.toFixed(2)} ms, p95 ${percentile(busy, 0.95)?.toFixed(2)} ms, max ${Math.max(...busy).toFixed(2)} ms; input to paint p50 ${percentile(wall, 0.5)?.toFixed(2)} ms, p95 ${percentile(wall, 0.95)?.toFixed(2)} ms`);
check("every keystroke was traced to a paint", latencies.length >= 50, String(latencies.length));
budget("keystroke to paint, main-thread work of the slowest keystroke", busy.length > 0 ? Math.max(...busy) : null, 16);
budget("keystroke to paint, input to painted frame (p95)", percentile(wall, 0.95) ?? null, 16);

const savedText = await page.evaluate((selector) => document.querySelector(`${selector} .cm-content`).cmTile.root.view.state.doc.toString(), activeEditor);
await page.keyboard.press(`${mod}+s`);
check("⌘S writes the file through the workspace", await settled(() => !document.querySelector('#code-tabs cds-tab[value="lib/utils.ts"] .code-dirty'), null, 10000) && readFileSync(join(project, "lib/utils.ts"), "utf8") === savedText);
writeFileSync(join(project, "lib/utils.ts"), readFileSync(join(project, "lib/utils.ts"), "utf8") + "// changed on disk\n");
await page.keyboard.type(" ");
await page.keyboard.press(`${mod}+s`);
check("saving over a file changed on disk shows the conflict", await settled(() => /changed on disk/.test(document.querySelector("#code cds-actionable-notification")?.getAttribute("title") ?? ""), null, 10000));
if (shots) await page.screenshot({ path: join(shots, "editor-conflict.png") });
await page.locator("#code cds-actionable-notification-button", { hasText: "Overwrite" }).click();
check("Overwrite writes the editor's text over the disk", await settled(() => !document.querySelector("#code cds-actionable-notification"), null, 10000) && !readFileSync(join(project, "lib/utils.ts"), "utf8").includes("// changed on disk"));

if (chrome.packed) {
  await page.keyboard.press("Meta+Shift+P");
  await page.waitForSelector("#finder", { timeout: 5000 });
  await page.locator("#file-search input").fill(">Go to symbol in the workspace");
  await page.locator("#finder [role=option]", { hasText: "Go to symbol in the workspace" }).first().click();
  await settled(() => document.querySelector("#file-search")?.value === "#", null, 5000);
} else await page.locator("#code-symbols").click();
await page.waitForSelector("#finder", { timeout: 5000 });
await page.locator("#file-search input").fill("#absoluteUrl");
check("# in the finder finds workspace symbols", await settled(() => /absoluteUrl/.test(document.querySelector("#finder .w-results")?.innerText ?? ""), null, 15000));
await page.locator("#file-search input").press("Enter");
const symbolLine = lineOf("lib/utils.ts", "export function absoluteUrl");
check(
  "a workspace symbol opens at its line",
  await settled(
    ({ selector, line }) => {
      const view = document.querySelector("#code-tabs")?.getAttribute("value") === "lib/utils.ts" && !document.querySelector("#finder") && document.querySelector(`${selector} .cm-content`)?.cmTile.root.view;
      return !!view && view.state.doc.lineAt(view.state.selection.main.head).number === line;
    },
    { selector: activeEditor, line: symbolLine },
    10000,
  ),
  `line ${symbolLine}`,
);

await toEnd();
await page.keyboard.press("Enter");
await page.keyboard.type("const  spaced  =  [1,2]");
await page.evaluate(() => performance.clearMarks("teaide:answered:lsp_format"));
await page.keyboard.press("Shift+Alt+F");
const formatAnswered = await settled(() => answered("lsp_format") !== null, null, 60000);
check("Shift+Alt+F formats the document", formatAnswered && (await settled((selector) => (document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("const spaced = [1, 2]"), activeEditor, 5000)), (await editorText()).split("\n").slice(-3).join(" / "));
await toEnd();
await page.keyboard.press("Enter");
await page.keyboard.type("const merged = extendTailwindMerge");
await page.keyboard.press("Escape");
await settled(() => [...document.querySelectorAll("#code .cm-lintRange-error")].some((mark) => mark.textContent.includes("extendTailwindMerge")), null, 20000);
await page.keyboard.press("ArrowLeft");
await page.keyboard.press(`${mod}+.`);
check("⌘. lists the code actions", await settled(() => /tailwind-merge/.test(document.querySelector("#code-actions")?.innerText ?? ""), null, 15000), await page.evaluate(() => document.querySelector("#code-actions")?.innerText.slice(0, 300) ?? "no list"));
await page.locator("#code-actions cds-contained-list-item:not([disabled])", { hasText: "tailwind-merge" }).first().click();
check("a code action with edits applies them", await settled((selector) => /import \{[^}]*extendTailwindMerge[^}]*\} from "tailwind-merge"/.test(document.querySelector(`${selector} .cm-content`)?.innerText ?? ""), activeEditor, 10000), (await editorText()).split("\n").slice(0, 3).join(" / "));
await page.keyboard.press(`${mod}+s`);
await settled(() => !document.querySelector('#code-tabs cds-tab[value="lib/utils.ts"] .code-dirty'), null, 10000);

await page.keyboard.press("Escape");
await page.evaluate(() => document.activeElement?.blur());
await neutral();
await page.keyboard.press(" ");
await page.waitForSelector("#finder", { timeout: 5000 });
await page.locator("#file-search input").fill("lib/generated");
await settled(() => /lib\/generated\.ts/.test(document.querySelector("#finder .w-results")?.innerText ?? ""), null, 5000);
const bigPainted = page.evaluate(() => paintedWhen(() => (document.querySelector('#code .code-editor[data-path="lib/generated.ts"]:not([hidden]) .cm-content')?.textContent ?? "").includes("value0 =")));
const pressed = await page.evaluate(() => performance.now());
await page.locator("#file-search input").press("Enter");
const bigAt = await bigPainted;
check("a 2,000-line file opens", bigAt !== null && (await page.evaluate(() => document.querySelector('#code .code-editor[data-path="lib/generated.ts"] .cm-content').cmTile.root.view.state.doc.lines)) >= 2000);
budget("opening a 2,000-line file, Enter to painted", bigAt !== null ? bigAt - pressed : null, 100);

const searchAt = chrome.packed ? '.wb-view[data-view="search"]' : "#screen";
if (chrome.packed) await chrome.showView(page, "search");
else await page.locator("cds-side-nav-link", { hasText: "Search" }).click();
await page.locator(`${searchAt} #find-in-files input`).fill("twMerge(");
await settled((at) => /lib\/utils\.ts/.test(document.querySelector(at)?.innerText ?? ""), searchAt, 15000);
await page.locator(`${searchAt} cds-link`, { hasText: "lib/utils.ts" }).first().click();
check("a search hit opens its file in the Code screen", await settled(() => !document.querySelector("#code")?.hidden && document.querySelector("#code-tabs")?.getAttribute("value") === "lib/utils.ts", null, 10000));

await chrome.go(page, "Incident").catch(() => {});
const frame = page.locator("#screen cds-link", { hasText: "app/api/posts/route.ts:23" }).first();
const framed = await frame.waitFor({ timeout: 30000 }).then(() => true, () => false);
if (framed) await frame.click();
check("a Sentry stack frame opens its file at the line", framed && (await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "app/api/posts/route.ts", null, 10000)));

await chrome.go(page, "Widgets");
await page.locator("#w-Problems").scrollIntoViewIfNeeded();
const problem = page.locator("#w-Problems cds-link", { hasText: "aab/inside.ts:1" }).first();
const listed = await problem.waitFor({ timeout: 60000 }).then(() => true, () => false);
if (listed) await problem.click();
check("a problem in the Problems widget opens its file", listed && (await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "aab/inside.ts", null, 10000)), await activeTab());

await chrome.go(page, "Widgets");
await page.locator("#w-Changes").scrollIntoViewIfNeeded();
const changed = page.locator("#w-Changes cds-table-row", { hasText: "lib/utils.ts" }).locator("cds-button", { hasText: /^\s*Open\s*$/ });
const shown = await changed.waitFor({ timeout: 20000 }).then(() => true, () => false);
if (shown) await changed.click();
check("Open on a changed file in the Changes widget opens it", shown && (await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "lib/utils.ts", null, 10000)), await activeTab());

await chrome.go(page, "Widgets");
await page.waitForSelector("#w-Explorer", { timeout: 10000 });
await page.evaluate(() =>
  document.querySelector("#w-Explorer").dispatchEvent(new CustomEvent("teaide-open-file", { detail: { path: "./lib/generated.ts", line: 1500, column: 3 }, bubbles: true, composed: true })),
);
const terminalLink = await settled(() => !document.querySelector("#code")?.hidden && document.querySelector("#code-tabs")?.getAttribute("value") === "lib/generated.ts", null, 10000);
const linkedLine = await page.evaluate(() => {
  const view = document.querySelector('#code .code-editor[data-path="lib/generated.ts"] .cm-content').cmTile.root.view;
  return view.state.doc.lineAt(view.state.selection.main.head).number;
});
check("a teaide-open-file event (a file link in the terminal) opens the file at its line", terminalLink && linkedLine === 1500, `line ${linkedLine}`);

const answer = (integration, tool, args = {}) =>
  page.evaluate(
    async ({ integration, tool, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `test-${Math.random().toString(16).slice(2)}`;
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused") && frame.reply.payload.call === call) answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration, tool, arguments: args } }));
      const answered = await reply;
      socket.close();
      return answered.kind === "tool.answered" ? answered.payload.result : { refused: answered.payload };
    },
    { integration, tool, args },
  );
const until = async (probe, timeout = 15000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe();
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(250);
  }
};
const utils = '#code .code-editor[data-path="lib/utils.ts"]';
const gutterOf = (gutter, line) =>
  page.evaluate(
    ({ selector, gutter, line }) => {
      const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
      const box = view.coordsAtPos(view.state.doc.line(line).from);
      const column = document.querySelector(`${selector} ${gutter}`).getBoundingClientRect();
      return { x: column.left + column.width / 2, y: (box.top + box.bottom) / 2 };
    },
    { selector: utils, gutter, line },
  );
const dots = () => page.evaluate((selector) => [...document.querySelectorAll(`${selector} .cm-teaide-breakpoint`)].map((dot) => Number(dot.dataset.line)).sort((a, b) => a - b), utils);
await showCode();
await selectTab("lib/utils.ts");
await page.keyboard.press(`${mod}+s`);
await settled(() => !document.querySelector('#code-tabs cds-tab[value="lib/utils.ts"] .code-dirty'), null, 10000);

const breakAt = lineOf("lib/utils.ts", "return twMerge");
const dot = await gutterOf(".cm-teaide-breakpoints", breakAt);
await page.mouse.click(dot.x, dot.y);
check("a click in the breakpoint gutter sets a breakpoint", await until(async () => (await answer("debug", "debug_breakpoints")).breakpoints?.some((found) => found.path === "lib/utils.ts" && found.line === breakAt), 10000));
check("the gutter draws it", await until(async () => (await dots()).join() === String(breakAt), 10000), JSON.stringify(await dots()));
await page.mouse.click(dot.x, dot.y);
check("a second click removes it", await until(async () => !(await answer("debug", "debug_breakpoints")).breakpoints?.some((found) => found.path === "lib/utils.ts"), 10000));
await answer("debug", "debug_set_breakpoints", { path: "lib/utils.ts", lines: [1, { line: 2, condition: "true" }] });
check("breakpoints set elsewhere (as the Debugger widget does) appear in the gutter", await until(async () => (await dots()).join() === "1,2", 15000), JSON.stringify(await dots()));
await answer("debug", "debug_set_breakpoints", { path: "lib/utils.ts", lines: [] });
check("and leave it when cleared", await until(async () => (await dots()).length === 0, 15000), JSON.stringify(await dots()));

const changedLines = () => page.evaluate((selector) => [...document.querySelectorAll(`${selector} .cm-teaide-change`)].map((mark) => mark.className.replace("cm-teaide-change cm-teaide-change-", "")), utils);
check("the git gutter marks the lines changed against the index", await until(async () => (await changedLines()).length > 0, 15000), JSON.stringify(await changedLines()));
const firstChange = await page.evaluate((selector) => {
  const box = document.querySelector(`${selector} .cm-teaide-change`).getBoundingClientRect();
  return { x: box.left + box.width / 2, y: box.top + box.height / 2 };
}, utils);
await page.mouse.click(firstChange.x, firstChange.y);
check("clicking a change shows its hunk inline with Stage and Revert", await settled((selector) => !!document.querySelector(`${selector} .cm-teaide-hunk .cm-teaide-hunk-stage`) && !!document.querySelector(`${selector} .cm-teaide-hunk .cm-teaide-hunk-revert`), utils, 10000));
if (shots) await page.screenshot({ path: join(shots, "editor-hunk.png") });
const stagedBefore = execFileSync("git", ["diff", "--cached", "--numstat", "--", "lib/utils.ts"], { cwd: project }).toString();
await page.locator(`${utils} .cm-teaide-hunk-stage`).click();
check(
  "Stage puts the hunk in the index through git_stage_hunk",
  await until(async () => execFileSync("git", ["diff", "--cached", "--numstat", "--", "lib/utils.ts"], { cwd: project }).toString() !== stagedBefore, 10000) &&
    (await settled((selector) => !document.querySelector(`${selector} .cm-teaide-hunk`), utils, 5000)),
);

await page.evaluate((selector) => {
  const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
  view.dispatch({ selection: { anchor: view.state.doc.length } });
  view.focus();
}, utils);
await page.keyboard.type("export const reverted = 1");
await page.keyboard.press("Escape");
await page.keyboard.press("Enter");
await page.keyboard.press(`${mod}+s`);
await settled(() => !document.querySelector('#code-tabs cds-tab[value="lib/utils.ts"] .code-dirty'), null, 10000);
const addedLine = readFileSync(join(project, "lib/utils.ts"), "utf8").split("\n").findIndex((line) => line.includes("export const reverted")) + 1;
check("after a save the gutter marks the added line", await until(async () => page.evaluate(({ selector, line }) => {
  const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
  return [...document.querySelectorAll(`${selector} .cm-teaide-change-added`)].some((mark) => {
    const box = mark.getBoundingClientRect();
    return view.state.doc.lineAt(view.posAtCoords({ x: box.right + 40, y: box.top + box.height / 2 })).number === line;
  });
}, { selector: utils, line: addedLine }), 15000));
const added = await gutterOf(".cm-teaide-changes", addedLine);
await page.mouse.click(added.x, added.y);
await settled((selector) => !!document.querySelector(`${selector} .cm-teaide-hunk-revert:not([disabled])`), utils, 10000);
await page.locator(`${utils} .cm-teaide-hunk-revert`).click();
check(
  "Revert drops the hunk through git_discard_hunk and the editor reloads the file",
  (await until(async () => !readFileSync(join(project, "lib/utils.ts"), "utf8").includes("export const reverted"), 10000)) &&
    (await settled((selector) => !(document.querySelector(`${selector} .cm-content`)?.innerText ?? "").includes("export const reverted"), utils, 10000)),
);

await page.evaluate((selector) => {
  const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
  view.dispatch({ selection: { anchor: 0 } });
  view.focus();
}, utils);
const blame = () => (chrome.packed ? chrome.command(page, "Toggle inline blame") : page.locator("#code-blame").click());
await blame();
check("Show blame draws who last changed the current line", await settled((selector) => /\S+ · \d{4}-\d\d-\d\d · [0-9a-f]{7}/.test(document.querySelector(`${selector} .cm-teaide-blame`)?.textContent ?? ""), utils, 15000), await page.evaluate((selector) => document.querySelector(`${selector} .cm-teaide-blame`)?.textContent ?? "none", utils));
if (shots) await page.screenshot({ path: join(shots, "editor-blame.png") });
await blame();
check("Hide blame takes it away", await settled((selector) => !document.querySelector(`${selector} .cm-teaide-blame`), utils, 5000));

check("no page errors", errors.length === 0, JSON.stringify(errors.slice(0, 5)));
await browser.close();
stop(child);
process.exit(results.every((r) => r.ok) ? 0 : 1);
