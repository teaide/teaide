// A widget's canvas drawn by the shell (docs/apps.md "Canvas and GLSL"): the Classic IDE's Agents' work view
// (packs/classic-ide/IdeWork.elm) draws the agents' ribbons with shaders in <x-drawing> (shell/www/drawing.js), from
// agents seeded in the journal. At 1440 and at 390 the canvas holds coloured pixels read back from its own buffer, its
// backing store is its box times devicePixelRatio and its pane passes the geometry probe; a press on a ribbon reaches
// the widget as Canvas.Pointer and names the agent; moving the view to another dock keeps the same element (===) and
// its compiled shaders; a lost GL context is restored; under prefers-reduced-motion the clock stands still until Play.
// Usage: node drawing.mjs [build dir] [screenshots dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { probe } from "./geometry-probe.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
if (shots) mkdirSync(shots, { recursive: true });
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-drawing-"));
const git = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
git("init", "-q", "-b", "main");
git("config", "user.name", "Tester");
git("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# Report\n");
git("add", "-A");
git("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide/log"), { recursive: true });
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\n", { flag: "a" });
mkdirSync(join(project, "widgets"));
writeFileSync(join(project, "widgets/AgentsWork.elm"), readFileSync(join(root, "packs/classic-ide/IdeWork.elm"), "utf8").replace("module IdeWork exposing", "module AgentsWork exposing"));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/arranging.json") }));
const now = Date.now() / 1000;
const seeds = [
  [-1500, "goal.created", { goal: "g1", text: "Add CSV export of the report" }],
  [-1500, "agent.spawned", { agent: "plan", goal: "g1", parent: null, task: "Plan the export", title: "Plan the export" }],
  [-1320, "agent.finished", { agent: "plan", summary: "three parts" }],
  [-1300, "agent.spawned", { agent: "csv", goal: "g1", parent: "plan", task: "Write Csv.encode", title: "Write Csv.encode" }],
  [-1300, "agent.spawned", { agent: "cli", goal: "g1", parent: "plan", task: "Add the --csv flag", title: "Add the --csv flag" }],
  [-1300, "agent.spawned", { agent: "tests", goal: "g1", parent: "plan", task: "Test the export", title: "Test the export" }],
  [-1100, "agent.step", { agent: "tests", step: 1, description: "writes test_csv.ml" }],
  [-900, "agent.failed", { agent: "tests", reason: "dune test: 2 failed" }],
  [-840, "agent.step", { agent: "csv", step: 1, description: "writes Csv.encode" }],
  [-600, "agent.step", { agent: "cli", step: 1, description: "reads main.ml" }],
  [-420, "decision.asked", { decision: "d1", agent: "cli", question: "Name the flag --csv or --format=csv?", options: ["--csv", "--format=csv"] }],
  [-300, "agent.spawned", { agent: "docs", goal: "g1", parent: "plan", task: "Document the export", title: "Document the export" }],
  [-120, "agent.step", { agent: "docs", step: 1, description: "edits README.md" }],
];
writeFileSync(join(project, ".teaide/log/events.jsonl"), seeds.map(([at, kind, payload], index) => JSON.stringify({ seq: index + 1, ts: now + at, session: "s_seed", kind, payload })).join("\n") + "\n");

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"] });
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const address = new URL(url);
address.searchParams.set("workspace", "classic-ide");
address.searchParams.set("layout", "Code");
address.searchParams.set("arrangement", "workbench");

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2 });
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const pane = '.wb-layer > [data-surface="view:work"]';
const drawing = `${pane} x-drawing`;
const frames = () => page.evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))));
const read = (selector) => {
    const element = document.querySelector(selector);
    const canvas = element?.shadowRoot?.querySelector("canvas");
    const gl = canvas?.getContext("webgl");
    if (!gl) return null;
    const bytes = new Uint8Array(canvas.width * canvas.height * 4);
    gl.readPixels(0, 0, canvas.width, canvas.height, gl.RGBA, gl.UNSIGNED_BYTE, bytes);
    let coloured = 0;
    for (let at = 0; at < bytes.length; at += 4) if (bytes[at + 3] > 200 && Math.max(bytes[at], bytes[at + 1], bytes[at + 2]) - Math.min(bytes[at], bytes[at + 1], bytes[at + 2]) > 80) coloured++;
    const box = element.getBoundingClientRect();
    return { coloured, width: canvas.width, height: canvas.height, box: { left: box.left, right: box.right, width: box.width, height: box.height }, ratio: devicePixelRatio };
};
const pixels = () => page.evaluate(read, drawing);
const sized = (read) => !!read && Math.abs(read.width - Math.round(read.box.width * read.ratio)) <= 1 && Math.abs(read.height - Math.round(read.box.height * read.ratio)) <= 1;
const measure = async (on, label, frame) => {
  const found = await on.evaluate(probe, { pane: frame, inset: 16, top: 8 });
  const all = ["inset", "edge", "words", "rhythm", "clipped", "gaps", "fields", "sideways"].flatMap((key) => found[key].map((finding) => `${key}: ${finding}`));
  check(`${label}: the pane passes the geometry probe`, found.panes > 0 && all.length === 0, found.panes === 0 ? "no pane" : all.slice(0, 6).join("; "));
};
// Each ribbon named at its left (Widget.labelled): a row a lane, its middle on the lane's middle, left of the canvas,
// inside the screen, the title and the state word read whole or the title ellipsised before the word.
const named = (frame) => {
  const canvas = document.querySelector(`${frame} x-drawing`);
  const rows = [...document.querySelectorAll(`${frame} .w-labelled-row`)];
  if (!canvas || rows.length === 0) return null;
  const box = canvas.getBoundingClientRect();
  const pitch = box.height / rows.length;
  return {
    texts: rows.map((row) => `${row.querySelector(".w-labelled-label").textContent} · ${row.querySelector(".w-labelled-note").textContent}`),
    aligned: rows.every((row, index) => {
      const at = row.getBoundingClientRect();
      return Math.abs(at.top + at.height / 2 - (box.top + pitch * (index + 0.5))) <= 1;
    }),
    beside: rows.every((row) => row.getBoundingClientRect().right <= box.left),
    inside: rows.every((row) => row.getBoundingClientRect().left >= 0 && row.getBoundingClientRect().right <= innerWidth),
    notes: rows.every((row) => {
      const note = row.querySelector(".w-labelled-note");
      return note.scrollWidth <= note.clientWidth + 1 && note.getBoundingClientRect().right <= row.getBoundingClientRect().right + 1;
    }),
  };
};
const labelled = async (on, label, frame) => {
  const found = await on.evaluate(named, frame);
  check(
    `${label}: each ribbon is named at its left, with a word for its state`,
    !!found && found.texts.length === 5 && found.texts[0] === "Plan the export · done" && found.texts.some((text) => text.endsWith("· needs you")) && found.texts.some((text) => text.endsWith("· broken")) && found.aligned && found.beside && found.inside && found.notes,
    JSON.stringify(found),
  );
};
const shoot = async (on, frame, name) => {
  if (!shots) return;
  const box = await on.locator(frame).first().boundingBox();
  if (box) await on.screenshot({ path: join(shots, name), clip: { x: box.x, y: box.y, width: box.width, height: Math.min(box.height, 480) } });
};

