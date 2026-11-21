import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { mkdtempSync, mkdirSync, cpSync, readFileSync, existsSync } from "node:fs";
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

const project = mkdtempSync(join(tmpdir(), "teaide-palette-"));
cpSync(join(root, "demo/project"), project, { recursive: true });
mkdirSync(join(project, "widgets"), { recursive: true });
execFileSync("git", ["init", "-q"], { cwd: project });
execFileSync("git", ["-c", "user.name=Test", "-c", "user.email=test@example.com", "add", "-A"], { cwd: project });
execFileSync("git", ["-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "-qm", "start"], { cwd: project });
const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } });
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
console.log(`workspace: ${chrome.mode}`);
await page.goto(chrome.address(url));
await chrome.drawn(page);
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const items = () => page.evaluate(() => [...document.querySelectorAll("#finder [role=option]")].map((item) => item.innerText.replace(/\s+/g, " ").trim()));
const highlighted = () => page.evaluate(() => document.querySelector("#finder .cds--list-box__menu-item--highlighted")?.innerText.replace(/\s+/g, " ").trim() ?? "");
const query = (text) => page.locator("#file-search input").fill(text);
const palette = async () => {
  await page.keyboard.press("Meta+Shift+P");
  return settled(() => !!document.querySelector("#finder") && document.querySelector("#file-search")?.value === ">", null, 5000);
};

const neutral = () => (chrome.packed ? page.evaluate(() => document.activeElement?.blur()) : page.mouse.click(1200, 600));
if (!chrome.packed) await settled(() => document.querySelectorAll("cds-side-nav-link").length >= 3, null, 30000);
await neutral();

check("⌘⇧P opens the command palette with >", await palette());
check("the palette lists shell commands", await settled(() => /Show Widgets/.test(document.querySelector("#finder")?.innerText ?? "") && /Toggle inline blame/.test(document.querySelector("#finder")?.innerText ?? ""), null, 5000));
check(
  "the palette lists every tool of the connected integrations, with integration and access tags",
  await settled(() => {
    const text = document.querySelector("#finder")?.innerText ?? "";
    return /search_files/.test(text) || [...document.querySelectorAll("#finder [role=option]")].length > 40;
  }, null, 30000),
);
await query(">jira search");
check(
  "a tool shows its name, integration, description and access tag",
  await settled(() => {
    const item = [...document.querySelectorAll("#finder [role=option]")].find((option) => /searchJiraIssuesUsingJql/.test(option.innerText));
    return !!item && /jira/.test(item.innerText) && /reads/.test(item.innerText) && item.innerText.length > 40;
  }, null, 10000),
  (await items()).slice(0, 2).join(" | "),
);
await query(">jira transition");
check("a tool that changes things is tagged changes", await settled(() => [...document.querySelectorAll("#finder [role=option]")].some((option) => /changes/.test(option.innerText)), null, 5000), (await items()).slice(0, 2).join(" | "));

await query(">shwwid");
check("fuzzy matching finds Show Widgets from shwwid", await settled(() => /^Show Widgets/.test(document.querySelector("#finder [role=option]")?.innerText ?? ""), null, 5000), (await items()).slice(0, 3).join(" | "));
await page.locator("#file-search input").press("Enter");
check(
  "Enter runs the command: the Widgets place shows",
  await settled((packed) => !document.querySelector("#finder") && (packed ? document.querySelector("#code-tabs")?.getAttribute("value") === "doc:gallery" : /Widgets/.test(document.querySelector("#screen .cds--page-header")?.innerText ?? "")), chrome.packed, 5000),
);

await palette();
await query(">workspace");
await settled(() => /^directory_tree/.test(document.querySelector("#finder [role=option]")?.innerText ?? "") && document.querySelectorAll("#finder [role=option]").length > 3, null, 5000);
const before = await highlighted();
const lit = () => document.querySelector("#finder .cds--list-box__menu-item--highlighted")?.innerText.replace(/\s+/g, " ").trim() ?? "";
await page.locator("#file-search input").press("ArrowDown");
const moved = await settled(`(${lit})() !== ${JSON.stringify(before)}`, null, 5000);
const after = await highlighted();
await page.locator("#file-search input").press("ArrowUp");
check("↑ and ↓ move the highlighted entry", moved && (await settled(`(${lit})() === ${JSON.stringify(before)}`, null, 5000)), `${before} → ${after}`);
await query(">workspace search_files");
await settled(() => /search_files/.test(document.querySelector("#finder [role=option]")?.innerText ?? ""), null, 5000);
await page.locator("#file-search input").press("Enter");
check("picking a tool opens a Carbon form from its input schema", await settled(() => !!document.querySelector('#palette-tool cds-text-input[data-field="query"]'), null, 5000));
if (shots) await page.screenshot({ path: join(shots, "palette-form.png") });
await page.locator("#palette-run").click();
check("running without a required argument marks it", await settled(() => document.querySelector('#palette-tool cds-text-input[data-field="query"]')?.hasAttribute("invalid"), null, 5000));
await page.locator('#palette-tool cds-text-input[data-field="query"] input').fill("rows");
await page.locator('#palette-tool cds-text-input[data-field="query"] input').press("Enter");
check("the tool runs through tool.call and its result opens", await settled(() => !!document.querySelector("#pin"), null, 15000));
check("the result is drawn by Auto", await settled(() => /src\/rows\.ml/.test(document.querySelector("#pin .pin-result")?.innerText ?? "") && !document.querySelector("#pin .pin-result cds-code-snippet"), null, 15000), await page.evaluate(() => document.querySelector("#pin .pin-result")?.innerHTML.slice(0, 200) ?? "none"));
if (shots) await page.screenshot({ path: join(shots, "palette-result.png") });
await page.locator("#pin .pin-action").click();
check("Pin as widget makes a live widget of the call", await settled(() => !!document.querySelector("#w-WorkspaceSearchFiles"), null, 60000));

