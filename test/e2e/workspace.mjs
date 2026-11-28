import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop, widgetSource } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, existsSync, readFileSync, writeFileSync, rmdirSync, readdirSync } from "node:fs";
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
console.log(`workspace: ${chrome.mode}`);

const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}
const project = mkdtempSync(join(tmpdir(), "teaide-workspace-"));
rmdirSync(project);
execFileSync("git", ["clone", "-q", source, project]);
const git = (...args) => execFileSync("git", ["-c", "user.name=Test", "-c", "user.email=test@example.com", ...args], { cwd: project }).toString();
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\nsrc/\n", { flag: "a" });
mkdirSync(join(project, "notes"));
writeFileSync(join(project, "notes/a.txt"), "zorb beta zorb\ngamma zorbtastic\n");
writeFileSync(join(project, "notes/b.txt"), "one zorb\ntwo ZORB\n");
mkdirSync(join(project, "ignored"));
writeFileSync(join(project, "ignored/c.txt"), "zorb in an ignored file\n");
writeFileSync(join(project, ".gitignore"), readFileSync(join(project, ".gitignore"), "utf8") + "\nignored/\n");
git("add", "-A");
git("commit", "-qm", "Notes for the workspace test");
mkdirSync(join(project, "widgets"));
for (const file of ["20-Explorer.elm", "23-Timeline.elm", "24-Search.elm", "24-SearchOwners.elm"]) writeFileSync(join(project, "widgets", file.replace(/^\d+-/, "")), widgetSource(root, file));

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
const context = await browser.newContext({ viewport: { width: 1600, height: 1100 } });
await context.grantPermissions(["clipboard-read", "clipboard-write"], { origin: new URL(url).origin });
const page = await context.newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
await page.goto(chrome.address(url));
await chrome.drawn(page);
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shot = (name) => (shots ? page.screenshot({ path: join(shots, `workspace-${name}.png`) }) : Promise.resolve());
const activeTab = () => page.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value") ?? "");
const dockView = (id) => `.wb-view[data-view="${id}"]`;
const showView = async (id) => {
  if (!(await page.locator(`${dockView(id)}:not([hidden])`).count())) await page.locator(`.wb-rail-item[data-view="${id}"]`).click();
  await page.waitForSelector(`${dockView(id)}:not([hidden])`, { timeout: 10000 });
};
const place = (name) => (chrome.packed ? (name === "Code" ? Promise.resolve() : showView({ Search: "search", Widgets: "explorer" }[name])) : page.locator("cds-side-nav-link", { hasText: name }).first().click());
// Where the Search widget draws (the Search screen, or the pack's Search view in the left dock) and where it says its
// summary (the screen's page header, or the lifted line at the top of the view).
const scope = chrome.packed ? dockView("search") : "#screen";
const header = chrome.packed ? dockView("search") : "#screen .cds--page-header";
// Where the Explorer draws: Step 1's Explorer card on the Widgets page, or the pack's own Explorer view.
const explorer = chrome.packed ? dockView("explorer") : "#w-Explorer";
const screenText = () => page.evaluate((scope) => document.querySelector(scope)?.innerText ?? "", scope);
const node = (path) => `${explorer} cds-tree-node[data-branch="${path}"]`;
const content = (path) => (existsSync(join(project, path)) ? readFileSync(join(project, path), "utf8") : null);
const waitFile = (path, text) =>
  new Promise((r) => {
    const started = Date.now();
    const poll = () => (content(path) === text ? r(true) : Date.now() - started > 10000 ? r(false) : setTimeout(poll, 100));
    poll();
  });
const search = async (text) => {
  await page.locator("#find-in-files input").fill(text);
};
const option = (label) => page.locator(`${scope} cds-checkbox`, { hasText: label });
const field = (label) => page.locator(`${scope} cds-text-input[label="${label}"] input`);
const summarised = (pattern, timeout = 10000) => settled(({ header, source }) => new RegExp(source).test(document.querySelector(header)?.innerText ?? ""), { header, source: pattern.source }, timeout);

if (chrome.packed) await settled(() => !!document.querySelector(".wb-rail-item"), null, 30000);
else await settled(() => document.querySelectorAll("cds-side-nav-link").length >= 3, null, 30000);
await page.mouse.click(1200, 700);