const license = await page.request.get(new URL("dartea.LICENSE.txt", url).toString());
check("the shell serves dartea.LICENSE.txt as plain text", license.status() === 200 && /^text\/plain/.test(license.headers()["content-type"] ?? ""), `${license.status()} ${license.headers()["content-type"]}`);
await page.goto(address.toString());
await page.waitForSelector('.ui-ide-tabbar cds-tab[data-view="work"]', { timeout: 120000 });
await page.locator('.ui-ide-tabbar cds-tab[data-view="work"]').click();
check("the Agents' work view draws a WebGL canvas", await settled((selector) => document.querySelector(selector)?.dataset.kind === "gl" && document.querySelector(selector)?.shadowRoot?.querySelector("canvas")?.width > 0, drawing, 30000));
await frames();
const wide = await pixels();
check("at 1440 the canvas holds the agents' coloured ribbons, read back from its buffer", !!wide && wide.coloured > 2000, JSON.stringify(wide));
check("at 1440 its backing store is its box times devicePixelRatio", sized(wide), JSON.stringify(wide));
check("the legend counts the agents by state", await settled((selector) => /Working 2/.test(document.querySelector(selector)?.textContent ?? "") && /Needs you 1/.test(document.querySelector(selector)?.textContent ?? "") && /Done 1/.test(document.querySelector(selector)?.textContent ?? "") && /Broken 1/.test(document.querySelector(selector)?.textContent ?? ""), pane, 10000), await page.locator(pane).textContent());
await measure(page, "1440, bottom panel", pane);
await labelled(page, "1440", pane);
await shoot(page, pane, "drawing-work-1440.png");

const box = await page.locator(drawing).boundingBox();
await page.mouse.click(box.x + box.width * 0.9, box.y + 12);
check("a press on the top ribbon reaches the widget as a pointer and names its agent", await settled((selector) => /Plan the export: done/.test(document.querySelector(selector)?.textContent ?? ""), pane, 10000), await page.locator(pane).textContent());
check("the shaders were compiled once, though the picture changed", (await page.locator(drawing).evaluate((element) => element.dataset.compiled)) === "1", await page.locator(drawing).evaluate((element) => element.dataset.compiled));

