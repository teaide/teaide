// The shell's accessibility, on real cores and the replay model: axe-core and IBM Equal Access (the engines
// design.critique runs, core/design/axe and core/design/ace) over the main surfaces in g100: the Agents canvas with the
// chats rail, the Diff canvas, the code panel with the Explorer and an editor, the bottom panel, the palette, the Live
// tiles and Tiling WM presets, and the phone. A serious or critical axe violation, or an IBM violation, fails the
// suite unless the allow-list below names it with its reason.
// Usage: node a11y.mjs [build dir]; A11Y_DUMP=1 prints every violation with its places.
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, existsSync, symlinkSync, rmdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const dump = process.env.A11Y_DUMP === "1";
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const mod = process.platform === "darwin" ? "Meta" : "Control";

// Known issues inside third-party code the shell does not draw: each names the engine, the rule, the element (or the
// custom element whose shadow root holds it) and why it is allowed. Everything else fails.
const allowed = [
  {
    engine: "axe",
    rule: "aria-required-children",
    within: "cds-tabs",
    reason: "Carbon 2.66's cds-tabs gives role=tablist to its host and to a div inside, which also holds its scroll buttons, a live region and each tab's close button; the tabs are tabs of one tablist in the browser's tree",
  },
  {
    engine: "axe",
    rule: "aria-required-children",
    within: "cds-tree-view",
    reason: "Carbon 2.66's cds-tree-view gives role=tree to its host and to the list inside it, so the host's only child is the other tree; the nodes are that tree's items",
  },
  ...["link-name", "aria_role_valid", "aria_widget_labelled"].map((rule) => ({
    engine: rule.includes("_") ? "ibm" : "axe",
    rule,
    within: "cds-actionable-notification",
    only: "sentinel",
    reason: "Carbon's actionable notification traps the focus with two empty links, role=navigation, before and after its content",
  })),
  ...["cds-content-switcher-item", "cds-tab"].map((within) => ({
    engine: "ibm",
    rule: "aria_widget_labelled",
    within,
    reason: "IBM's engine does not follow a slot when it names a tab inside a shadow root; the browser names each from its slotted text, and the suite checks that no tab is left without a name",
  })),
];

const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}
const modules = join(tmpdir(), "teaide-taxonomy-modules");
if (!existsSync(join(modules, "node_modules/typescript/package.json"))) {
  console.log("installing the taxonomy dependencies once into " + modules);
  mkdirSync(modules, { recursive: true });
  execFileSync("cp", [join(source, "package.json"), join(modules, "package.json")]);
  execFileSync("npm", ["install", "--no-audit", "--no-fund", "--ignore-scripts", "--legacy-peer-deps"], { cwd: modules, stdio: "ignore" });
}
const project = mkdtempSync(join(tmpdir(), "teaide-a11y-"));
rmdirSync(project);
execFileSync("git", ["clone", "-q", source, project]);
symlinkSync(join(modules, "node_modules"), join(project, "node_modules"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\nnode_modules\n", { flag: "a" });
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ budget: 400000 }));

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy" },
});
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const opened = async (query, { width = 1440, height = 900, phone = false } = {}) => {
  const context = await browser.newContext({ viewport: { width, height }, reducedMotion: "reduce", ...(phone ? { isMobile: true, hasTouch: true } : {}) });
  const page = await context.newPage();
  page.on("pageerror", (error) => errors.push(String(error)));
  const target = new URL(url);
  target.searchParams.set("workspace", "classic-ide");
  target.searchParams.set("theme", "g100");
  for (const [key, value] of Object.entries(query)) target.searchParams.set(key, value);
  await page.goto(target.toString());
  return page;
};
const settled = (page, fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);

