// D103 on a scratch project, real core, no model: a person's own pick in the Classic IDE's Source control (a built-in
// pack's widget) switches the branch at once, with no consent card, journaled with the person as actor and the widget
// as the place; a project widget's call (untrusted) asks at the control that made it, as a warning callout inside the
// widget's own region that names the widget and the call, its pending line says what it waits for, the toast says the
// same words, and the call runs after Allow. A project widget's typed command (D112, the QueryGen fixture) asks in
// words, runs sealed after Allow with its input on stdin, and leaves the project tree as it was.
// Usage: node widget-consent.mjs [build dir] [screenshots dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { builtinOnly, classicIde } from "./chrome.mjs";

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

const project = mkdtempSync(join(tmpdir(), "teaide-widget-consent-"));
const git = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
git("init", "-q", "-b", "main");
git("config", "user.name", "Tester");
git("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# Consent\n");
cpSync(join(here, "fixtures/query-gen/tools"), join(project, "tools"), { recursive: true });
git("add", "-A");
git("commit", "-qm", "Start");
git("branch", "klean2");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\n", { flag: "a" });
mkdirSync(join(project, "widgets"));
cpSync(join(here, "fixtures/query-gen/commands.json"), join(project, ".teaide/commands.json"));
cpSync(join(here, "fixtures/query-gen/widgets/QueryGen.elm"), join(project, "widgets/QueryGen.elm"));
writeFileSync(
  join(project, "widgets/Flip.elm"),
  [
    "module Flip exposing (main)",
    "",
    "import Git",
    "import Json.Decode as Decode",
    "import Json.Encode as Encode",
    "import Live",
    "import Widget",
    "",
    "",
    "type Model",
    "    = Idle",
    "    | Busy",
    "    | Said String",
    "",
    "",
    "type Msg",
    "    = Make",
    "    | Made (Result String Decode.Value)",
    "",
    "",
    "main : Live.Program Model Msg (Widget.Widget Msg)",
    "main =",
    "    Live.program",
    "        { init = ( Idle, Cmd.none )",
    "        , update =",
    "            \\msg _ ->",
    "                case msg of",
    "                    Make ->",
    '                        ( Busy, Live.attempt Made (Git.gitCreateBranch (Encode.object [ ( "name", Encode.string "flip" ) ])) )',
    "",
    "                    Made (Ok _) ->",
    '                        ( Said "Made the branch flip", Cmd.none )',
    "",
    "                    Made (Err why) ->",
    "                        ( Said why, Cmd.none )",
    "        , view =",
    "            \\model ->",
    '                Widget.panel "Flip"',
    '                    (Widget.button "Make the branch flip" Make',
    "                        :: (case model of",
    "                                Idle ->",
    "                                    []",
    "",
    "                                Busy ->",
    '                                    [ Widget.calling "Make the branch flip" ]',
    "",
    "                                Said said ->",
    "                                    [ Widget.text said ]",
    "                           )",
    "                    )",
    "        , subscriptions = \\_ -> Sub.none",
    "        }",
    "",
  ].join("\n"),
);

const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const logged = (kind) => events().filter((event) => event.kind === kind);
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((later) => setTimeout(later, 200));
  }
};

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const opened = async (address) => {
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address);
  return page;
};

// 1. Source control, a built-in pack's widget: the person's own pick switches the branch at once
const ide = await opened(classicIde(url));
const settled = (page, fn, timeout = 15000, arg = null) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
await settled(ide, () => !!document.querySelector(".wb"), 60000);
const scm = '.wb-view[data-view="scm"]';
await until(async () => {
  if (await ide.locator(`${scm} cds-dropdown`).first().isVisible().catch(() => false)) return true;
  await ide.keyboard.press(`${mod}+Shift+g`);
  await ide.waitForTimeout(1000);
  return false;
}, 60000);
check("Source control shows its branch picker", await ide.locator(`${scm} cds-dropdown`).first().isVisible().catch(() => false), await ide.evaluate((scm) => document.querySelector(scm)?.innerText.slice(0, 300) ?? "no scm view", scm));
const before = events().at(-1)?.seq ?? 0;
const began = Date.now();
await ide.locator(`${scm} cds-dropdown`).first().click();
await ide.locator(`${scm} cds-dropdown-item[value="klean2"]`).first().click();
const switched = await until(() => git("branch", "--show-current") === "klean2", 15000);
check("picking klean2 in Source control switches the branch at once", !!switched && Date.now() - began < 10000, `${git("branch", "--show-current")} after ${Date.now() - began} ms`);
const later = events().filter((event) => event.seq > before);
check("no consent card for the person's own pick in a built-in widget", !later.some((event) => event.kind === "consent.asked"), JSON.stringify(later.filter((event) => event.kind === "consent.asked")));
const called = later.find((event) => event.kind === "integration.called" && event.payload.call.tool === "git_checkout");
check(
  "the switch is journaled with the person as actor and Source control as the place",
  called?.payload.asker?.tag === "widget" && called.payload.asker.value === "IdeSourceControl" && typeof called.payload.by?.person === "string" && called.payload.by.person.length > 0,
  JSON.stringify(called?.payload ?? null),
);
if (shots) await ide.screenshot({ path: join(shots, "consent-scm.png") });