const running = await page.locator(drawing).evaluate((element) => new Promise((done) => {
  const first = element.seconds();
  setTimeout(() => done({ clock: element.dataset.clock, moved: element.seconds() - first }), 400);
}));
check("the shell's clock runs the shimmer", running.clock === "running" && running.moved > 0.2, JSON.stringify(running));

await page.evaluate((selector) => (window.kept = document.querySelector(selector)), drawing);
await page.locator('.ui-ide-tabbar [data-view-menu="work"]').click();
await page.locator('.ui-ide-tabbar [data-view-menu="work"] cds-menu-item[label="Move to the right dock"]').click();
check("the view menu moves Agents' work to the right dock", await settled(() => document.querySelector('.ui-ide-stack[data-view-drop="right"] > cds-contained-list')?.getAttribute("label") === "Agents' work", null, 5000));
check("the moved canvas is the same element", await page.evaluate((selector) => !!window.kept && document.querySelector(selector) === window.kept && window.kept.isConnected, drawing));
await settled((selector) => {
  const element = document.querySelector(selector);
  const canvas = element?.shadowRoot?.querySelector("canvas");
  return !!canvas && Math.abs(canvas.width - Math.round(element.getBoundingClientRect().width * devicePixelRatio)) <= 1;
}, drawing, 5000);
await frames();
const moved = await pixels();
check("in the right dock it is redrawn at its new width", sized(moved) && moved.coloured > 500 && moved.width < wide.width, JSON.stringify(moved));
check("and kept its compiled shaders", (await page.locator(drawing).evaluate((element) => element.dataset.compiled)) === "1");

await page.locator(drawing).evaluate((element) => {
  const lose = element.shadowRoot.querySelector("canvas").getContext("webgl").getExtension("WEBGL_lose_context");
  window.lose = lose;
  lose.loseContext();
});
check("a lost context is noticed", await settled((selector) => document.querySelector(selector)?.dataset.context === "lost", drawing, 5000));
await page.evaluate(() => window.lose.restoreContext());
check("and restored", await settled((selector) => document.querySelector(selector)?.dataset.context === "restored", drawing, 5000));
await frames();
const restored = await pixels();
check("the restored context draws the ribbons again", !!restored && restored.coloured > 500, JSON.stringify(restored));

await page.emulateMedia({ reducedMotion: "reduce" });
check("under prefers-reduced-motion the clock stands still", await settled((selector) => document.querySelector(selector)?.dataset.clock === "paused", drawing, 5000));
const still = await page.locator(drawing).evaluate((element) => new Promise((done) => {
  const first = element.seconds();
  setTimeout(() => done(element.seconds() - first), 400);
}));
check("and its time does not move", still === 0, String(still));
const play = page.locator(`${drawing} >> .play`);
check("a Play button offers to start it", await play.isVisible(), "");
await play.click();
check("Play starts the clock", await settled((selector) => document.querySelector(selector)?.dataset.clock === "running", drawing, 5000));
await play.click();
check("and Pause stops it again", await settled((selector) => document.querySelector(selector)?.dataset.clock === "paused", drawing, 5000));
await page.emulateMedia({ reducedMotion: "no-preference" });

// at 390: the same widget as a project widget, a card of the phone's Widgets page
const phone = await (await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 3, isMobile: true, hasTouch: true })).newPage();
phone.on("pageerror", (error) => errors.push(String(error)));
const mobile = new URL(url);
mobile.searchParams.set("arrangement", "mobile");
mobile.hash = "#/widgets";
await phone.goto(mobile.toString());
const card = ".mobile-page";
const carded = `${card} x-drawing`;
check("at 390 the phone's Widgets page draws the chart", await phone.waitForFunction((selector) => document.querySelector(selector)?.shadowRoot?.querySelector("canvas")?.width > 0, carded, { timeout: 60000 }).then(() => true, () => false));
await phone.evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))));
const narrow = await phone.evaluate(read, carded);
check("at 390 the canvas holds coloured ribbons", !!narrow && narrow.coloured > 500, JSON.stringify(narrow));
check("at 390 its backing store is its box times devicePixelRatio", sized(narrow), JSON.stringify(narrow));
check("at 390 the canvas lies within the screen", !!narrow && narrow.box.left >= 0 && narrow.box.right <= 390, JSON.stringify(narrow));
await measure(phone, "390, the phone's Widgets page", card);
await labelled(phone, "390", card);
await shoot(phone, `${card} .cds--tile:has(x-drawing)`, "drawing-work-390.png");

check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