// Find in files
check("Search is a screen the shell offers", await chrome.until(page, () => chrome.offers(page, "Search"), 60000).then(() => true, () => false));
await page.keyboard.press("Meta+Shift+F");
check(
  "⌘⇧F shows the Search screen and focuses its query",
  await settled(({ header, packed }) => (packed ? !!document.querySelector(`${header}:not([hidden])`) : /Search/.test(document.querySelector(header)?.innerText ?? "")) && document.activeElement?.id === "find-in-files", { header, packed: chrome.packed }, 10000),
  await page.evaluate((header) => `${document.activeElement?.tagName}#${document.activeElement?.id} ${document.querySelector(header)?.innerText.slice(0, 40)}`, header),
);
await search("export");
await summarised(/results? in/, 15000);
const firstPaint = (text) =>
  page.evaluate(
    async ({ text, scope }) => {
      const input = document.querySelector("#find-in-files").shadowRoot.querySelector("input");
      const started = performance.now();
      input.value = text;
      input.dispatchEvent(new Event("input", { bubbles: true, composed: true }));
      return await new Promise((done) => {
        const tick = () => {
          if (performance.now() - started > 5000) done(null);
          else if ([...document.querySelectorAll(`${scope} .w-found`)].some((mark) => mark.textContent.toLowerCase() === text.toLowerCase())) requestAnimationFrame(() => done(performance.now() - started));
          else requestAnimationFrame(tick);
        };
        tick();
      });
    },
    { text, scope },
  );
const paints = [];
for (const text of ["siteConfig", "useState", "getCurrentUser", "twMerge"]) {
  paints.push(await firstPaint(text));
  await settled((scope) => !document.querySelector(`${scope} cds-inline-loading`), scope, 5000);
}
const median = paints.some((paint) => paint === null) ? null : [...paints].sort((a, b) => a - b)[Math.floor(paints.length / 2)];
check("typing shows the first results on taxonomy in under 100 ms (median of four queries)", median !== null && median < 100, paints.map((paint) => (paint === null ? "never" : paint.toFixed(1))).join(", ") + " ms");
check(
  "results are grouped by file with counts and the match marked",
  await settled((scope) => {
    const text = document.querySelector(scope)?.innerText ?? "";
    return /lib\/utils\.ts/.test(text) && /2 results in 1 file/.test(text) && document.querySelector(`${scope} .w-found`)?.textContent === "twMerge";
  }, scope, 10000),
  (await screenText()).slice(0, 300),
);
await shot("search");
await search("zorb");
const summary = () => page.evaluate((header) => document.querySelector(header)?.innerText.slice(0, 300) ?? "", header);
check("a plain search ignores case and git-ignored files", await summarised(/5 results in 2 files/), await summary());
await option("Match case").click();
check("Match case leaves out ZORB", await summarised(/4 results in 2 files/), await summary());
await option("Whole word").click();
check("Whole word leaves out zorbtastic", await summarised(/3 results in 2 files/), await summary());
await option("Whole word").click();
await option("Match case").click();
await option("Regular expression").click();
await search("zor(b|x)t\\w+");
check("a regular expression matches", (await summarised(/1 result in 1 file/)) && (await settled((scope) => document.querySelector(`${scope} .w-found`)?.textContent === "zorbtastic", scope, 10000)), await summary());
await search("(zorb");
check("a broken regular expression is a typed error", await settled((scope) => /Not a regular expression/.test(document.querySelector(scope)?.innerText ?? ""), scope, 10000));
await option("Regular expression").click();
await search("zorb");
await field("Files to include").fill("notes/b.txt");
check("files to include narrow the search", await summarised(/2 results in 1 file/), await summary());
await field("Files to include").fill("");
await field("Files to exclude").fill("*.txt");
check(
  "files to exclude leave files out",
  await settled(
    ({ scope, packed }) => (packed ? [...document.querySelectorAll(`${scope} .w-empty`)].some((empty) => /No results/.test(empty.innerText)) : !!document.querySelector(`${scope} clabs-empty-state[title="No results"]`)),
    { scope, packed: chrome.packed },
    10000,
  ),
);
await field("Files to exclude").fill("");
await summarised(/5 results in 2 files/);
await search("e");
check(
  "a big search comes in pages and keeps the file groups",
  await settled((header) => {
    const count = Number((/(\d+)\+? results/.exec(document.querySelector(header)?.innerText ?? "") ?? [])[1] ?? 0);
    return count > 600;
  }, header, 15000),
  await summary(),
);
check("long result lists draw a page at a time with Show more", await settled((scope) => [...document.querySelectorAll(`${scope} cds-button`)].some((b) => /Show more results/.test(b.innerText)), scope, 5000));
await search("twMerge");
await summarised(/2 results in 1 file/);
await page.locator(`${scope} .cds--structured-list-row cds-link`, { hasText: "7" }).first().click();
check("a match opens its file at the line in Code", await settled(() => !document.querySelector("#code")?.hidden && document.querySelector("#code-tabs")?.getAttribute("value") === "lib/utils.ts", null, 10000), await activeTab());

