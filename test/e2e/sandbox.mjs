import { chromium } from "playwright-core";
import { spawn } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, readFileSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  if (!ok) console.log(`FAIL  ${name}${detail ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-sandbox-"));
mkdirSync(join(project, "widgets"));
writeFileSync(join(project, "widgets/AgentBoard.elm"), `module AgentBoard exposing (main)

import Bus exposing (Agent)
import Widget exposing (Widget)


main =
    Widget.live Bus.agents view


view : List Agent -> Widget msg
view agents =
    Widget.panel ("Агенты: " ++ String.fromInt (List.length agents))
        [ Widget.table [ "задача", "состояние" ] (List.map (\\a -> [ Widget.text a.task, Widget.status a.state a.doing ]) agents) ]
`);
writeFileSync(join(project, "widgets/Notes.elm"), `module Notes exposing (main)

import Bus
import Live
import Widget exposing (Widget)


type alias Model =
    { notes : List String, presses : Int, waiting : Int }


type Msg
    = Noted String
    | Pressed
    | Heard Bus.Budget


main =
    Live.program
        { init = ( { notes = [], presses = 0, waiting = 0 }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \\_ -> Bus.on Bus.budget Heard
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Noted note ->
            ( { model | notes = note :: model.notes }, Cmd.none )

        Pressed ->
            ( { model | presses = model.presses + 1 }, Cmd.none )

        Heard budget ->
            ( { model | waiting = budget.waiting }, Cmd.none )


view : Model -> Widget Msg
view model =
    Widget.panel "Заметки"
        ([ Widget.line [ Widget.button ("нажато " ++ String.fromInt model.presses) Pressed, Widget.muted ("ждут тебя: " ++ String.fromInt model.waiting) ]
         , Widget.field "Новая заметка (Enter)" Noted
         ]
            ++ List.map Widget.text model.notes
        )
`);
writeFileSync(join(project, "widgets/Broken.elm"), `module Broken exposing (main)

import Bus
import Widget exposing (Widget)


main =
    Widget.live Bus.budget (\\budget -> Widget.text budget.tokens)
`);
const child = spawn(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], {
  stdio: ["ignore", "pipe", "inherit"],
});
process.on("exit", () => child.kill());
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
page.on("request", (r) => !r.url().startsWith(new URL(url).origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
await page.goto(url);

const waiting = () => page.evaluate(() => Number((document.querySelector("#queue-action")?.getAttribute("aria-label").match(/ждёт тебя: (\d+)/) ?? ["", "0"])[1]));
const openQueue = () => page.click("#queue-action");
const showWidgets = () => page.locator("cds-header-nav-item", { hasText: "Виджеты" }).click();
await page.waitForFunction(() => Number(document.querySelector("#queue-action cds-badge-indicator")?.getAttribute("count") ?? "0") > 0, null, { timeout: 40000 });
check("«ждёт тебя» appears when an agent stages a diff or asks", (await waiting()) > 0);
await page.waitForTimeout(6000);
if (shots) await page.screenshot({ path: join(shots, "sandbox-canvas.png") });
check("an agent node that waits is marked", (await page.locator(".node.needs-you").count()) > 0);

await openQueue();
await page.waitForSelector("#queue");
check("the queue opens over the canvas", true);

const kind = () => page.evaluate(() => (document.querySelector("#queue x-diff") ? "diff" : document.querySelector("#queue cds-modal-body cds-button") ? "question" : "empty"));
let sawDiff = false;
let sawQuestion = false;
for (let i = 0; i < 12 && !(sawDiff && sawQuestion); i++) {
  const now = await kind();
  if (now === "diff" && !sawDiff) {
    await page.waitForFunction(() => document.querySelector("#queue x-diff .cm-merge-b .cm-content")?.textContent.length > 0, null, { timeout: 5000 });
    if (shots) await page.screenshot({ path: join(shots, "sandbox-diff.png") });
    check("a diff shows side by side in CodeMirror", true);
    const claim = await page.evaluate(() => document.querySelector("#queue cds-modal-heading")?.innerText ?? "");
    await page.keyboard.press("a");
    await page.waitForFunction((c) => (document.querySelector("#queue cds-modal-heading")?.innerText ?? "") !== c, claim, { timeout: 5000 }).catch(() => {});
    check("A accepts the diff: it leaves the queue", (await page.evaluate(() => document.querySelector("#queue cds-modal-heading")?.innerText ?? "")) !== claim, claim);
    sawDiff = true;
  } else if (now === "question" && !sawQuestion) {
    const question = await page.evaluate(() => document.querySelector("#queue cds-modal-heading")?.innerText ?? "");
    await page.click("#queue cds-modal-body cds-button");
    await page.waitForTimeout(600);
    const still = await page.evaluate((q) => [...document.querySelectorAll("#queue cds-modal-heading, .node.needs-you")].some((n) => n.innerText.includes(q)), question);
    check("answering a question removes it from the queue", !still, question);
    sawQuestion = true;
  } else {
    await page.keyboard.press("j");
    await page.waitForTimeout(1500);
  }
}

const returnable = async () => {
  for (let i = 0; i < 20; i++) {
    if ((await kind()) === "diff") return true;
    await page.keyboard.press("j");
    await page.waitForTimeout(1000);
  }
  return false;
};
if (await returnable()) {
  await page.keyboard.press("r");
  await page.waitForTimeout(200);
  const focused = await page.evaluate(() => document.activeElement?.id);
  check("R focuses the note field", focused === "return-note", String(focused));
  await page.keyboard.type("вынеси quote в отдельный модуль");
  await page.keyboard.press("Enter");
  await page.waitForFunction(() => [...document.querySelectorAll(".node")].some((n) => /переделывает/.test(n.innerText)), null, { timeout: 8000 }).then(
    () => check("a returned diff goes back to its agent with the note", true),
    () => check("a returned diff goes back to its agent with the note", false),
  );
}

await page.keyboard.press("Escape");
await page.waitForTimeout(200);
check("Esc closes the queue", (await page.locator("#queue").count()) === 0);

await page.locator("#command-line input").fill("Добавить тёмную тему");
await page.locator("#command-line input").press("Enter");
await page.waitForFunction(() => [...document.querySelectorAll(".node.goal")].some((n) => /тёмную тему/.test(n.innerText)), null, { timeout: 8000 }).then(
  () => check("the command line grows a new goal in the sandbox", true),
  () => check("the command line grows a new goal in the sandbox", false),
);

await page.evaluate(() => document.activeElement?.blur());
await page.keyboard.press(" ");
await page.waitForSelector("#finder", { timeout: 3000 }).then(() => check("Space on the canvas opens file search", true), () => check("Space on the canvas opens file search", false));
await page.locator("#file-search input").fill("router");
await page.waitForFunction(() => /src\/http\/router\.ml/.test(document.querySelector("#finder")?.innerText ?? ""), null, { timeout: 3000 }).then(
  () => check("the core answers the search with project files", true),
  () => check("the core answers the search with project files", false),
);
await page.locator("#file-search input").press("Enter");
await page.waitForFunction(() => document.querySelector("#portal x-editor .cm-content")?.textContent.includes("routes"), null, { timeout: 5000 }).then(
  () => check("Enter opens the file in the portal", true),
  async () => check("Enter opens the file in the portal", false, JSON.stringify(await page.evaluate(() => ({ finder: !!document.querySelector("#finder"), finderText: document.querySelector("#finder")?.innerText.slice(0, 120), portal: document.querySelector("#portal")?.innerText.slice(0, 120), notices: [...document.querySelectorAll(".notice")].map((n) => n.getAttribute("title")), active: document.activeElement?.tagName })))),
);
check("the portal opens read-only", (await page.getAttribute("#portal .cm-content", "contenteditable", { timeout: 5000 }).catch(() => "missing")) === "false");
if (shots) await page.screenshot({ path: join(shots, "sandbox-portal.png") });
await page.evaluate(() => document.activeElement?.blur());
await page.keyboard.press("e");
await page.waitForTimeout(200);
check("E switches the portal to editing", (await page.getAttribute("#portal .cm-content", "contenteditable")) === "true");
await page.keyboard.press("Meta+ArrowDown");
await page.keyboard.type("(* поправил руками *)\n");
await page.keyboard.press("Meta+s");
await page.waitForFunction(() => [...document.querySelectorAll("#notices .notice")].some((n) => /ушла в очередь/.test(n.getAttribute("title") ?? "")), null, { timeout: 5000 }).then(
  () => check("⌘S stages the edit as a diff", true),
  () => check("⌘S stages the edit as a diff", false),
);
await page.keyboard.press("Escape");
await page.waitForTimeout(200);
check("Esc closes a portal whose edits were sent", (await page.locator("#portal").count()) === 0);
await openQueue();
let found = false;
for (let i = 0; i < 30 && !found; i++) {
  found = await page.evaluate(() => /Твоя правка руками/.test(document.querySelector("#queue")?.innerText ?? ""));
  if (!found) {
    await page.keyboard.press("j");
    await page.waitForTimeout(150);
  }
}
check("the human edit waits in the queue like an agent diff", found, await page.evaluate(() => (document.querySelector("#queue")?.innerText ?? "no queue").slice(0, 200)));
if (found) {
  await page.keyboard.press("a");
  await page.waitForTimeout(800);
  const written = readFileSync(join(project, "src/http/router.ml"), "utf8");
  check("accepting the human edit writes exactly what was typed", written.endsWith("(* поправил руками *)\n") && written.startsWith("let routes"), JSON.stringify(written));
}
await page.keyboard.press("Escape");
await showWidgets();

await page.waitForFunction(() => document.querySelectorAll("#w-AgentBoard cds-table-row").length > 0, null, { timeout: 15000 }).then(
  () => check("a widget file becomes a live node drawn by the interpreter", true),
  () => check("a widget file becomes a live node drawn by the interpreter", false),
);
await page.locator("#w-Notes cds-button").click();
await page.waitForFunction(() => /нажато 1/.test(document.querySelector("#w-Notes")?.innerText ?? ""), null, { timeout: 5000 }).then(
  () => check("a button in a widget reaches its update in the core", true),
  async () => check("a button in a widget reaches its update in the core", false, JSON.stringify(await page.evaluate(() => document.querySelector("#w-Notes")?.innerText))),
);
await page.locator("#w-Notes cds-text-input input").fill("проверить экспорт");
await page.locator("#w-Notes cds-text-input input").press("Enter");
await page.waitForFunction(() => /проверить экспорт/.test(document.querySelector("#w-Notes")?.innerText ?? ""), null, { timeout: 5000 }).then(
  () => check("a field in a widget sends its text to update", true),
  () => check("a field in a widget sends its text to update", false),
);
check("a widget that does not compile shows the compiler report", /TYPE MISMATCH/.test(await page.evaluate(() => document.querySelector("#w-Broken")?.innerText ?? "")));
const rowsBefore = await page.evaluate(() => document.querySelectorAll("#w-AgentBoard cds-table-row").length);
await page.locator("#command-line input").fill("Ещё одна цель для виджета");
await page.locator("#command-line input").press("Enter");
await page.waitForFunction((n) => document.querySelectorAll("#w-AgentBoard cds-table-row").length > n, rowsBefore, { timeout: 15000 }).then(
  () => check("the widget redraws when the log changes", true),
  () => check("the widget redraws when the log changes", false),
);
writeFileSync(join(project, "widgets/Broken.elm"), `module Broken exposing (main)

import Bus
import Widget exposing (Widget)


main =
    Widget.live Bus.budget (\\budget -> Widget.text ("токенов: " ++ String.fromInt budget.tokens))
`);
await page.waitForFunction(() => /токенов: \d+/.test(document.querySelector("#w-Broken")?.innerText ?? ""), null, { timeout: 10000 }).then(
  () => check("fixing the file by hand reloads the widget", true),
  () => check("fixing the file by hand reloads the widget", false),
);

check("no requests outside the core origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.length === 0, JSON.stringify(errors));
await browser.close();
child.kill();
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