const engines = async (page) => {
  await page.evaluate(() => document.getAnimations().forEach((animation) => animation.effect?.getComputedTiming().endTime !== Infinity && animation.finish()));
  await page.waitForTimeout(300);
  if (!(await page.evaluate(() => typeof window.axe === "object"))) await page.addScriptTag({ path: join(root, "core/design/axe/axe.min.js") });
  if (!(await page.evaluate(() => typeof window.ace === "object"))) await page.addScriptTag({ path: join(root, "core/design/ace/ace.js") });
  return page.evaluate(async (allowed) => {
    const hosts = (element) => {
      const names = [];
      for (let at = element; at; at = at.getRootNode().host) names.push(at.localName);
      return names;
    };
    const known = (engine, rule, element) =>
      allowed.find((entry) => entry.engine === engine && entry.rule === rule && !!element && hosts(element).includes(entry.within) && (entry.only !== "sentinel" || /-sentinel$/.test(element.id)))?.reason ?? "";
    const axed = await window.axe.run(document, { elementRef: true, resultTypes: ["violations"], runOnly: { type: "tag", values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"] } });
    const axe = axed.violations
      .filter((violation) => violation.impact === "serious" || violation.impact === "critical")
      .flatMap((violation) =>
        violation.nodes.map((node) => ({
          engine: "axe",
          rule: violation.id,
          help: [violation.help, node.failureSummary.replace(/\s+/g, " "), ...node.any.concat(node.all, node.none).flatMap((found) => found.relatedNodes.map((related) => related.html.slice(0, 120))).slice(0, 3)].join(" | "),
          at: node.target.join(" "),
          html: node.html.slice(0, 160),
          allowed: known("axe", violation.id, node.element),
        })),
      );
    const report = await new window.ace.Checker().check(document, ["IBM_Accessibility"]);
    const ibm = report.results
      .filter((result) => result.value[0] === "VIOLATION" && result.value[1] === "FAIL")
      .map((result) => ({ engine: "ibm", rule: result.ruleId, help: result.message, at: result.path?.dom ?? "", html: (result.snippet ?? "").slice(0, 160), allowed: known("ibm", result.ruleId, result.node) }));
    return [...axe, ...ibm];
  }, allowed);
};

const audit = async (page, surface) => {
  const found = await engines(page);
  const left = found.filter((item) => item.allowed === "");
  if (dump) for (const item of found) console.log(`  ${surface} ${item.engine} ${item.rule}: ${item.at}${item.allowed === "" ? "" : " (allowed)"}\n      ${item.html}\n      ${item.help}`);
  const rules = [...new Set(left.map((item) => `${item.engine} ${item.rule}`))];
  check(`${surface}: no serious or critical violation (${found.length - left.length} allowed)`, left.length === 0, rules.map((rule) => `${rule} at ${left.find((item) => `${item.engine} ${item.rule}` === rule).at}`).join("; "));
  const tree = await page.locator("body").ariaSnapshot();
  const unnamed = tree.split("\n").filter((line) => /^\s*- (tab|button|textbox|link|treeitem|option)(\s*\[[^\]]*\])?\s*(:.*)?$/.test(line));
  check(`${surface}: every tab, button, field, link, tree item and option has a name in the browser's tree`, unnamed.length === 0, unnamed.slice(0, 4).join("; "));
};

// The Agents canvas: the start prompt, then the conversation with the chats rail
const page = await opened({});
check("the project opens on Agents", await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents" && document.querySelector('#canvas[data-view="start"] .sp-field')?.checkVisibility(), null, 120000));
await audit(page, "the Agents start");
await page.locator("#canvas .sp-field").click();
await page.keyboard.type("Fix the posts API crash after the Prisma migration");
await page.keyboard.press("Enter");
check("a goal turns the canvas into the conversation", await settled(page, () => !!document.querySelector('#canvas[data-view="agent"]'), null, 60000));
await settled(page, () => Number(document.querySelector("[data-mode][data-count]")?.dataset.count ?? "0") > 0, null, 120000);
await settled(page, () => document.querySelector("#canvas .w-rail")?.checkVisibility(), null, 10000);
await page.evaluate(() => document.activeElement?.blur());
await audit(page, "the Agents canvas with the chats rail");

// The Diff canvas
await page.keyboard.press(`${mod}+2`);
check("⌘2 shows Diff", await settled(page, () => !!document.querySelector('#canvas[data-view="diff"] x-diff .cm-content'), null, 30000));
await audit(page, "the Diff canvas");
await page.keyboard.press(`${mod}+1`);
await settled(page, () => document.querySelector(".wb")?.dataset.layout === "Agents");

// The code panel with the Explorer and an editor
await page.keyboard.press(`${mod}+e`);
check("⌘E shows the code panel", await settled(page, () => document.querySelector(".wb")?.dataset.code === "shown" && !!document.querySelector('.wb-view[data-view="explorer"][data-placed="here"]')));
await page.locator('.wb-view[data-view="explorer"] [role=treeitem]', { hasText: "package.json" }).first().click().catch(() => null);
await settled(page, () => !!document.querySelector(".code-editor:not([hidden]) .cm-content"), null, 30000);
await audit(page, "the code panel with the Explorer and an editor");
await page.keyboard.press(`${mod}+e`);
await settled(page, () => document.querySelector(".wb")?.dataset.code === "hidden");

// The bottom panel
await page.keyboard.press(`${mod}+j`);
check("⌘J shows the bottom panel", await settled(page, () => document.querySelector(".wb")?.dataset.bottom === "shown" && [...document.querySelectorAll('.wb-pane[data-pane="bottom"] cds-tab')].length > 0));
await page.waitForTimeout(500);
await audit(page, "the bottom panel");
await page.evaluate(() => document.activeElement?.blur());
await page.keyboard.press("Escape");
await settled(page, () => document.querySelector(".wb")?.dataset.bottom === "hidden");

// The palette
await page.keyboard.press(`${mod}+k`);
check("⌘K opens the palette", await settled(page, () => !!document.querySelector("#finder [role=option]")));
await audit(page, "the palette");
await page.keyboard.press("Escape");
await page.context().close();

// The Live tiles and Tiling WM presets
const tiles = await opened({ workspace: "tiles" });
check("the Live tiles start screen draws", await settled(tiles, () => !!document.querySelector(".st-groups"), null, 120000));
await audit(tiles, "the Live tiles start screen");
await tiles.context().close();
const tiled = await opened({ workspace: "tiled" });
check("the Tiling WM draws", await settled(tiled, () => !!document.querySelector(".wb-tiles"), null, 120000));
await tiled.waitForTimeout(1000);
await audit(tiled, "the Tiling WM");
await tiled.context().close();

// The phone
const phone = await opened({}, { width: 390, height: 844, phone: true });
check("the phone draws its arrangement", await settled(phone, () => !!document.querySelector(".mobile"), null, 120000));
await phone.waitForTimeout(500);
await audit(phone, "the phone");
await phone.context().close();

check("no page errors", errors.length === 0, errors.slice(0, 3).join("; "));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length ? 1 : 0);