// 2. A project widget (untrusted): its call asks at the control, inside its own region, and runs after Allow
const gallery = await opened(builtinOnly(url));
await gallery.locator("cds-side-nav-link", { hasText: "Widgets" }).first().click();
const flip = "#w-Flip";
check("the project widget Flip draws", await settled(gallery, () => /Make the branch flip/.test(document.querySelector("#w-Flip")?.innerText ?? ""), 60000));
await gallery.locator(`${flip} cds-button`, { hasText: "Make the branch flip" }).first().click();
const asked = await until(() => logged("consent.asked").find((event) => event.payload.asker?.tag === "widget" && event.payload.asker.value === "Flip"), 15000);
check("the untrusted widget's call asks for consent, naming the widget and the call", asked?.payload.said === "Flip wants to create the branch flip", JSON.stringify(asked?.payload ?? null));
check("the card knows the control that asked", Array.isArray(asked?.payload.control) && asked.payload.control.length > 0, JSON.stringify(asked?.payload.control ?? null));
const callout = `${flip} [data-asking="${asked?.payload.consent}"]`;
check("a warning callout shows inside the widget's own region", await settled(gallery, (selector) => !!document.querySelector(selector)?.checkVisibility(), 15000, callout));
const shape = await gallery.evaluate((selector) => {
  const box = document.querySelector(selector);
  const button = [...document.querySelectorAll("#w-Flip cds-button")].find((each) => /Make the branch flip/.test(each.textContent));
  if (!box || !button) return null;
  const edge = getComputedStyle(box);
  const below = box.getBoundingClientRect().top - button.getBoundingClientRect().bottom;
  return { text: box.innerText, warning: edge.borderInlineStartWidth === "3px", below: Math.round(below), buttons: [...box.querySelectorAll("cds-button")].map((each) => each.textContent.trim()) };
}, callout);
check("the callout says what waits and who asks, never “An agent”", /Waiting for your OK/.test(shape?.text ?? "") && /Flip wants to create the branch flip/.test(shape?.text ?? "") && !/An agent/.test(shape?.text ?? ""), JSON.stringify(shape));
check("the callout is warning-edged, with Allow and Deny", !!shape?.warning && shape.buttons.join(",") === "Allow,Deny", JSON.stringify(shape));
check("the callout sits right under the control that asked", shape !== null && shape.below >= 0 && shape.below <= 48, JSON.stringify(shape));
const pending = await gallery.evaluate(() => document.querySelector("#w-Flip cds-inline-loading[data-pending]")?.textContent.trim() ?? "");
check("the pending line says what it waits for, not a bare spinner", /Make the branch flip · Waiting for your OK/.test(pending), pending);
check(
  "after 10 s the pending line says why it still waits, and for how long",
  await settled(gallery, () => /it has waited for your OK for \d+ s/.test(document.querySelector("#w-Flip cds-inline-loading[data-pending] x-overdue[data-overdue]")?.textContent ?? ""), 20000),
  await gallery.evaluate(() => document.querySelector("#w-Flip cds-inline-loading[data-pending]")?.textContent.trim() ?? ""),
);
const toast = await until(() => ide.evaluate((consent) => document.querySelector(`#notices [data-toast="consent:${consent}"] [slot="title"]`)?.textContent.trim() || null, asked?.payload.consent), 15000);
check("the toast points at it with the same words", toast === "Flip wants to create the branch flip", String(toast));
if (shots) await gallery.screenshot({ path: join(shots, "consent-callout.png") });
await gallery.locator(`${callout} cds-button`, { hasText: "Allow" }).first().click();
check("after Allow the call runs", !!(await until(() => git("branch", "--list", "flip") !== "", 15000)), git("branch", "--list"));
check("the callout goes once answered", await settled(gallery, (selector) => !document.querySelector(selector), 10000, callout));
check("the widget says what it did", await settled(gallery, () => /Made the branch flip/.test(document.querySelector("#w-Flip")?.innerText ?? ""), 15000));
const flipped = logged("integration.called").find((event) => event.payload.asker?.value === "Flip");
check("the allowed call is journaled for the widget, with no person as its actor", !!flipped && (flipped.payload.by ?? null) === null, JSON.stringify(flipped?.payload ?? null));

// 3. A project widget's typed command: asked in words, run sealed after Allow, its input on stdin, the tree untouched
const queryGen = "#w-QueryGen";
check("the typed-command fixture QueryGen draws", await settled(gallery, () => /Generate/.test(document.querySelector("#w-QueryGen")?.innerText ?? ""), 60000));
await gallery.locator(`${queryGen} cds-button`, { hasText: "Generate" }).first().click();
const typed = await until(() => logged("consent.asked").find((event) => event.payload.asker?.value === "QueryGen"), 15000);
check(
  "the typed command asks in words, read only",
  typed?.payload.said === "QueryGen wants to run gen generate (xml, sqlite) on your query, read only" && typed.payload.call?.tag === "command_call" && typed.payload.reach?.tag === "reads",
  JSON.stringify(typed?.payload ?? null),
);
await gallery.locator(`${queryGen} [data-asking="${typed?.payload.consent}"] cds-button`, { hasText: "Allow" }).first().click();
const generated = await until(() => gallery.evaluate(() => (/generated xml for sqlite/.test(document.querySelector("#w-QueryGen")?.innerText ?? "") ? document.querySelector("#w-QueryGen").innerText : null)), 30000);
check(
  "after Allow it answers stdout with the SQL as given and stderr apart",
  !!generated && generated.includes("SELECT 'it''s' AS quoted;") && generated.includes("-- $(rm -rf ~)") && /stderr: gen: no @name on the last statement/.test(generated),
  String(generated),
);
check("what the read-only command wrote stayed in its sealed copy", !existsSync(join(project, "leaked.txt")) && git("status", "--porcelain") === "", git("status", "--porcelain"));
check("no page errors", errors.length === 0, errors.join(" | "));

await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