// Replace in files
await place("Search");
await search("zorb");
await page.locator("#replace-in-files input").fill("omega");
check(
  "a replacement shows each match struck through with its replacement",
  await settled((scope) => document.querySelectorAll(`${scope} .w-removed`).length === 5 && [...document.querySelectorAll(`${scope} .w-inserted`)].every((ins) => ins.textContent === "omega"), scope, 10000),
);
await shot("replace");
const dismissFirst = async () => page.locator(`${scope} .cds--structured-list-row`, { has: page.locator(".w-excerpt") }).first().locator("cds-icon-button", { hasText: "Dismiss" }).click();
await dismissFirst();
check("dismissing a match drops it from the results", await summarised(/4 results in 2 files/, 5000), await summary());
const bRow = page.locator(`${scope} .cds--structured-list-row`, { has: page.locator(".w-excerpt", { hasText: "two" }) }).first();
await bRow.locator("cds-icon-button", { hasText: "Replace" }).click();
check("replacing one match changes only that match", await waitFile("notes/b.txt", "one zorb\ntwo omega\n"), JSON.stringify(content("notes/b.txt")));
await summarised(/4 results in 2 files/);
await dismissFirst();
await summarised(/3 results in 2 files/);
await page.locator(`${header} cds-button`, { hasText: "Replace all" }).click();
check("Replace all asks first in a Carbon modal", await settled((scope) => !!document.querySelector(`${scope} cds-modal[open]`) && /Replace 3 occurrences in 2 files/.test(document.querySelector(`${scope} cds-modal[open]`)?.innerText ?? ""), scope, 5000));
await page.locator(`${scope} cds-modal[open] cds-modal-footer-button`, { hasText: "Replace" }).click();
check("Replace all replaces every match left, skipping the dismissed ones", (await waitFile("notes/a.txt", "zorb beta omega\ngamma omegatastic\n")) && (await waitFile("notes/b.txt", "one omega\ntwo omega\n")), JSON.stringify([content("notes/a.txt"), content("notes/b.txt")]));
check("the ignored file is never touched", content("ignored/c.txt") === "zorb in an ignored file\n");
check("after replacing, the search runs again", (await summarised(/1 result in 1 file/)) && (await settled((scope) => /Replaced/.test(document.querySelector(scope)?.innerText ?? ""), scope, 10000)), await summary());
await page.locator("#replace-in-files input").fill("");
await search("");

