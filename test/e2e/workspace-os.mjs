// The workspace program (docs/os.md §2, OS-3) on a taxonomy clone with the replay agents: the Classic IDE pack's
// desktop is the starter of a stack of layers the core builds, hot-reloads and falls back from. Hot reload of the
// person's layer within 500 ms without a page reload; a broken project layer keeps the last good desktop and shows the
// compiler's report; a layer file and the starter's file deleted mid-session never blank the screen; rules fire once
// per trigger; the starter's palette commands and key bindings; an agent proposes a status item through
// os.propose_layer, the review queue shows its preview and capability diff, the person accepts and it shows within
// 500 ms; safe mode in a window (?safe=1) and for the core (--safe).
// Usage: node workspace-os.mjs [build dir] [screenshots dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop, widgetSource } from "./harness.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, cpSync, existsSync, readFileSync, writeFileSync, rmSync, rmdirSync, symlinkSync, renameSync } from "node:fs";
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
const percentile = (values, at) => [...values].sort((a, b) => a - b)[Math.min(values.length - 1, Math.floor(values.length * at))];

const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}
const project = mkdtempSync(join(tmpdir(), "teaide-os-"));
rmdirSync(project);
execFileSync("git", ["clone", "-q", source, project]);
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\nnode_modules\n", { flag: "a" });
mkdirSync(join(project, "widgets"));
for (const file of ["24-Search.elm", "26-SourceControl.elm", "29-Problems.elm"]) writeFileSync(join(project, "widgets", file.replace(/^\d+-/, "")), widgetSource(root, file));
mkdirSync(join(project, ".teaide/workspace"), { recursive: true });
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
const packs = mkdtempSync(join(tmpdir(), "teaide-os-packs-"));
cpSync(join(root, "packs"), packs, { recursive: true, filter: (path) => !path.endsWith("/dune") });
const config = mkdtempSync(join(tmpdir(), "teaide-os-config-"));
const personal = join(config, "workspace", "Personal.elm");
const projectLayer = join(project, ".teaide/workspace/Project.elm");
mkdirSync(join(config, "workspace"), { recursive: true });
const log = () => readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter((line) => line !== "").map((line) => JSON.parse(line));
const logged = (kind) => log().filter((event) => event.kind === kind);

let child = null;
const boot = async (extra = []) => {
  child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", packs, ...extra], {
    stdio: ["ignore", "pipe", "inherit"],
    env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy", TEAIDE_CONFIG: config },
  });
  return new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
};
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const status = (id, text) => `
module ${id === "proj" ? "Project" : "Personal"} exposing (layer)

import Desktop exposing (Side(..), StatusShows(..))
import Layer


layer : Layer.Layer msg
layer =
    Layer.make "${id}"
        (\\_ desktop ->
            Layer.addStatus { id = "${id}", side = Leading, rank = 9, shows = Fact { icon = Nothing, text = "${text}", tip = "${id}", run = Nothing } } desktop
        )
`;

let url = await boot();
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
const errors = [];
page.on("pageerror", (e) => errors.push(`${e}\n${e.stack ?? ""}`));
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shoot = async (name) => shots && (await page.screenshot({ path: join(shots, `os-${name}.png`) }));
const statusText = (id) => page.evaluate((id) => document.querySelector(`[data-status="${id}"]`)?.textContent ?? null, id);
const mod = process.platform === "darwin" ? "Meta" : "Control";
// The time from a file's write to a status item reading what it wrote, sampled every animation frame in the page.
const timed = async (write, id, text) => {
  await page.evaluate(() => (window.seenAt = null));
  const waiting = page.evaluate(
    ([id, text]) =>
      new Promise((done) => {
        const look = () => ((document.querySelector(`[data-status="${id}"]`)?.textContent ?? "") === text ? done(performance.now() + performance.timeOrigin) : requestAnimationFrame(look));
        look();
      }),
    [id, text],
  );
  const began = Date.now();
  write();
  const seen = await Promise.race([waiting, new Promise((r) => setTimeout(() => r(null), 10000))]);
  return seen === null ? null : seen - began;
};

await page.goto(`${url}&workspace=classic-ide&layout=Code`);
check("the pack draws the workbench", await settled(() => document.querySelector(".wb-rail") && document.querySelector(".wb-status"), null, 120000));
check("the desktop is the workspace program's, the starter with its layers", await settled(() => !!document.querySelector('x-surface[surface="ClassicIdeWorkspace"]'), null, 30000));
check("the core logs the stack it built", logged("workspace.built").length >= 1 && logged("workspace.built")[0].payload.stack[0].scope.tag === "starter");
await page.evaluate(() => (window.unreloaded = true));

