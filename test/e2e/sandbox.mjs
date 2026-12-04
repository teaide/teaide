import { chromium } from "playwright-core";
import { createInterface } from "node:readline";
import { execFileSync } from "node:child_process";
import { start, stop } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { mkdtempSync, readFileSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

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
    Widget.panel ("Agents: " ++ String.fromInt (List.length agents))
        [ Widget.table [ "Task", "State" ] (List.map (\\a -> [ Widget.text a.task, Widget.status a.state a.doing ]) agents) ]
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
    Widget.panel "Notes"
        ([ Widget.line [ Widget.button ("pressed " ++ String.fromInt model.presses) Pressed, Widget.muted ("waiting for you: " ++ String.fromInt model.waiting) ]
         , Widget.field "New note (Enter)" Noted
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
// A goal is held until the folder is a repository with a commit and a model is set (FirstRun.waiting); the sandbox's
// own scripted agents answer it, the replay model only lets the shell send it.
execFileSync("git", ["init", "-q"], { cwd: project });
execFileSync("git", ["-c", "user.name=Test", "-c", "user.email=test@example.com", "add", "-A"], { cwd: project });
execFileSync("git", ["-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "-qm", "start"], { cwd: project });
mkdirSync(join(project, ".teaide"), { recursive: true });
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: fileURLToPath(new URL("../../demo/agents/taxonomy.json", import.meta.url)) }));
const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], {
  stdio: ["ignore", "pipe", "inherit"],
});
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
await page.goto(chrome.address(url));
await chrome.drawn(page);
console.log(`workspace: ${chrome.mode}`);
if (chrome.packed) await chrome.go(page, "Agents");

const waiting = () => page.evaluate(() => Number((document.querySelector("#queue-action")?.getAttribute("aria-label").match(/Waiting for you: (\d+)/) ?? ["", "0"])[1]));
const openQueue = () => page.click("#queue-action");
const showWidgets = () => chrome.go(page, "Widgets");
await page.waitForFunction(() => Number(document.querySelector("#queue-action cds-badge-indicator")?.getAttribute("count") ?? "0") > 0, null, { timeout: 40000 });
check("“waiting for you” appears when an agent stages a diff or asks", (await waiting()) > 0);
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
  await page.keyboard.type("move quote into its own module");
  await page.keyboard.press("Enter");
  await page.waitForFunction(() => [...document.querySelectorAll(".node")].some((n) => /reworking/.test(n.innerText)), null, { timeout: 8000 }).then(
    () => check("a returned diff goes back to its agent with the note", true),
    () => check("a returned diff goes back to its agent with the note", false),
  );
}

await page.keyboard.press("Escape");
await page.waitForTimeout(200);
check("Esc closes the queue", (await page.locator("#queue").count()) === 0);

