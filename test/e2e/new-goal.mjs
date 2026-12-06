// A new goal always goes somewhere visible (docs/dogfood D28): on a plain repository with the command provider, as the
// person ran sqlgg, a widget goal waits on its Keep or Discard right under its header; New goal (the rail's New and ⌘N)
// leaves the conversation for an empty session, and a long multi-line goal sent from there, with a path and Cyrillic in
// it, starts a goal of its own, or says inline why it waits. The rail, the header and the composer keep their geometry at
// 1440 × 900 and 2000 × 1090.
// Usage: node new-goal.mjs [build dir] [screenshots dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync, chmodSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { probe } from "./geometry-probe.mjs";
import { classicIde } from "./chrome.mjs";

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
const mod = process.platform === "darwin" ? "Meta" : "Control";

// A plain OCaml repository with no widgets/, and the command provider: a script that answers every widget prompt with a
// small widget and every other prompt with no work, so no tokens are spent
const project = mkdtempSync(join(tmpdir(), "teaide-new-goal-"));
const git = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
git("init", "-q", "-b", "main");
git("config", "user.name", "Tester");
git("config", "user.email", "tester@example.com");
mkdirSync(join(project, "src"));
writeFileSync(join(project, "src/cli.ml"), "let () = print_endline \"sqlgg\"\n");
writeFileSync(join(project, "dune-project"), "(lang dune 3.0)\n");
git("add", "-A");
git("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
const model = join(project, ".teaide/model.sh");
writeFileSync(
  model,
  [
    "#!/bin/sh",
    "prompt=$(cat)",
    'case "$prompt" in',
    '  *"You write widgets for TeaIDE"*) printf \'%s\\n\' \'```elm\' \'module Todos exposing (main)\' \'\' \'import Live\' \'import Widget\' \'\' \'\' \'main : Live.Program () () (Widget.Widget ())\' \'main =\' \'    Live.program\' \'        { init = ( (), Cmd.none )\' \'        , update = \\_ model -> ( model, Cmd.none )\' \'        , view = \\_ -> Widget.column [ Widget.heading "Todos", Widget.muted "Nothing to do" ]\' \'        , subscriptions = \\_ -> Sub.none\' \'        }\' \'```\' ;;',
    '  *) printf \'%s\\n\' \'Nothing to change.\' \'\' \'```json\' \'{"target": "project", "no_work": "a test of the shell"}\' \'```\' ;;',
    "esac",
    "",
  ].join("\n"),
);
chmodSync(model, 0o755);
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "command", command: model, args: [] }));

const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const logged = (kind) => events().filter((event) => event.kind === kind);
const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"] });
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
let page;
const open = async (width, height) => {
  const context = await browser.newContext({ viewport: { width, height } });
  const opened = await context.newPage();
  opened.on("pageerror", (error) => errors.push(String(error)));
  await opened.goto(classicIde(url));
  return opened;
};
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((wait) => setTimeout(wait, 200));
  }
};
const shoot = async (name) => shots && (await page.screenshot({ path: join(shots, `new-goal-${name}.png`) }));
const focused = async (selector) =>
  until(async () => {
    await page.locator(selector).first().click();
    await page.waitForTimeout(200);
    return page.evaluate((selector) => document.activeElement?.matches(selector), selector);
  }, 10000);

page = await open(1440, 900);
check("a project opens on Agents, the start prompt alone", await settled(() => !!document.querySelector('#canvas[data-view="start"] .sp-field'), null, 120000));
await focused("#canvas .sp-field");
await page.keyboard.type("сделай виджет с тудушками");
await page.keyboard.press("Enter");
const todos = await until(() => logged("goal.created")[0]?.payload.goal, 15000);
check("the first goal starts", !!todos);
const keep = await until(() => logged("decision.asked").find((event) => /Keep it\?/.test(event.payload.question)), 60000);
check("the maker asks to keep its widget", !!keep, JSON.stringify(logged("agent.failed")));

