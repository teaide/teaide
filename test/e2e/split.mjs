import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, cpSync, writeFileSync, readdirSync, readFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname, basename } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { probe } from "./geometry-probe.mjs";

// The rare screens as chunks (Html.Split, docs/decisions.md): the first page loads main.js alone; opening the palette or
// the notification settings fetches its main.<screen>.js once, shows the screen's skeleton until it arrives, then the
// screen. With every chunk held back, each skeleton is measured by the geometry probe at 1440 px (the pack's palette and
// bell, the built-in screens' header actions, an Ask thread, Projects, the review queue and the file portal) and at
// 390 px (the overlays, the phone's threads, notifications and device settings). The core serves the chunks as JavaScript; the licence file lies
// beside them and each chunk's header names it.
// Usage: node split.mjs [build] [shots-dir]; with a shots dir each measured skeleton is shot at 2x.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
if (shots) mkdirSync(shots, { recursive: true });
// The sandbox reads the packs from <build>/packs; without them the pack's page stays on "Starting classic-ide".
if (!existsSync(join(build, "packs/classic-ide/ClassicIde.elm"))) {
  console.error(`split.mjs: ${build} has no packs/classic-ide; give a dune build folder (dune build @default)`);
  process.exit(2);
}
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${!ok && detail ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-split-"));
cpSync(join(root, "demo/project"), project, { recursive: true });
mkdirSync(join(project, "widgets"), { recursive: true });
execFileSync("git", ["init", "-q"], { cwd: project });
execFileSync("git", ["-c", "user.name=Test", "-c", "user.email=test@example.com", "add", "-A"], { cwd: project });
execFileSync("git", ["-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "-qm", "start"], { cwd: project });
mkdirSync(join(project, ".teaide"), { recursive: true });
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("uncaughtException", (error) => {
  console.error(error);
  child.kill("SIGTERM");
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const scale = shots ? 2 : 1;

const served = await fetch(new URL("main.Palette.view.js", url));
check("the core serves a chunk as JavaScript", served.ok && /javascript/.test(served.headers.get("content-type") ?? ""), `${served.status} ${served.headers.get("content-type")}`);
// Every name a chunk takes from a module is one the module has, in main.js or in the chunk itself: Dartea af1c248 leaves
// out a constructor that only a chunk builds when its module's code stays in main (Widget.Input, Widget.Editor).
const exported = (source) => {
  const found = new Map();
  let current = null;
  for (const line of source.split("\n")) {
    const opened = /^(?:const ([A-Za-z0-9_$]+) = |Object\.assign\(([A-Za-z0-9_$]+), )\(\(/.exec(line);
    if (opened) current = opened[1] ?? opened[2];
    const returned = /^return \{ (.*) \};$/.exec(line);
    if (returned && current) {
      const names = found.get(current) ?? new Set();
      for (const name of returned[1].split(", ")) names.add(name.split(":")[0].trim());
      found.set(current, names);
      current = null;
    }
  }
  return found;
};
const readable = join(build, "shell");
const whole = exported(readFileSync(join(readable, "main.dartea.js"), "utf8"));
const unresolved = readdirSync(readable)
  .filter((file) => /^main\.dartea\..+\.js$/.test(file))
  .flatMap((file) => {
    const source = readFileSync(join(readable, file), "utf8");
    const own = exported(source);
    return [...source.matchAll(/\b([A-Z][A-Za-z0-9_$]*)\.([A-Za-z_$][A-Za-z0-9_$]*)/g)]
      .filter(([, module, name]) => (whole.has(module) || own.has(module)) && !whole.get(module)?.has(name) && !own.get(module)?.has(name))
      .map(([reference]) => `${file}: ${reference}`);
  });
check("every name a chunk takes from main.js is there", unresolved.length === 0, [...new Set(unresolved)].join(", "));
const www = join(build, "shell/www");
const chunks = readdirSync(www).filter((file) => /^main\..+\.js$/.test(file));
check(
  "the licence file lies beside main.js and every chunk's header names it",
  existsSync(join(www, "dartea.LICENSE.txt")) && chunks.length > 0 && chunks.every((file) => readFileSync(join(www, file), "utf8").startsWith("/*! Licences of the runtime and standard library compiled in: see dartea.LICENSE.txt */")),
  chunks.join(", "),
);

const opened = async (viewport, address) => {
  const page = await browser.newPage({ viewport, deviceScaleFactor: scale });
  const errors = [];
  page.on("pageerror", (e) => errors.push(String(e)));
  const requested = [];
  const held = [];
  let holding = true;
  await page.route(/\/main\.[^/]+\.js$/, (route) => {
    requested.push(basename(new URL(route.request().url()).pathname));
    if (holding) held.push(route);
    else route.continue();
  });
  await page.goto(address);
  const release = async () => {
    holding = false;
    for (const route of held.splice(0)) await route.continue();
  };
  const hold = () => {
    holding = true;
  };
  return { page, errors, requested, release, hold };
};
const settled = (page, fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shown = (page, selector, timeout) => settled(page, (selector) => !!document.querySelector(selector)?.checkVisibility(), selector, timeout);
const measured = async (page, label, pane, { inset = 16, top = 8 } = {}) => {
  await page.mouse.move(2, 2);
  const found = await page.evaluate(probe, { pane, inset, top });
  const kinds = ["inset", "edge", "words", "rhythm", "clipped", "gaps", "fields", "sideways"];
  const failed = kinds.filter((kind) => found[kind].length > 0);
  if (shots) {
    const box = await page.evaluate((pane) => document.querySelector(pane)?.getBoundingClientRect().toJSON(), pane);
    if (box && box.width > 0 && box.height > 0) await page.screenshot({ path: join(shots, `${label.replace(/[^a-z0-9]+/gi, "-")}.png`), clip: { x: Math.max(0, box.x), y: Math.max(0, box.y), width: box.width, height: Math.min(box.height, 900) } });
  }
  check(`${label}: its skeleton passes the geometry probe`, found.panes > 0 && failed.length === 0, found.panes === 0 ? `no pane ${pane}` : failed.map((kind) => `${kind}: ${found[kind].slice(0, 3).join("; ")}`).join(" | "));
};

// The pack at 1440: the palette and the notification settings, each from its skeleton to its screen.
{
  const { page, errors, requested, release, hold } = await opened({ width: 1440, height: 1000 }, chrome.address(url));
  await chrome.drawn(page);
  check("the first screen loads main.js and no chunk", requested.length === 0, requested.join(", "));
  await page.evaluate(() => document.activeElement?.blur());
  await page.keyboard.press("Meta+Shift+P");
  check("the palette shows its skeleton while its chunk loads", await shown(page, "#finder-loading", 5000));
  check("opening the palette fetches main.Palette.view.js", requested.includes("main.Palette.view.js"), requested.join(", "));
  check("the palette is not drawn before its chunk", !(await page.$("#finder")));
  await measured(page, "the dropped palette at 1440", "#finder-loading");
  await release();
  check("the palette replaces its skeleton once the chunk arrives", await settled(page, () => document.querySelector("#file-search")?.value === ">" && !document.querySelector("#finder-loading"), null, 5000));
  await page.keyboard.press("Escape");
  await settled(page, () => !document.querySelector("#finder"), null, 3000);
  await page.keyboard.press("Meta+Shift+P");
  check("the palette opens again at once, without fetching its chunk again", (await shown(page, "#finder", 3000)) && requested.filter((name) => name === "main.Palette.view.js").length === 1, requested.join(", "));
  await page.keyboard.press("Escape");
  hold();
  await page.locator('button.wb-status-item[title^="Notifications"]').first().click();
  check("the notification settings show their skeleton while their chunk loads", await shown(page, "#notifications-panel-loading", 5000));
  check("opening them fetches main.Notices.view.js", requested.includes("main.Notices.view.js"), requested.join(", "));
  await measured(page, "the notification panel at 1440", "#notifications-panel-loading");
  await release();
  check("the notification settings replace their skeleton", await settled(page, () => !!document.querySelector("#notifications-panel .notices-kinds") && !document.querySelector("#notifications-panel-loading"), null, 5000));
  check("no page errors in the pack", errors.length === 0, errors.join(" | "));
  await page.close();
}

// The built-in screens: each overlay's skeleton at 1440 and, kept open while the window narrows to a phone's, at 390;
// the header's panels and Projects, which a phone never shows (it has its own screens, below), at 1440.
{
  const { page, errors, release } = await opened({ width: 1440, height: 1000 }, chrome.builtinOnly(url));
  await page.waitForSelector("cds-side-nav-link", { timeout: 120000 });
  const escape = () => page.keyboard.press("Escape");
  const overlay = async (label, opening, pane) => {
    await opening();
    if (await shown(page, pane, 5000)) {
      await measured(page, `${label} at 1440`, `${pane} cds-modal-body`);
      await page.setViewportSize({ width: 390, height: 844 });
      await page.waitForSelector("#mobile-place", { timeout: 10000 }).catch(() => null);
      if (await shown(page, pane, 5000)) await measured(page, `${label} at 390`, `${pane} cds-modal-body`);
      else check(`${label} at 390: its skeleton stays`, false, pane);
      await page.setViewportSize({ width: 1440, height: 1000 });
      await page.waitForSelector("cds-side-nav-link", { timeout: 10000 });
    } else check(`${label} at 1440: its skeleton shows`, false, pane);
    await escape();
    await settled(page, (pane) => !document.querySelector(pane), pane, 3000);
  };
  const clicked = (selector) => () => page.locator(selector).first().click();
  await overlay("the palette, centred", clicked("#find-action"), "#finder-loading");
  await overlay("the phones", clicked("#phones-action"), "#devices-loading");
  await overlay(
    "an Ask thread",
    async () => {
      const line = page.locator("#command-line input");
      await line.click();
      await line.fill("Why");
      await page.waitForSelector("#command-panel #command-mode");
      await page.locator("#command-mode cds-content-switcher-item[value=ask]").click();
      await line.fill("Which ORM does the project use?");
      await line.press("Enter");
    },
    "#ask-loading",
  );
  for (const [label, action, pane] of [
    ["the threads", "#threads-header-action", "#threads-panel-loading"],
    ["the notifications", "#notifications-action", "#notifications-panel-loading"],
  ]) {
    await page.locator(action).click();
    if (await shown(page, pane, 5000)) await measured(page, `${label} at 1440`, pane);
    else check(`${label} at 1440: its skeleton shows`, false, pane);
    await page.locator(action).click();
  }
  await page.locator("cds-side-nav-link", { hasText: "Projects" }).click();
  if (await shown(page, "#hosts-loading", 5000)) await measured(page, "Projects at 1440", "#screen");
  else check("Projects at 1440: its skeleton shows", false);
  await release();
  check("Projects replaces its skeleton", await shown(page, "#hosts", 5000));
  check("no page errors on the built-in screens", errors.length === 0, errors.join(" | "));
  await page.close();
}

// The phone at 390: the palette and the phone's rare screens.
{
  const { page, errors, requested, release } = await opened({ width: 390, height: 844 }, chrome.builtinOnly(url));
  await page.waitForSelector("#mobile-place", { timeout: 120000 });
  check("the phone's first screen loads no chunk", requested.length === 0, requested.join(", "));
  for (const [label, path, title] of [
    ["the phone's threads", "#/threads", "Threads"],
    ["the phone's notifications", "#/notifications", "Notifications"],
    ["the phone's device settings", "#/device", "This device"],
  ]) {
    await page.evaluate((path) => (location.hash = path), path);
    const drawn = await settled(page, (title) => document.querySelector("#mobile-place .mobile-title")?.textContent === title && !!document.querySelector("#mobile-place .cds--skeleton__text"), title, 5000);
    if (drawn) await measured(page, `${label} at 390`, "#mobile-place");
    else check(`${label} at 390: its skeleton shows`, false, path);
  }
  check("the device settings fetch main.Mobile.settings.js", requested.includes("main.Mobile.settings.js"), requested.join(", "));
  await page.keyboard.press("Meta+Shift+P");
  if (await shown(page, "#finder-loading", 5000)) await measured(page, "the palette at 390", "#finder-loading");
  else check("the palette at 390: its skeleton shows", false);
  await page.keyboard.press("Escape");
  await release();
  check("the device settings replace their skeleton", await shown(page, "#mobile-kinds", 5000));
  check("no page errors on the phone", errors.length === 0, errors.join(" | "));
  await page.close();
}

// The pack's review queue and file portal: each skeleton at 1440 and, kept open while the window narrows, at 390; the
// portal from Space on a diff in the queue, once an agent of the sandbox has staged one.
{
  const { page, errors, requested, release, hold } = await opened({ width: 1440, height: 1000 }, chrome.address(url));
  await chrome.drawn(page);
  const waits = () => page.evaluate(() => Number((document.querySelector("#queue-action")?.getAttribute("aria-label")?.match(/Waiting for you: (\d+)/) ?? ["", "0"])[1]));
  await settled(page, () => Number((document.querySelector("#queue-action")?.getAttribute("aria-label")?.match(/Waiting for you: (\d+)/) ?? ["", "0"])[1]) > 0, null, 60000);
  check("an agent of the sandbox stages something for review", (await waits()) > 0);
  const narrowed = async (label, pane) => {
    await measured(page, `${label} at 1440`, `${pane} cds-modal-body`);
    await page.setViewportSize({ width: 390, height: 844 });
    if (await shown(page, pane, 5000)) await measured(page, `${label} at 390`, `${pane} cds-modal-body`);
    else check(`${label} at 390: its skeleton stays`, false, pane);
    await page.setViewportSize({ width: 1440, height: 1000 });
  };
  await page.locator("#queue-action").first().click();
  if (await shown(page, "#queue-loading", 5000)) await narrowed("the review queue", "#queue-loading");
  else check("the review queue at 1440: its skeleton shows", false);
  check("opening the queue fetches main.Queue.view.js", requested.includes("main.Queue.view.js"), requested.join(", "));
  await release();
  check("the review queue replaces its skeleton", (await shown(page, "#queue", 5000)) && !(await page.$("#queue-loading")));
  const diff = () => page.evaluate(() => !!document.querySelector("#queue x-diff"));
  for (let i = 0; i < 20 && !(await diff()); i++) {
    await page.evaluate(() => document.activeElement?.blur());
    await page.keyboard.press("j");
    await page.waitForTimeout(500);
    if (i % 5 === 4 && !(await page.$("#queue"))) await page.locator("#queue-action").first().click();
  }
  if (await diff()) {
    hold();
    await page.evaluate(() => document.activeElement?.blur());
    await page.keyboard.press(" ");
    if (await shown(page, "#portal-loading", 5000)) await narrowed("the file portal", "#portal-loading");
    else check("the file portal at 1440: its skeleton shows", false);
    check("opening a file fetches main.Portal.view.js", requested.includes("main.Portal.view.js"), requested.join(", "));
    await release();
    check("the file portal replaces its skeleton", await settled(page, () => !!document.querySelector("#portal x-editor .cm-content, #portal cds-inline-notification") && !document.querySelector("#portal-loading"), null, 10000));
  } else check("the queue shows a diff to open in the portal", false);
  check("no page errors in the queue and the portal", errors.length === 0, errors.join(" | "));
  await page.close();
}

await browser.close();
child.kill("SIGTERM");
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