// the starter's commands and key bindings: the palette offers them, the keys run them in the compositor
const command = async (query) => {
  await page.locator("#command-centre").click();
  await page.waitForSelector("#finder", { timeout: 5000 });
  await page.locator("#file-search input").fill(`>${query}`);
  const found = await settled((query) => [...document.querySelectorAll("#finder [role=option]")].some((option) => option.innerText.includes(query)), query, 5000);
  if (found) await page.locator("#finder [role=option]", { hasText: query }).first().click();
  else await page.keyboard.press("Escape");
  await settled(() => !document.querySelector("#finder"), null, 5000);
  return found;
};
check("the palette offers the starter's commands", (await command("Show the workspace layers")) && (await settled(() => !!document.querySelector('.wb-view[data-view="workspace"]:not([hidden])'), null, 5000)));
check("the workspace view lists the starter", await settled(() => /Starter/.test(document.querySelector('.wb-view[data-view="workspace"]')?.innerText ?? ""), null, 5000));
await page.locator("#command-centre").click();
await page.locator("#file-search input").fill(">Toggle the bottom panel");
check("a command shows the key of the binding that runs it", await settled(() => [...document.querySelectorAll("#finder [role=option]")].some((option) => /Toggle the bottom panel/.test(option.innerText) && /⌘\s*J/.test(option.innerText)), null, 5000));
await page.keyboard.press("Escape");
const bottomHeight = () => page.evaluate(() => document.querySelector('.wb-pane[data-pane="bottom"]')?.getBoundingClientRect().height ?? -1);
const before = await bottomHeight();
await page.locator(".wb-status").click({ position: { x: 600, y: 10 } });
await page.keyboard.press(`${mod}+j`);
check("⌘J, the starter's binding, toggles the bottom panel", await settled((before) => (document.querySelector('.wb-pane[data-pane="bottom"]')?.getBoundingClientRect().height ?? -1) !== before, before, 5000), `${before} → ${await bottomHeight()}`);
await page.keyboard.press(`${mod}+j`);
await settled((before) => Math.abs((document.querySelector('.wb-pane[data-pane="bottom"]')?.getBoundingClientRect().height ?? -1) - before) < 2, before, 5000);
await page.keyboard.press(`${mod}+Shift+e`);
check("⌘⇧E shows the Explorer", await settled(() => !!document.querySelector('.wb-view[data-view="explorer"]:not([hidden])'), null, 5000));

// hot reload: the person's layer saved by hand applies within 500 ms, with no page reload
const reloads = [];
for (let round = 1; round <= 7; round++) reloads.push(await timed(() => writeFileSync(personal, status("focus", `Focus: ${round}`)), "focus", `Focus: ${round}`));
const measured = reloads.filter((value) => value !== null);
check(
  "hot reload of the person's layer: save to painted p95 ≤ 500 ms",
  measured.length === reloads.length && percentile(measured, 0.95) <= 500,
  reloads.map((value) => (value === null ? "never" : `${Math.round(value)}`)).join(", ") + " ms",
);
check("no page reload", await page.evaluate(() => window.unreloaded === true));

// a broken project layer keeps the last good desktop and shows the compiler's report
writeFileSync(projectLayer, status("proj", "Project: good"));
check("the project's layer applies", await settled(() => document.querySelector('[data-status="proj"]')?.textContent === "Project: good", null, 10000));
const broke = await timed(() => writeFileSync(projectLayer, status("proj", "Project: broken").replace("Layer.addStatus", "Layer.addStatus 42")), "layers", "Project layer does not build");
check("a broken project layer is reported in the status bar within 500 ms", broke !== null && broke <= 500, broke === null ? "never" : `${Math.round(broke)} ms`);
check("the last good desktop keeps running: the project's item as it was", (await statusText("proj")) === "Project: good" && (await statusText("focus")) === "Focus: 7");
check("the core logs the failure with the compiler's report", logged("workspace.failed").some((event) => event.payload.scope.tag === "project" && event.payload.failure.tag === "broken"));
check("and that it kept the last good stack", logged("workspace.fell_back").some((event) => event.payload.fallback.tag === "last_good"));
await page.locator('[data-status="layers"]').click();
check("the status item opens the layers, with the compiler's report", await settled(() => /does not build/.test(document.querySelector('.wb-view[data-view="workspace"]')?.innerText ?? "") && /TYPE MISMATCH|is not what I expect|too many arguments/i.test(document.querySelector('.wb-view[data-view="workspace"]')?.innerText ?? ""), null, 5000), (await page.evaluate(() => document.querySelector('.wb-view[data-view="workspace"]')?.innerText ?? "")).slice(0, 300));
await shoot("broken-layer");
writeFileSync(projectLayer, status("proj", "Project: fixed"));
check("fixing the layer applies it and clears the report", await settled(() => document.querySelector('[data-status="proj"]')?.textContent === "Project: fixed" && !document.querySelector('[data-status="layers"]'), null, 10000));