// What waits for the person sits inline in the turn that asks it, with its actions, whichever agent row is picked
check("Keep or Discard waits inline in the maker's turn", await settled(() => {
  const turn = document.querySelector('#canvas[data-view="agent"] .w-turn');
  const waiting = [...(turn?.querySelectorAll(".w-callout") ?? [])].find((callout) => /Keep it\?/.test(callout.innerText));
  return !!waiting && !!waiting.querySelector('.wb-ruling[data-ruling="Keep"]') && !!waiting.querySelector('.wb-ruling[data-ruling="Discard"]');
}, null, 15000), await page.evaluate(() => document.querySelector('#canvas[data-view="agent"]')?.innerText.slice(0, 400)));
check("the person's words read as their turn, You and how long ago", /You · (now|\d+ min ago)/.test(await page.evaluate(() => document.querySelector('#canvas .w-said')?.innerText ?? "")));
await shoot("waiting-1440");

// The header keeps its rhythm, the rail its inset, at 1440 × 900
const rhythm = () =>
  page.evaluate(() => {
    const canvas = document.querySelector('#canvas[data-view="agent"]');
    const title = canvas?.querySelector(".cds--stack-horizontal > h3")?.getBoundingClientRect();
    const meta = [...(canvas?.querySelectorAll(".cds--stack-horizontal:has(> h3) ~ *") ?? [])].map((node) => node.getBoundingClientRect()).filter((box) => box.height > 0);
    const meter = canvas?.querySelector(".cds--progress-bar")?.getBoundingClientRect();
    return { title: title && [Math.round(title.top), Math.round(title.bottom)], meta: meta[0] && [Math.round(meta[0].top), Math.round(meta[0].bottom)], meter: meter && Math.round(meter.top) };
  });
const railed = () =>
  page.evaluate(() => {
    const rail = document.querySelector("#canvas .w-rail");
    const icons = [...(rail?.querySelectorAll(".w-row-icon, .w-row x-icon") ?? [])].map((icon) => Math.round(icon.getBoundingClientRect().left));
    const search = rail?.querySelector("cds-search")?.getBoundingClientRect();
    const glyph = rail?.querySelector("cds-search")?.shadowRoot?.querySelector("svg, .cds--search-magnifier-icon")?.getBoundingClientRect();
    const box = rail?.getBoundingClientRect();
    return { box: box && [Math.round(box.left), Math.round(box.right)], icons, search: search && [Math.round(search.left), Math.round(search.top), Math.round(search.right), Math.round(search.bottom)], glyph: glyph && [Math.round(glyph.left), Math.round(glyph.top)] };
  });
const whole = (found) => [...(found.clipped ?? []), ...(found.gaps ?? []), ...(found.fields ?? [])];
for (const [width, height] of [
  [1440, 900],
  [2000, 1090],
]) {
  if (width !== 1440) {
    await page.context().close();
    page = await open(width, height);
    await settled(() => !!document.querySelector('#canvas[data-view="agent"] .cds--stack-horizontal > h3'), null, 60000);
  }
  await page.waitForTimeout(500);
  const header = await rhythm();
  check(`${width} × ${height}: the goal's title, its meta line and its meter keep their rhythm`, !!header.title && !!header.meta && header.meta[0] - header.title[1] <= 16 && header.meter - header.meta[1] <= 24, JSON.stringify(header));
  const rail = await railed();
  check(`${width} × ${height}: the rail's rows keep the 16 px inset`, rail.icons.length > 0 && rail.icons.every((left) => left >= rail.box[0] + 16), JSON.stringify(rail));
  check(`${width} × ${height}: the search field sits on the rail's inset with its magnifier inside it`, !!rail.search && rail.search[0] === rail.box[0] + 16 && (!rail.glyph || (rail.glyph[0] >= rail.search[0] && rail.glyph[1] >= rail.search[1] && rail.glyph[1] < rail.search[3])), JSON.stringify(rail));
  const found = await page.evaluate(probe, { pane: "#canvas .w-rail", inset: 16, top: 8 });
  check(`${width} × ${height}: every text in the rail keeps its inset (${found.texts} texts)`, found.inset.length === 0, found.inset.slice(0, 3).join("; "));
  check(`${width} × ${height}: nothing in the rail is cut or covered, no hole in it, its field's icons inside it`, whole(found).length === 0, whole(found).slice(0, 3).join("; "));
  const transcript = await page.evaluate(probe, { pane: '#canvas[data-view="agent"]', inset: 16, top: 8 });
  check(`${width} × ${height}: nothing in the transcript is cut or covered, no hole in it, its fields whole`, whole(transcript).length === 0, whole(transcript).slice(0, 3).join("; "));
  await shoot(`rail-${width}`);
  await page.keyboard.press(`${mod}+e`);
  await settled(() => document.querySelector(".wb")?.dataset.code === "shown", null, 5000);
  await page.waitForTimeout(600);
  const opened = await rhythm();
  check(`${width} × ${height} with the code panel open: the header keeps its rhythm`, !!opened.title && !!opened.meta && opened.meta[0] - opened.title[1] <= 16, JSON.stringify(opened));
  const besideFound = await page.evaluate(probe, { pane: "#canvas .w-rail", inset: 16, top: 8 });
  check(`${width} × ${height} with the code panel open: nothing in the rail is cut or covered, no hole in it`, whole(besideFound).length === 0, whole(besideFound).slice(0, 3).join("; "));
  const beside = await railed();
  check(`${width} × ${height} with the code panel open: the rail keeps its inset where it shows`, !beside.box || beside.box[1] === beside.box[0] || beside.icons.every((left) => left >= beside.box[0] + 16), JSON.stringify(beside));
  await shoot(`code-${width}`);
  await page.keyboard.press(`${mod}+e`);
  await settled(() => document.querySelector(".wb")?.dataset.code === "hidden", null, 5000);
}

