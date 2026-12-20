// A widget whose view ticks every 33 ms and moves its button on every tick: each click on the button lands, however
// the view moved while the click was on its way, and the core never answers that the widget did not take an event
// (the toast the person would see). The core reads an event against the view the shell names (its display version),
// not the one it drew since. A scratch home and config. Usage: node widget-events.mjs [build dir].
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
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

const project = mkdtempSync(join(tmpdir(), "teaide-widget-events-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# A plain project\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(process.env.TEAIDE_CONFIG, "widgets"), { recursive: true });
writeFileSync(
  join(process.env.TEAIDE_CONFIG, "widgets", "FastPress.elm"),
  `module FastPress exposing (main)

import Live
import Widget


type alias Model =
    { frame : Int, presses : Int }


type Msg
    = Tick
    | Pressed


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { frame = 0, presses = 0 }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = \\_ -> Sub.none
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Tick ->
            ( { model | frame = model.frame + 1 }, Cmd.none )

        Pressed ->
            ( { model | presses = model.presses + 1 }, Cmd.none )


view : Model -> Widget.Widget Msg
view model =
    Widget.every 33
        Tick
        (Widget.column
            (Widget.text ("Pressed " ++ String.fromInt model.presses)
                :: List.repeat (modBy 3 model.frame) (Widget.muted "tick")
                ++ [ Widget.button "Press" Pressed ]
            )
        )
`,
);

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"] });
const url = new URL(await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length)))));
url.searchParams.set("alone", "FastPress");

let browser;
const errors = [];
try {
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark" });
  page.on("pageerror", (error) => errors.push(String(error)));
  const rejected = [];
  page.on("websocket", (socket) => socket.on("framereceived", ({ payload }) => /widget_rejected_event/.test(String(payload)) && rejected.push(String(payload))));
  await page.goto(url.href);
  const pressed = page.getByText(/^Pressed \d+$/);
  await pressed.waitFor({ timeout: 60000 });
  const frames = await page.evaluate(async () => {
    const seen = new Set();
    const until = performance.now() + 1000;
    while (performance.now() < until) {
      seen.add(document.querySelectorAll(".widget-alone *").length);
      await new Promise((next) => requestAnimationFrame(next));
    }
    return seen.size;
  });
  check("the view ticks and moves its button", frames > 1, `${frames} shapes in a second`);
  const clicks = 30;
  for (let at = 0; at < clicks; at += 1) {
    await page.evaluate(() => [...document.querySelectorAll(".widget-alone cds-button")].find((button) => button.textContent.trim() === "Press").click());
    await page.waitForTimeout(at % 3 === 0 ? 0 : 17);
  }
  const landed = await page
    .waitForFunction((count) => [...document.querySelectorAll(".widget-alone *")].some((node) => node.childElementCount === 0 && node.textContent.trim() === `Pressed ${count}`), clicks, { timeout: 10000 })
    .then(() => true, () => false);
  check(`all ${clicks} clicks land`, landed, await pressed.first().innerText().catch(() => "nothing"));
  check("the core never says the widget did not take an event", rejected.length === 0, rejected.slice(0, 2).join(" | "));
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
} finally {
  if (browser) await browser.close();
}
console.log(failed === 0 ? "widget-events: all passed" : `widget-events: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
