// Apps step 2 end to end (docs/apps.md): the server example answers `recipes:` to another widget and to an agent's
// grep through its handle, the filesystem example takes an agent's write only once the person approves the diff, and
// an app whose rights wait for the person is an offline mount, on its card and in the agent's step line. The write is
// kept in the app's own storage and is served again after the core restarts. The model is a recorded script. Usage: node apps-served.mjs [build dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { builtinOnly, classicIde } from "./chrome.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const scratch = mkdtempSync(join(tmpdir(), "teaide-apps-served-"));
const project = join(scratch, "project");
const config = join(scratch, "config");
mkdirSync(join(project, "widgets"), { recursive: true });
mkdirSync(join(config, "widgets"), { recursive: true });
const identity = { GIT_AUTHOR_NAME: "Dev", GIT_AUTHOR_EMAIL: "dev@example.com", GIT_COMMITTER_NAME: "Dev", GIT_COMMITTER_EMAIL: "dev@example.com" };
const git = (...args) => execFileSync("git", ["-C", project, ...args], { env: { ...process.env, ...identity }, encoding: "utf8" }).trim();
git("init", "-q", "-b", "main");
writeFileSync(join(project, "README.md"), "# Kitchen\n");
git("add", "-A");
git("commit", "-qm", "Start");
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });

// The two examples as the person installed them, and a copy of the filesystem example by an author TeaIDE does not know
cpSync(join(root, "examples/apps/server"), join(config, "widgets/recipes"), { recursive: true });
cpSync(join(root, "examples/apps/filesystem"), join(config, "widgets/scratch-folder"), { recursive: true });
const stranger = join(config, "widgets/stranger-notes");
mkdirSync(stranger);
writeFileSync(join(stranger, "StrangerNotes.elm"), readFileSync(join(root, "examples/apps/filesystem/ScratchFolder.elm"), "utf8").replace("module ScratchFolder exposing", "module StrangerNotes exposing").replace('scheme = "scratch"', 'scheme = "notes"'));
writeFileSync(
  join(stranger, "app.json"),
  JSON.stringify({ name: "stranger-notes", title: "Stranger notes", version: "0.1.0", author: "someone-else", kinds: ["filesystem", "view"], scheme: "notes", rights: {}, entries: ["StrangerNotes"] }),
);

// Another widget of the project's that reads both schemes
writeFileSync(
  join(project, "widgets/Cookbook.elm"),
  `module Cookbook exposing (main)

import Live
import Schemes
import Widget exposing (Widget)


type alias Model =
    { tea : String, plan : String }


type Msg
    = Tea (Result String String)
    | Plan (Result String String)
    | Look


said : Result String String -> String
said result =
    case result of
        Ok text ->
            text

        Err problem ->
            problem


main : Live.Program Model Msg (Widget Msg)
main =
    Live.program
        { init = ( { tea = "asking", plan = "not asked" }, Live.attempt Tea (Schemes.read "recipes" "tea.md") )
        , update =
            \\msg model ->
                case msg of
                    Tea result ->
                        ( { model | tea = said result }, Cmd.none )

                    Plan result ->
                        ( { model | plan = said result }, Cmd.none )

                    Look ->
                        ( model, Live.attempt Plan (Schemes.read "scratch" "plan.txt") )
        , view = \\model -> Widget.panel "Cookbook" [ Widget.text ("tea: " ++ model.tea), Widget.text ("plan: " ++ model.plan), Widget.button "Look" Look ]
        , subscriptions = \\_ -> Sub.none
        }
`,
);