// New chat: a clear action at the top of the rail, ⌘N in its tooltip; a small link beside the composer's switch
const newButton = page.locator('#canvas .w-rail .wb-ruling[data-ruling="New chat"]');
check("the rail starts with New chat", (await newButton.count()) === 1 && /⌘N/.test((await newButton.getAttribute("title")) ?? ""));
check("the composer says which chat it replies in, and offers a small New chat", /^Reply in “сделай виджет с тудушками”…$/.test((await page.locator("#canvas .wb-composer-field").getAttribute("placeholder")) ?? "") && (await page.locator("#canvas .wb-composer-new").count()) === 1, await page.locator("#canvas .wb-composer-field").getAttribute("placeholder"));
await newButton.click();
check("New chat leaves the conversation for an empty chat: nothing picked, the composer asks for a new chat", await settled(() => !document.querySelector("#canvas .w-rail .w-row-picked") && /new chat/i.test(document.querySelector("#canvas .wb-composer-field, #canvas .sp-field")?.getAttribute("placeholder") ?? ""), null, 10000));
await shoot("new");

// The long, multi-line goal the person sent from there starts a goal, or says why it waits
const text =
  "виджет: тестер запросов sqlgg — слева поле SQL, справа результат _build/default/src/cli.exe с выбором -gen (caml, cxx, java, xml) и\n    -dialect (mysql, postgresql, sqlite, tidb): сигнатура, параметры, тип строки; ошибки с номером строки";
const field = (await page.locator("#canvas .wb-composer-field").count()) > 0 ? "#canvas .wb-composer-field" : "#canvas .sp-field";
await focused(field);
await page.locator(field).fill(text);
await page.locator(field).press("Enter");
const created = await until(() => logged("goal.created").find((event) => event.payload.text === text), 15000);
check("the long goal reaches the core as a goal of its own, not a follow-up", !!created && !logged("goal.followed").length, JSON.stringify(logged("goal.created").map((event) => event.payload.text.slice(0, 40))));
check("and the conversation shows it", await settled(() => /тестер запросов sqlgg/.test(document.querySelector('#canvas[data-view="agent"]')?.innerText ?? ""), null, 30000));
await shoot("sent");

// ⌘N from the composer does the same
await focused("#canvas .wb-composer-field");
await page.keyboard.press(`${mod}+n`);
check("⌘N opens an empty chat too", await settled(() => !document.querySelector("#canvas .w-rail .w-row-picked"), null, 5000));

check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