await (await chrome.composer(page)).fill("Add a dark theme");
await (await chrome.composer(page)).press("Enter");
await page.waitForFunction(() => [...document.querySelectorAll(".node.goal")].some((n) => /dark theme/.test(n.innerText)), null, { timeout: 8000 }).then(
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
await page.waitForFunction(() => !document.querySelector("#code")?.hidden && document.querySelector("#code .code-editor:not([hidden]) .cm-content")?.textContent.includes("routes"), null, { timeout: 5000 }).then(
  () => check("Enter opens the file in a tab of the Code screen", true),
  async () => check("Enter opens the file in a tab of the Code screen", false, JSON.stringify(await page.evaluate(() => ({ finder: !!document.querySelector("#finder"), code: document.querySelector("#code")?.innerText.slice(0, 160), notices: [...document.querySelectorAll(".notice")].map((n) => n.getAttribute("subtitle")) })))),
);
check("the Code screen edits right away", (await page.getAttribute("#code .code-editor:not([hidden]) .cm-content", "contenteditable", { timeout: 5000 }).catch(() => "missing")) === "true");
if (shots) await page.screenshot({ path: join(shots, "sandbox-code.png") });
await page.locator("#code .code-editor:not([hidden]) .cm-content").click();
await page.keyboard.press("Meta+ArrowDown");
await page.keyboard.type("(* fixed in Code *)\n");
await page.waitForSelector('#code-tabs cds-tab[value="src/http/router.ml"] .code-dirty', { timeout: 3000 }).then(
  () => check("an edit marks the tab unsaved", true),
  () => check("an edit marks the tab unsaved", false),
);
await page.keyboard.press("Meta+s");
await page.waitForFunction(() => !document.querySelector('#code-tabs cds-tab[value="src/http/router.ml"] .code-dirty'), null, { timeout: 5000 }).then(
  () => check("⌘S saves the tab", true),
  () => check("⌘S saves the tab", false),
);
const written = readFileSync(join(project, "src/http/router.ml"), "utf8");
check("⌘S writes exactly what was typed through the workspace", written.endsWith("(* fixed in Code *)\n") && written.startsWith("let routes"), JSON.stringify(written));

// A diff that adds a file opens the portal on "No such file" (its text is the diff's, not on disk), and Esc closes the
// portal, not back to the queue: the queue opens again at its first item and steps past the ones tried.
await openQueue();
let peeked = "";
for (let i = 0, at = 0; i < 30 && peeked === ""; i++) {
  if ((await kind()) === "diff") {
    await page.evaluate(() => document.activeElement?.blur());
    await page.keyboard.press(" ");
    const opened = await page.waitForFunction(() => document.querySelector("#portal x-editor .cm-content")?.textContent.length > 0, null, { timeout: 5000 }).then(() => true, () => false);
    if (opened) peeked = await page.evaluate(() => document.querySelector("#portal cds-modal-heading")?.innerText ?? "");
    else {
      await page.keyboard.press("Escape");
      await openQueue();
      await page.waitForSelector("#queue");
      await page.evaluate(() => document.activeElement?.blur());
      for (let step = 0; step < at; step++) await page.keyboard.press("j");
    }
  }
  if (peeked === "") {
    await page.keyboard.press("j");
    at += 1;
    await page.waitForTimeout(800);
  }
}
check("Space on a diff in the queue opens its file in the portal", peeked !== "", peeked);
check("the portal opens read-only", (await page.getAttribute("#portal .cm-content", "contenteditable", { timeout: 5000 }).catch(() => "missing")) === "false");
if (shots) await page.screenshot({ path: join(shots, "sandbox-portal.png") });
await page.evaluate(() => document.activeElement?.blur());
await page.keyboard.press("e");
await page.waitForTimeout(200);
check("E switches the portal to editing", (await page.getAttribute("#portal .cm-content", "contenteditable", { timeout: 5000 }).catch(() => "missing")) === "true");
await page.keyboard.press("Meta+ArrowDown");
await page.keyboard.type("(* fixed by hand *)\n");
await page.keyboard.press("Meta+s");
await chrome.until(page, async () => /decision queue/.test(await chrome.said(page)), 5000).then(
  () => check("⌘S in the portal stages the edit as a diff", true),
  () => check("⌘S in the portal stages the edit as a diff", false),
);
await page.keyboard.press("Escape");
await page.waitForTimeout(200);
check("Esc closes a portal whose edits were sent", (await page.locator("#portal").count()) === 0);
await openQueue();
let found = false;
for (let i = 0; i < 30 && !found; i++) {
  found = await page.evaluate(() => /Your own edit/.test(document.querySelector("#queue")?.innerText ?? ""));
  if (!found) {
    await page.keyboard.press("j");
    await page.waitForTimeout(150);
  }
}
check("the human edit waits in the queue like an agent diff", found, await page.evaluate(() => (document.querySelector("#queue")?.innerText ?? "no queue").slice(0, 200)));
if (found && peeked !== "") {
  await page.keyboard.press("a");
  await page.waitForTimeout(800);
  const accepted = readFileSync(join(project, peeked), "utf8");
  check("accepting the human edit writes exactly what was typed", accepted.endsWith("(* fixed by hand *)\n"), JSON.stringify(accepted));
}
await page.keyboard.press("Escape");
await showWidgets();

await page.waitForFunction(() => document.querySelectorAll("#w-AgentBoard cds-table-row").length > 0, null, { timeout: 15000 }).then(
  () => check("a widget file becomes a live node drawn by the interpreter", true),
  () => check("a widget file becomes a live node drawn by the interpreter", false),
);
await page.locator("#w-Notes cds-button").click();
await page.waitForFunction(() => /pressed 1/.test(document.querySelector("#w-Notes")?.innerText ?? ""), null, { timeout: 5000 }).then(
  () => check("a button in a widget reaches its update in the core", true),
  async () => check("a button in a widget reaches its update in the core", false, JSON.stringify(await page.evaluate(() => document.querySelector("#w-Notes")?.innerText))),
);
await page.locator("#w-Notes cds-text-input input").fill("check the export");
await page.locator("#w-Notes cds-text-input input").press("Enter");
await page.waitForFunction(() => /check the export/.test(document.querySelector("#w-Notes")?.innerText ?? ""), null, { timeout: 5000 }).then(
  () => check("a field in a widget sends its text to update", true),
  () => check("a field in a widget sends its text to update", false),
);
check("a widget that does not compile shows the compiler report", /TYPE MISMATCH/.test(await page.evaluate(() => document.querySelector("#w-Broken")?.innerText ?? "")));
const rowsBefore = await page.evaluate(() => document.querySelectorAll("#w-AgentBoard cds-table-row").length);
await (await chrome.composer(page)).fill("One more goal for the widget");
await (await chrome.composer(page)).press("Enter");
await page.waitForFunction((n) => document.querySelectorAll("#w-AgentBoard cds-table-row").length > n, rowsBefore, { timeout: 15000 }).then(
  () => check("the widget redraws when the log changes", true),
  () => check("the widget redraws when the log changes", false),
);
writeFileSync(join(project, "widgets/Broken.elm"), `module Broken exposing (main)

import Bus
import Widget exposing (Widget)


main =
    Widget.live Bus.budget (\\budget -> Widget.text ("tokens: " ++ String.fromInt budget.tokens))
`);
await page.waitForFunction(() => /tokens: \d+/.test(document.querySelector("#w-Broken")?.innerText ?? ""), null, { timeout: 10000 }).then(
  () => check("fixing the file by hand reloads the widget", true),
  () => check("fixing the file by hand reloads the widget", false),
);

check("no requests outside the core origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.length === 0, JSON.stringify(errors));
await browser.close();
stop(child);
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