check("recent entries come first: the tool, then the command", await palette() && (await settled(() => /search_files/.test(document.querySelector("#finder [role=option]")?.innerText ?? ""), null, 5000)), (await items()).slice(0, 3).join(" | "));
check("the second recent entry is Show Widgets", /^Show Widgets/.test((await items())[1] ?? ""), (await items()).slice(0, 3).join(" | "));
await query(">debug");
check("debugger commands are listed", await settled(() => /Debug: Step over/.test(document.querySelector("#finder")?.innerText ?? ""), null, 5000));
await page.keyboard.press("Escape");
check("Esc closes the palette", await settled(() => !document.querySelector("#finder"), null, 5000));

await neutral();
await page.keyboard.press(" ");
await settled(() => !!document.querySelector("#finder"), null, 5000);
check("Space opens Quick Open on files", (await page.evaluate(() => document.querySelector("#file-search")?.value)) === "");
await query("rws");
check("bare text finds files fuzzily", await settled(() => /src\/rows\.ml/.test(document.querySelector("#finder [role=option]")?.innerText ?? ""), null, 5000), (await items()).slice(0, 3).join(" | "));
await page.locator("#file-search input").press("Enter");
check("Enter opens the file in the Code screen", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "src/rows.ml", null, 10000));
await settled(() => (document.querySelector('#code .code-editor:not([hidden]) .cm-content')?.innerText ?? "").length > 20, null, 10000);

await palette();
await query(":3");
await page.locator("#file-search input").press("Enter");
const lineOf = () =>
  page.evaluate(() => {
    const view = document.querySelector("#code .code-editor:not([hidden]) .cm-content").cmTile.root.view;
    return view.state.doc.lineAt(view.state.selection.main.head).number;
  });
check(": goes to a line of the open file", await settled(() => {
  const view = document.querySelector("#code .code-editor:not([hidden]) .cm-content")?.cmTile.root.view;
  return !!view && view.state.doc.lineAt(view.state.selection.main.head).number === 3;
}, null, 5000), `line ${await lineOf()}`);

const symbols = await settled(() => document.querySelectorAll("#code-outline cds-tree-node").length > 0, null, 60000);
const symbol = await page.evaluate(() => [...document.querySelectorAll("#code-outline cds-tree-node")].map((node) => ({ name: node.getAttribute("label"), line: Number(node.dataset.line) })).find((found) => found.line > 3));
await palette();
await query(`@${symbol?.name ?? ""}`);
const listed = await settled((name) => [...document.querySelectorAll("#finder [role=option]")].some((option) => option.innerText.includes(name)), symbol?.name ?? "?", 5000);
const shownSymbols = await items();
await page.locator("#file-search input").press("Enter");
check("@ lists the open file's symbols and goes to one", symbols && listed && (await settled((line) => {
  const view = document.querySelector("#code .code-editor:not([hidden]) .cm-content")?.cmTile.root.view;
  return !!view && view.state.doc.lineAt(view.state.selection.main.head).number === line;
}, symbol?.line ?? -1, 5000)), `${JSON.stringify(symbol)} listed ${listed}: ${shownSymbols.slice(0, 3).join(" | ")}`);

await page.locator(chrome.packed ? '.wb-status [data-status="problems"]' : "#problems-action").click();
check(
  "the problems action in the header opens the Problems pane of the Code screen",
  await settled(
    (packed) =>
      packed
        ? document.querySelector('.wb-stack-tabbed cds-tabs')?.getAttribute("value") === "problems" && !!document.querySelector('.wb-view[data-view="problems"] .code-docked-problems')
        : !document.querySelector("#code")?.hidden && document.querySelector("#code-side cds-content-switcher")?.getAttribute("value") === "problems",
    chrome.packed,
    5000,
  ),
);

check("no page errors", errors.length === 0, JSON.stringify(errors.slice(0, 5)));
await browser.close();
stop(child);
process.exit(results.every((r) => r.ok) ? 0 : 1);