// Explorer
const explorerButton = (label) => (chrome.packed ? page.locator(".wb-pane-actions cds-icon-button", { hasText: label }) : page.locator("#w-Explorer cds-button", { hasText: label }));
await place("Widgets");
await settled((explorer) => !!document.querySelector(`${explorer} cds-tree-node[data-branch="lib"]`), explorer, 60000);
await page.locator(explorer).scrollIntoViewIfNeeded();
check("the Explorer draws the project tree", await settled((explorer) => !!document.querySelector(`${explorer} cds-tree-node[data-branch="lib"]`), explorer, 30000));
check(
  "git status marks entries: modified files with M in the warning colour, their folders too",
  (await settled((explorer) => document.querySelector(`${explorer} cds-tree-node[data-branch="notes"]`)?.dataset.change === "inside", explorer, 10000)) &&
    (await page.evaluate((explorer) => getComputedStyle(document.querySelector(`${explorer} cds-tree-node[data-branch="notes"]`)).getPropertyValue("--w-change").trim() !== "", explorer)),
);
await page.locator(node("notes")).locator("#label").first().click();
check(
  "clicking a folder expands it",
  await settled((explorer) => document.querySelector(`${explorer} cds-tree-node[data-branch="notes"]`)?.isExpanded === true && !!document.querySelector(`${explorer} cds-tree-node[data-branch="notes/a.txt"] .w-change`), explorer, 10000),
);
check("a modified file carries the letter M", await page.evaluate((explorer) => document.querySelector(`${explorer} cds-tree-node[data-branch="notes/a.txt"] .w-change`)?.textContent === "M", explorer));
await shot("explorer");
await explorerButton("New file").click();
check("New file types the name in place, in the tree", await settled((explorer) => !!document.querySelector(`${explorer} cds-tree-node[data-branch=":new"] x-naming cds-text-input`), explorer, 10000));
await page.waitForFunction(() => document.activeElement?.closest?.("x-naming") || document.querySelector("x-naming cds-text-input")?.matches(":focus-within"), null, { timeout: 5000 }).catch(() => {});
await page.locator(`${explorer} x-naming input`).fill("draft.md");
await page.locator(`${explorer} x-naming input`).press("Enter");
check("Enter creates the file in the selected folder", await waitFile("notes/draft.md", ""));
check("the new file opens in Code", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "notes/draft.md", null, 10000), await activeTab());
await place("Widgets");
check("the new file is marked untracked with U", await settled((explorer) => document.querySelector(`${explorer} cds-tree-node[data-branch="notes/draft.md"] .w-change`)?.textContent === "U", explorer, 15000));
await explorerButton("New folder").click();
await settled((explorer) => !!document.querySelector(`${explorer} x-naming`), explorer, 10000);
await page.locator(`${explorer} x-naming input`).fill("drafts");
await page.locator(`${explorer} x-naming input`).press("Enter");
check("New folder creates a folder", (await settled((explorer) => !!document.querySelector(`${explorer} cds-tree-node[data-branch="notes/drafts"]`), explorer, 15000)) && existsSync(join(project, "notes/drafts")));
await page.locator(node("notes/draft.md")).locator("#label").first().click();
await place("Widgets");
const menu = async (label) => {
  await page.locator(chrome.packed ? '.wb-pane[data-pane="left"] .wb-pane-actions cds-overflow-menu' : "#w-Explorer cds-overflow-menu").first().click();
  await page.locator("cds-overflow-menu-item, cds-menu-item", { hasText: label }).first().click();
};
const collapseAll = () => (chrome.packed ? explorerButton("Collapse folders").click() : menu("Collapse all"));
const revealActive = () => menu(chrome.packed ? "Reveal the active file" : "Reveal active file");
await menu("Rename");
check("Rename types the new name in place, the old one selected", await settled((explorer) => !!document.querySelector(`${explorer} cds-tree-node[data-branch="notes/draft.md"] x-naming`), explorer, 10000));
await page.locator(`${explorer} x-naming input`).fill("renamed.md");
await page.locator(`${explorer} x-naming input`).press("Enter");
check(
  "Enter renames the file",
  (await settled((explorer) => !!document.querySelector(`${explorer} cds-tree-node[data-branch="notes/renamed.md"]`), explorer, 15000)) && existsSync(join(project, "notes/renamed.md")) && !existsSync(join(project, "notes/draft.md")),
  await page.evaluate((explorer) => document.querySelector(explorer)?.innerText.slice(0, 400), explorer),
);
const dragged = await page.evaluate((explorer) => {
  const from = document.querySelector(`${explorer} cds-tree-node[data-branch="notes/renamed.md"]`);
  const to = document.querySelector(`${explorer} cds-tree-node[data-branch="notes/drafts"]`);
  const transfer = new DataTransfer();
  from.dispatchEvent(new DragEvent("dragstart", { bubbles: true, composed: true, dataTransfer: transfer }));
  return new Promise((done) =>
    setTimeout(() => {
      to.dispatchEvent(new DragEvent("dragover", { bubbles: true, composed: true, cancelable: true, dataTransfer: transfer }));
      const marked = to.hasAttribute("data-over");
      to.dispatchEvent(new DragEvent("drop", { bubbles: true, composed: true, cancelable: true, dataTransfer: transfer }));
      done(marked);
    }, 300),
  );
}, explorer);
check("dragging over a folder marks it as the drop target", dragged);
check("dropping a file on a folder moves it there", (await settled((explorer) => !!document.querySelector(`${explorer} cds-tree-node[data-branch="notes/drafts/renamed.md"]`), explorer, 15000)) && existsSync(join(project, "notes/drafts/renamed.md")));
if (chrome.packed) await menu("Copy relative path");
else await page.locator("#w-Explorer cds-copy-button", { hasText: "Copy relative path" }).click();
check("Copy relative path puts the path on the clipboard", (await page.evaluate(() => navigator.clipboard.readText())) === "notes/drafts/renamed.md");
if (chrome.packed) await menu("Copy path");
else await page.locator("#w-Explorer cds-copy-button", { hasText: "Copy path" }).first().click();
check("Copy path puts the absolute path on the clipboard", (await page.evaluate(() => navigator.clipboard.readText())).endsWith("/notes/drafts/renamed.md"));
await menu("Delete");
check("Delete asks in a Carbon danger modal", await settled((explorer) => !!document.querySelector(`${explorer} cds-modal[open][danger] cds-modal-footer-button[kind="danger"]`), explorer, 5000));
await shot("delete");
await page.locator(`${explorer} cds-modal[open] cds-modal-footer-button[kind="danger"]`).click();
check(
  "confirming moves the file to the trash",
  (await settled((explorer) => !document.querySelector(`${explorer} cds-tree-node[data-branch="notes/drafts/renamed.md"]`), explorer, 15000)) && !existsSync(join(project, "notes/drafts/renamed.md")) && existsSync(join(project, ".teaide/trash")),
);
await collapseAll();
check("Collapse all folds every folder", await settled((explorer) => ![...document.querySelectorAll(`${explorer} cds-tree-node`)].some((n) => n.isExpanded), explorer, 10000));
await page.keyboard.press("Meta+p");
await page.locator("#file-search input").fill("button.tsx");
await settled(() => /components\/ui\/button\.tsx/.test(document.querySelector("#finder [role=option]")?.innerText ?? ""), null, 10000);
await page.locator("#file-search input").press("Enter");
await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "components/ui/button.tsx", null, 10000);
await place("Widgets");
check(
  "the Explorer reveals the active Code file: its folders open, the file selected",
  await settled((explorer) => document.querySelector(`${explorer} cds-tree-node[data-branch="components/ui"]`)?.isExpanded === true && document.querySelector(`${explorer} cds-tree-node[data-branch="components/ui/button.tsx"]`)?.selected === true, explorer, 10000),
);
await collapseAll();
await settled((explorer) => ![...document.querySelectorAll(`${explorer} cds-tree-node`)].some((n) => n.isExpanded), explorer, 10000);
await revealActive();
check("Reveal active file opens its folders again", await settled((explorer) => document.querySelector(`${explorer} cds-tree-node[data-branch="components/ui"]`)?.isExpanded === true, explorer, 10000));