// The recorded goal: the planner greps /recipes and tries the offline /notes, one part writes /scratch/plan.txt
const program = (body) => ["```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task String String", "main =", ...body, "```"];
const script = {
  goals: [
    {
      goal: "kitchen plan",
      planner: [
        {
          reply: [
            "Looking for the tea recipe in /recipes and the notes in /notes.",
            "",
            ...program([
              '    grepIn recipes { pattern = "leaves", glob = "**" }',
              '        |> map (\\found -> String.join "," (List.map .path found))',
              '        |> andThen (\\paths -> readIn notes "hello.txt" |> map (\\_ -> paths) |> onError (\\_ -> succeed (paths ++ "; notes offline")))',
              '        |> mapErr (\\_ -> "recipes did not answer")',
            ]),
          ],
          input: 800,
          output: 90,
        },
        { reply: ["One part writes the plan into the scratch folder.", "", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Kitchen plan", brief: "Write plan.txt in /scratch saying to brew the tea first" }] }), "```"], input: 900, output: 70 },
      ],
      parts: [
        {
          part: "plan.txt",
          turns: [
            { reply: ["Writing the plan into /scratch.", "", ...program(['    writeIn scratch "plan.txt" "Brew the tea first."', '        |> mapErr (\\_ -> "scratch refused")', '        |> map (\\_ -> "plan.txt written")'])], input: 1000, output: 60 },
            { reply: ["/scratch/plan.txt says to brew the tea first."], input: 1100, output: 30 },
          ],
        },
      ],
    },
  ],
  questions: [],
  threads: [],
  widgets: [],
};
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".teaide/turns.json"), JSON.stringify(script));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(project, ".teaide/turns.json") }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ edits: "ask_before_changes" }));

const env = { ...process.env, TEAIDE_CONFIG: config, TEAIDE_NAME: "Dev" };
const core = async () => {
  const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"], env });
  const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
  return { child, url };
};
const first = await core();
const url = first.url;
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const opened = async (address) => {
  const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address, { timeout: 120000 });
  return page;
};
const settled = (page, fn, arg, timeout = 30000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const card = (page, id) => page.evaluate((id) => document.querySelector(`#w-${id}`)?.innerText ?? "", id);
const events = () => readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line));

const widgets = await opened(builtinOnly(url));
await widgets.locator("cds-side-nav-link", { hasText: "Widgets" }).click();
check("another widget reads recipes:tea.md from the recipes app's server", await settled(widgets, () => /tea: Boil water, pour it over the leaves/.test(document.querySelector("#w-Cookbook")?.innerText ?? ""), null, 60000), await card(widgets, "Cookbook"));
check(
  "an app whose rights wait for the person is an offline mount, and its card says so",
  await settled(widgets, () => /offline: Stranger notes waits for you to allow the rights it asks for/.test(document.querySelector("#w-StrangerNotes")?.innerText ?? ""), null, 60000),
  await card(widgets, "StrangerNotes"),
);
await widgets.locator("#w-Cookbook cds-button, #w-Cookbook button", { hasText: "Look" }).first().click();
check("before any approval scratch: has no plan.txt", await settled(widgets, () => /plan: missing: plan.txt/.test(document.querySelector("#w-Cookbook")?.innerText ?? "")), await card(widgets, "Cookbook"));

const agents = await opened(classicIde(url));
await settled(agents, () => document.querySelector(".wb")?.dataset.layout === "Agents", null, 120000);
await agents.locator("#canvas .sp-field").click();
await agents.keyboard.type("Make a kitchen plan");
await agents.keyboard.press("Enter");
check("the agent's write waits for review", await settled(agents, () => Number(document.querySelector('[data-mode="Diff"]')?.dataset.count ?? "0") === 1, null, 120000));

const journal = () =>
  readdirSync(join(project, ".teaide/log/agents"))
    .map((file) => readFileSync(join(project, ".teaide/log/agents", file), "utf8"))
    .join("\n");
check("an agent's grep through the recipes handle found tea.md, as a grep of /recipes", /"grep":\{"pattern":"leaves","glob":"\/recipes\/\*\*"\}/.test(journal()) && /main finished with:\\n\\"tea\.md; notes offline/.test(journal()), journal().slice(0, 600));
const offline = events().filter((event) => event.kind === "agent.step" && /^offline: \/notes: Stranger notes waits/.test(event.payload.description));
check("the agent's step line says the notes mount is offline", offline.length > 0, JSON.stringify(events().filter((event) => event.kind === "agent.step").map((event) => event.payload.description)));

await widgets.locator("#w-Cookbook cds-button, #w-Cookbook button", { hasText: "Look" }).first().click();
check("while the diff waits, the server still has no plan.txt", await settled(widgets, () => /plan: missing: plan.txt/.test(document.querySelector("#w-Cookbook")?.innerText ?? ""), null, 5000), await card(widgets, "Cookbook"));

await agents.locator('cds-header-nav-item[data-mode="Diff"]').click();
await settled(agents, () => !!document.querySelector('#canvas [data-ruling^="Accept"]'), null, 30000);
check("the review shows /scratch/plan.txt", /plan\.txt/.test(await agents.evaluate(() => document.querySelector("#canvas")?.innerText ?? "")));
await agents.locator('#canvas [data-ruling^="Accept"]').click();
const taken = async () => {
  await widgets.locator("#w-Cookbook cds-button, #w-Cookbook button", { hasText: "Look" }).first().click();
  return settled(widgets, () => /plan: Brew the tea first\./.test(document.querySelector("#w-Cookbook")?.innerText ?? ""), null, 2000);
};
let approved = false;
for (let attempt = 0; attempt < 30 && !approved; attempt++) approved = await taken();
check("once the person approves, the filesystem app's server holds the agent's write", approved, await card(widgets, "Cookbook"));

const kept = join(config, "apps/scratch-folder/data/scratch/plan.txt");
check("the write is kept in the app's own storage", existsSync(kept) && readFileSync(kept, "utf8") === "Brew the tea first.", existsSync(kept) ? readFileSync(kept, "utf8") : "no " + kept);
await widgets.context().close();
await agents.context().close();
await new Promise((ended) => {
  first.child.once("exit", ended);
  process.kill(-first.child.pid, "SIGTERM");
});
const again = await core();
const restarted = await opened(builtinOnly(again.url));
await restarted.locator("cds-side-nav-link", { hasText: "Widgets" }).click();
const served = async () => {
  await restarted.locator("#w-Cookbook cds-button, #w-Cookbook button", { hasText: "Look" }).first().click({ timeout: 60000 });
  return settled(restarted, () => /plan: Brew the tea first\./.test(document.querySelector("#w-Cookbook")?.innerText ?? ""), null, 2000);
};
let survived = false;
for (let attempt = 0; attempt < 30 && !survived; attempt++) survived = await served();
check("after the core restarts, the filesystem app serves the file it was given", survived, await card(restarted, "Cookbook"));
check("no page errors", errors.length === 0, errors.join("; "));

await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
