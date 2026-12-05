import { chromium } from "playwright-core";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { mkdtempSync, mkdirSync, copyFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  if (!ok) console.log(`FAIL  ${name}${detail ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-gallery-"));
mkdirSync(join(project, "widgets"));
for (const file of ["Gallery.elm", "Counter.elm"]) copyFileSync(join(here, "widgets", file), join(project, "widgets", file));
const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
const errors = [];
const foreign = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
page.on("request", (r) => !r.url().startsWith(new URL(url).origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
await page.goto(chrome.address(url));
await chrome.drawn(page);
console.log(`workspace: ${chrome.mode}`);

const settled = (fn, arg, timeout = 8000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const screenText = () => page.evaluate(() => document.querySelector("#screen")?.innerText ?? "");
const topTabs = () => page.locator("#screen .cds--stack-vertical:has(> cds-tabs)").first().locator(":scope > cds-tabs > cds-tab");
const panelShown = (index) =>
  page.evaluate((i) => {
    const tab = document.querySelector("#screen .cds--stack-vertical > cds-tabs").children[i];
    const panel = document.getElementById(tab.getAttribute("target"));
    return !!panel && !panel.hidden && panel.offsetHeight > 0;
  }, index);

check(
  "a screen widget is offered as a screen",
  await chrome.until(page, () => chrome.offers(page, "Gallery"), 30000).then(() => true, () => false),
);
check("a screen widget is not a canvas node", (await page.locator("#w-Gallery").count()) === 0);
await chrome.go(page, "Gallery");
check("the screen takes the page", await chrome.until(page, async () => (await chrome.screenTitle(page)) === (chrome.packed ? "Gallery" : "Widget gallery") && (await page.locator("#screen .w-page-bar, #screen .cds--page-header").count()) > 0, 8000).then(() => true, () => false));
if (shots) await page.screenshot({ path: join(shots, "gallery-text.png") });

const kit = [
  "cds-tabs", "cds-accordion", "cds-content-switcher", "cds-breadcrumb", "cds-link", "cds-definition-tooltip",
  "cds-user-avatar", "cds-progress-indicator", "cds-inline-loading", "cds-clickable-tile", "cds-code-snippet", "cds-menu-button",
  "cds-toggle", "cds-checkbox", "cds-select", "cds-radio-button-group", "cds-dropdown", "cds-combo-box", "cds-multi-select",
  "cds-number-input", "cds-slider", "cds-date-picker", "cds-text-input", "cds-textarea", "cds-search", "cds-overflow-menu",
  "cds-form", "x-controlled", "cds-table", "cds-contained-list", "cds-tree-view", "cds-pagination", "x-editor", "x-diff", "x-chart",
  "x-canvas", "cds-table-toolbar", "cds-big-number", "cds-icon-indicator", "clabs-empty-state", "cds-modal", "x-icon", "x-files", "cds-copy-button",
];
const dense = {};
const missing = await page.evaluate(([tags, dense]) => tags.filter((tag) => (dense[tag] ? !document.querySelector(`#screen ${dense[tag]}`) : !customElements.get(tag) || !document.querySelector(`#screen ${tag}`))), [kit, dense]);
check("every kit component of the gallery is defined and drawn", missing.length === 0, JSON.stringify(missing));
const classes = [chrome.packed ? ".w-page-bar" : ".cds--page-header", "cds-tag", ".cds--tile", "cds-tile", ".cds--subgrid", "cds-structured-list", ".cds--list--unordered", ".cds--list--ordered", "cds-skeleton-text", "cds-inline-notification", "cds-progress-bar", ".w-sticky", ".w-excerpt .w-found", ".w-excerpt .w-removed", ".w-excerpt .w-inserted", "x-files cds-tree-node[data-change=modified] .w-change", "cds-modal[danger]", ".w-markdown h3", ".w-markdown .w-md-suggestion", ".w-markdown table", ".w-patch .w-patch-added", ".w-patch .w-patch-thread cds-tile", ".w-tab-nav cds-tab"];
const absent = await page.evaluate((list) => list.filter((selector) => !document.querySelector(`#screen ${selector}`)), classes);
check("presentational components are Carbon CSS markup", absent.length === 0, JSON.stringify(absent));

check("the first tab shows its panel and hides the others", (await panelShown(0)) && !(await panelShown(1)));
await topTabs().nth(1).click();
check("a click on a tab switches the panel", await settled(() => {
  const tabs = document.querySelector("#screen .cds--stack-vertical > cds-tabs").children;
  const shown = (i) => !document.getElementById(tabs[i].getAttribute("target")).hidden;
  return shown(1) && !shown(0);
}));
check("a tab with onSelect tells the widget", await settled(() => /tab: Input/.test(document.querySelector("#screen")?.innerText ?? "")));

await page.locator("#screen cds-toggle").first().locator(".cds--toggle__switch").click();
check("a toggle reaches update and comes back drawn", await settled(() => /switch: On/.test(document.querySelector("#screen")?.innerText ?? "")), (await screenText()).slice(0, 120));
await page.locator("#screen cds-select select").first().selectOption("OCaml");
check("a select sends the picked value", await settled(() => /choice: OCaml/.test(document.querySelector("#screen")?.innerText ?? "")));
await page.locator("#screen cds-checkbox").first().locator("label").click();
check("a checkbox sends its state", await settled(() => /checkbox: On/.test(document.querySelector("#screen")?.innerText ?? "")));
if (shots) await page.screenshot({ path: join(shots, "gallery-inputs.png") });

await topTabs().nth(2).click();
await page.waitForTimeout(500);
await page.locator("#screen .w-embed[data-widget=Counter] cds-button").click();
check(
  "an embedded widget's button reaches that widget",
  await settled(() => /count: 1/.test(document.querySelector("#screen .w-embed[data-widget=Counter]")?.innerText ?? "")),
);
check("embedding a widget inside itself is refused", await page.evaluate(() => [...document.querySelectorAll("#screen cds-icon-indicator")].some((status) => /embeds itself/.test(status.getAttribute("label") ?? ""))));
await page.locator("#screen cds-tree-node[data-branch='README.md']").click();
check("a tree view selection sends the branch id", await settled(() => /branch: README\.md/.test(document.querySelector("#screen")?.innerText ?? "")));

await topTabs().nth(3).click();
check("charts draw through @carbon/charts", await settled(() => document.querySelectorAll("#screen x-chart svg").length >= 14));
if (shots) await page.screenshot({ path: join(shots, "gallery-charts.png") });

await topTabs().nth(4).click();
await page.waitForTimeout(800);
const board = await page.evaluate(() => {
  const at = (id) => document.querySelector(`#screen x-canvas [slot='node-${id}']`)?.getBoundingClientRect();
  const [idea, plan, done] = ["idea", "plan", "done"].map(at);
  return idea && plan && done ? { right: plan.left - idea.left, down: done.top - plan.top, aligned: Math.abs(done.left - plan.left) } : null;
});
check("a canvas keeps the explicit node positions", !!board && board.right > 200 && board.down > 150 && board.aligned < 2, JSON.stringify(board));
if (shots) await page.screenshot({ path: join(shots, "gallery-board.png") });

check("no requests outside the core origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.length === 0, JSON.stringify(errors));
await browser.close();
stop(child);
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