// a layer that binds a system key does not build
writeFileSync(
  personal,
  status("focus", "Focus: keys").replace("            Layer.addStatus", "            Layer.bind { chord = { key = \"p\", modifiers = [ Desktop.Mod ] }, run = Action.Palette \"\", when = Desktop.Always } <|\n            Layer.addStatus").replace("import Layer", "import Action\nimport Layer"),
);
check("a layer that binds ⌘P, a system key, does not build", await settled(() => /Person layer does not build/.test(document.querySelector('[data-status="layers"]')?.textContent ?? ""), null, 10000));
check("and the failure names the system key", logged("workspace.failed").some((event) => event.payload.failure.tag === "binds_system_key" && event.payload.failure.chord === "Mod+p"));

// rules fire once per trigger: entering Review hides the evidence, the person shows it again, a reload of the
// desktop does not hide it again, entering Review again does
writeFileSync(personal, status("focus", "Focus: rules").replace("            Layer.addStatus", "            Layer.addRule { on = Desktop.Entered \"Review\", run = Action.Hide \"evidence\" } <|\n            Layer.addStatus").replace("import Layer", "import Action\nimport Layer"));
await settled(() => document.querySelector('[data-status="focus"]')?.textContent === "Focus: rules", null, 10000);
const rightWidth = () => page.evaluate(() => document.querySelector('.wb-pane[data-pane="right"]')?.getBoundingClientRect().width ?? -1);
await command("Switch to the Review layout");
check("entering Review runs the rule once: the evidence's dock hides", await settled(() => (document.querySelector('.wb-pane[data-pane="right"]')?.getBoundingClientRect().width ?? -1) === 0, null, 5000), String(await rightWidth()));
await command("Show the agent's evidence");
check("the person shows it again", await settled(() => (document.querySelector('.wb-pane[data-pane="right"]')?.getBoundingClientRect().width ?? 0) > 100, null, 5000));
writeFileSync(personal, status("focus", "Focus: rules again").replace("            Layer.addStatus", "            Layer.addRule { on = Desktop.Entered \"Review\", run = Action.Hide \"evidence\" } <|\n            Layer.addStatus").replace("import Layer", "import Action\nimport Layer"));
await settled(() => document.querySelector('[data-status="focus"]')?.textContent === "Focus: rules again", null, 10000);
await page.waitForTimeout(500);
check("a reload of the desktop does not run the rule again", (await rightWidth()) > 100, String(await rightWidth()));
await command("Switch to the Code layout");
await command("Switch to the Review layout");
check("entering Review again runs it again", await settled(() => (document.querySelector('.wb-pane[data-pane="right"]')?.getBoundingClientRect().width ?? -1) === 0, null, 5000));
await command("Show the agent's evidence");
await command("Switch to the Code layout");

// deleting a layer's file mid-session falls back without a blank screen
let blank = 0;
const watching = page.evaluate(() => (window.blankFrames = 0, window.watchBlank = setInterval(() => { if (!document.querySelector(".wb-rail") || !document.querySelector(".wb-status")) window.blankFrames += 1; }, 16)));
await watching;
rmSync(personal);
check("deleting the person's layer drops what it added", await settled(() => !document.querySelector('[data-status="focus"]'), null, 10000));
const starterFile = join(packs, "classic-ide", "ClassicIde.elm");
renameSync(starterFile, starterFile + ".away");
await page.waitForTimeout(1500);
check("deleting the starter's file keeps the running desktop", (await statusText("proj")) === "Project: fixed" && !!(await page.$(".wb-rail")));
renameSync(starterFile + ".away", starterFile);
blank = await page.evaluate(() => (clearInterval(window.watchBlank), window.blankFrames));
check("the screen was never blank while files went", blank === 0, `${blank} samples without the workbench`);