// Timeline: a card of the Widgets page, or the pack's Timeline view in the bottom panel, beside the editor it follows
const timeline = chrome.packed ? dockView("timeline") : "#w-Timeline";
if (chrome.packed) await page.locator('.wb-tab-strip cds-tab[value="timeline"]').click();
await page.locator(timeline).scrollIntoViewIfNeeded();
check(
  "the Timeline follows the active file",
  await settled((timeline) => /components\/ui\/button\.tsx/.test(document.querySelector(timeline)?.innerText ?? "") && document.querySelectorAll(`${timeline} .cds--structured-list-tbody .cds--structured-list-row`).length > 0, timeline, 20000),
);
await page.locator(`${timeline} .cds--structured-list-tbody cds-button`, { hasText: "Show here" }).first().click();
check("picking a commit shows what it changed in the file", await settled((timeline) => !!document.querySelector(`${timeline} x-diff`), timeline, 15000));
await page.locator(`${timeline} .cds--structured-list-tbody cds-link`).first().click();
check(
  "a commit opens in the Code screen's diff editor",
  await settled(
    (editors) => !document.querySelector("#code")?.hidden && /^commit:[0-9a-f]+:components\/ui\/button\.tsx$/.test(document.querySelector("#code-tabs")?.getAttribute("value") ?? "") && !!document.querySelector(`${editors} .code-editor:not([hidden]) x-diff .cm-mergeView`),
    chrome.packed ? ".wb-layer" : "#code .code-group-focused",
    20000,
  ),
  await page.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value")),
);
await chrome.go(page, "Widgets");
await shot("timeline");

