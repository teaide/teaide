// A widget that calls a command of the project the moment it starts, and that nobody answers: Home and the other widgets draw
// all the same, and once the person answers, the widget goes on. A scratch home and config.
// Usage: node widget-waits.mjs [build dir].
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync, chmodSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";
import { start } from "./harness.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
setTimeout(() => {
  console.log("FAIL  the run took more than two minutes");
  process.exit(1);
}, 120000).unref();

const project = mkdtempSync(join(tmpdir(), "teaide-widget-waits-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# A plain project\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(process.env.TEAIDE_CONFIG, "widgets"), { recursive: true });
mkdirSync(join(project, "tools"));
writeFileSync(join(project, "tools/answer.sh"), "#!/bin/sh\necho The answer\n");
chmodSync(join(project, "tools/answer.sh"), 0o755);
mkdirSync(join(project, ".teaide"), { recursive: true });
writeFileSync(
  join(project, ".teaide/commands.json"),
  JSON.stringify({ commands: { "ask.answer": { title: "Answer", about: "Prints the answer.", program: "tools/answer.sh", arguments: [], parameters: {}, reach: "reads", seconds: 20 } } }),
);
const written = (name, source) => writeFileSync(join(process.env.TEAIDE_CONFIG, "widgets", `${name}.elm`), source);
written(
  "AsksFirst",
  `module AsksFirst exposing (main)

import Commands
import Feed exposing (Feed)
import Json.Encode as Encode
import Live
import Widget


type Msg
    = Got (Feed Commands.AskAnswer)


main : Live.Program String Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( "Asking", Commands.askAnswerOnce (Encode.object []) Got )
        , update =
            \\msg _ ->
                case msg of
                    Got (Feed.Ready _) ->
                        ( "Answered", Cmd.none )

                    Got _ ->
                        ( "Refused", Cmd.none )
        , view = Widget.text
        , subscriptions = \\_ -> Sub.none
        }
`,
);
written(
  "Neighbour",
  `module Neighbour exposing (main)

import Live
import Widget


main : Live.Program Int () (Widget.Widget ())
main =
    Live.program
        { init = ( 0, Cmd.none )
        , update = \\_ count -> ( count + 1, Cmd.none )
        , view = \\count -> Widget.column [ Widget.text ("Pressed " ++ String.fromInt count), Widget.button "Press" () ]
        , subscriptions = \\_ -> Sub.none
        }
`,
);

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"] });
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
const alone = (name) => {
  const one = new URL(url);
  one.searchParams.set("alone", name);
  return one.href;
};
const events = () => {
  const log = join(project, ".teaide/log/events.jsonl");
  return existsSync(log) ? readFileSync(log, "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)) : [];
};
const shown = (locator, timeout = 20000) => locator.first().waitFor({ timeout }).then(() => true, () => false);

let browser;
try {
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const asked = async () => {
    for (const deadline = Date.now() + 20000; Date.now() < deadline; await new Promise((later) => setTimeout(later, 100)))
      if (events().some((event) => event.kind === "consent.asked")) return true;
    return false;
  };
  check("the widget asked", await asked(), JSON.stringify(events().map((event) => event.kind).slice(-12)));
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark" });
  await page.goto(url);
  check("Home draws while the widget waits", await shown(page.locator(".hs-dock"), 15000), (await page.locator("body").innerText()).slice(0, 200));
  const neighbour = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await neighbour.goto(alone("Neighbour"));
  check("another widget draws", await shown(neighbour.getByText("Pressed 0", { exact: true })));
  await neighbour.locator("cds-button", { hasText: "Press" }).first().click({ timeout: 5000 }).catch(() => {});
  check("and takes a press", await shown(neighbour.getByText("Pressed 1", { exact: true }), 10000));
  const waiting = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await waiting.goto(alone("AsksFirst"));
  check("the waiting widget shows what it has", await shown(waiting.getByText("Asking", { exact: true })));
  check("the question is asked once", events().filter((event) => event.kind === "consent.asked").length === 1);
  const answer = page.locator('[data-held^="consent:"] [data-answer="Allow once"]').first();
  if (!(await shown(answer, 3000))) await page.locator('.hs-dock [data-dock="view:waiting"], [data-waiting]').first().click({ timeout: 5000 }).catch(() => {});
  await answer.click({ timeout: 10000 });
  check("once answered, the widget goes on", await shown(waiting.getByText("Answered", { exact: true })), (await waiting.locator("body").innerText()).slice(0, 200));
  check("and its call ran once", events().filter((event) => event.kind === "integration.called").length === 1, String(events().filter((event) => event.kind === "integration.called").length));
  if (process.env.SHOTS) await page.screenshot({ path: join(process.env.SHOTS, "widget-waits-1440.png") });
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
} finally {
  if (browser) await browser.close();
}
console.log(failed === 0 ? "widget-waits: all passed" : `widget-waits: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