// an agent proposes a status item through os.propose_layer; the queue shows its preview and capability diff; the
// person accepts and it shows within 500 ms, with no page reload
await page.locator(".wb-composer-field").click();
await page.keyboard.type("Add a deploys status item");
await page.keyboard.press("Enter");
check("the proposal reaches the log", await settled(() => true, null, 10).then(async () => {
  for (let tries = 0; tries < 300; tries++) {
    if (logged("layer.proposed").length > 0) return true;
    await page.waitForTimeout(200);
  }
  return false;
}));
const proposed = logged("layer.proposed")[0]?.payload;
check("the preview names the new status item, and nothing else", (proposed?.changes ?? []).length === 1 && proposed.changes[0].tag === "adds" && proposed.changes[0].part.tag === "status_item" && proposed.changes[0].name === "Deploys: 2 running", JSON.stringify(proposed?.changes ?? []));
check("its capability diff is computed: nothing it could not do", Array.isArray(proposed?.capabilities) && proposed.capabilities.length === 0, JSON.stringify(proposed?.capabilities));
check("nothing changed before the person accepts", !existsSync(personal) && (await statusText("deploys")) === null);
await page.locator("#queue-action").click();
check("the review card is the workspace change", await settled(() => /Workspace change: adds the status item “Deploys: 2 running”/.test(document.querySelector("cds-modal#queue cds-modal-heading")?.textContent ?? ""), null, 10000), await page.evaluate(() => document.querySelector("cds-modal#queue cds-modal-heading")?.textContent ?? "no card"));
check("the card previews the status bar after, the new item marked", await settled(() => [...document.querySelectorAll("cds-modal#queue .queue-status-item--changed")].some((item) => item.textContent === "Deploys: 2 running"), null, 5000));
check("the card shows the capability diff", /Nothing new/.test(await page.evaluate(() => document.querySelector("cds-modal#queue .queue-capabilities")?.textContent ?? "")));
check("the card shows the layer's source", /Deploys: 2 running/.test(await page.evaluate(() => document.querySelector("cds-modal#queue cds-code-snippet")?.textContent ?? "")));
await shoot("review-card");
const accepted = await timed(() => page.locator("cds-modal#queue cds-modal-footer-button", { hasText: "Accept" }).click(), "deploys", "Deploys: 2 running");
check("accepted, the status item shows within 500 ms", accepted !== null && accepted <= 500, accepted === null ? "never" : `${Math.round(accepted)} ms`);
check("without a page reload", await page.evaluate(() => window.unreloaded === true));
check("Accept wrote the person's layer", existsSync(personal) && /Deploys: 2 running/.test(readFileSync(personal, "utf8")));
check("the log records the acceptance", logged("layer.accepted").length === 1);
await shoot("deploys");

// safe mode in this window: the starter alone, the layers off and said so
await page.goto(`${url}&workspace=classic-ide&layout=Code&safe=1`);
check("?safe=1 draws the starter alone", await settled(() => !!document.querySelector('x-surface[surface="ClassicIde"]') && !document.querySelector('x-surface[surface="ClassicIdeWorkspace"]') && !!document.querySelector(".wb-status-item"), null, 30000));
check("in safe mode the layers' items are gone", await settled(() => !document.querySelector('[data-status="deploys"]') && !document.querySelector('[data-status="proj"]'), null, 10000));
check("the status bar says the layers are off", await settled(() => /layers? off/.test(document.querySelector('[data-status="layers"]')?.textContent ?? ""), null, 10000), await statusText("layers"));
check("Leave safe mode brings them back", (await command("Leave safe mode")) && (await settled(() => document.querySelector('[data-status="deploys"]')?.textContent === "Deploys: 2 running", null, 10000)));

// --safe: the core builds the starter alone
await page.close();
stop(child);
await new Promise((r) => child.once("exit", r));
url = await boot(["--safe"]);
const safe = await browser.newPage({ viewport: { width: 1440, height: 900 } });
safe.on("pageerror", (e) => errors.push(`${e}\n${e.stack ?? ""}`));
await safe.goto(`${url}&workspace=classic-ide&layout=Code`);
check("--safe: the workbench draws", await safe.waitForFunction(() => document.querySelector(".wb-rail") && document.querySelector(".wb-status-item"), null, { timeout: 120000 }).then(() => true, () => false));
check("--safe: the core builds the starter alone", await safe.waitForFunction(() => /Safe mode/.test(document.querySelector('[data-status="layers"]')?.textContent ?? ""), null, { timeout: 30000 }).then(() => true, () => false));
check("--safe: no layer's item shows", !(await safe.$('[data-status="deploys"]')) && !(await safe.$('[data-status="proj"]')));
check("--safe: the log says so", logged("workspace.built").some((event) => event.payload.mode.tag === "safe" && event.payload.stack.length === 1));
await safe.close();

check("no page errors", errors.length === 0, errors.join("\n").slice(0, 600));
await browser.close();
stop(child);
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length} of ${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