// Search × git blame
await page.locator("#w-SearchOwners").scrollIntoViewIfNeeded();
await page.locator("#w-SearchOwners cds-search input").fill("twMerge");
check("Search owners joins matches with git blame", await settled(() => /lib\/utils\.ts:7/.test(document.querySelector("#w-SearchOwners")?.innerText ?? "") && /·/.test(document.querySelector("#w-SearchOwners cds-table-body")?.innerText ?? ""), null, 20000), await page.evaluate(() => document.querySelector("#w-SearchOwners")?.innerText.slice(0, 300)));

// Palette
await page.keyboard.press("Meta+p");
check("Quick Open lists recently opened files first", await settled(() => document.querySelector("#finder [role=option]")?.innerText.includes("components/ui/button.tsx"), null, 10000), await page.evaluate(() => document.querySelector("#finder [role=option]")?.innerText ?? ""));
await page.locator("#file-search input").fill(">find in files");
await settled(() => /^Find in files/.test(document.querySelector("#finder [role=option]")?.innerText ?? ""), null, 5000);
await page.locator("#file-search input").press("Enter");
check("the palette's Find in files shows Search and focuses the query", await settled(() => document.activeElement?.id === "find-in-files", null, 10000), await page.evaluate((header) => `${document.activeElement?.tagName}#${document.activeElement?.id} ${document.querySelector(header)?.innerText.slice(0, 40)}`, header));
await page.keyboard.press("Meta+Shift+P");
await page.locator("#file-search input").fill(">replace in files");
await settled(() => /^Replace in files/.test(document.querySelector("#finder [role=option]")?.innerText ?? ""), null, 5000);
await page.locator("#file-search input").press("Enter");
check("the palette's Replace in files focuses the replacement", await settled(() => document.activeElement?.id === "replace-in-files", null, 10000));
await place("Code");
await page.locator('#code-tabs cds-tab[value="components/ui/button.tsx"]').evaluate((tab) => tab.shadowRoot.querySelector(".cds--tabs__nav-item--close").click());
await settled(() => !document.querySelector('#code-tabs cds-tab[value="components/ui/button.tsx"]'), null, 5000);
await page.keyboard.press("Meta+Shift+P");
await page.locator("#file-search input").fill(">reopen closed");
await settled(() => /^Reopen closed editor/.test(document.querySelector("#finder [role=option]")?.innerText ?? ""), null, 5000);
await page.locator("#file-search input").press("Enter");
check("Reopen closed editor brings the closed tab back", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "components/ui/button.tsx", null, 10000), await activeTab());
await page.locator('#code-tabs cds-tab[value="components/ui/button.tsx"]').evaluate((tab) => tab.shadowRoot.querySelector(".cds--tabs__nav-item--close").click());
await settled(() => !document.querySelector('#code-tabs cds-tab[value="components/ui/button.tsx"]'), null, 5000);
if (chrome.packed) await page.locator(`.code-group-focused #code-tabs cds-tab[value="${await activeTab()}"]`).click();
else await page.mouse.click(1200, 900);
await page.keyboard.press("Meta+Shift+T");
check("⌘⇧T reopens it too", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "components/ui/button.tsx", null, 10000), await activeTab());
await page.keyboard.press("Meta+Shift+P");
await page.locator("#file-search input").fill(">workspace grep");
await settled(() => /grep/.test(document.querySelector("#finder [role=option]")?.innerText ?? ""), null, 5000);
await page.locator("#file-search input").press("Enter");
check("grep is a palette tool with its search switches as form fields", await settled(() => !!document.querySelector('#palette-tool [data-field="pattern"]') && !!document.querySelector('#palette-tool [data-field="regex"]') && !!document.querySelector('#palette-tool [data-field="include"]'), null, 5000));
await page.keyboard.press("Escape");

check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
await browser.close();
stop(child);
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
