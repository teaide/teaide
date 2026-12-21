// D112 amended 2026-12-21: a widget around a project's own program when the project declares no command, on the replay
// provider (no tokens). The maker looks at the project read only, proposes a typed declaration, and the person sees it
// in words on the system sheet (board: ConsentSheet.dc.html?proposal=draft). Add command makes the core write
// .teaide/commands.json, the maker goes on with the command in Commands, and the widget it makes builds and runs; the
// command then answers through the core, sealed. Deny writes nothing.
// Usage: node command-proposal.mjs [build dir].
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
const shots = process.env.SHOTS;
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-command-proposal-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# Shouter\n\ntools/shout.sh prints what it reads on stdin in capitals.\n");
mkdirSync(join(project, "tools"));
writeFileSync(join(project, "tools/shout.sh"), "#!/bin/sh\ntr '[:lower:]' '[:upper:]'\necho shouted > shouted.txt\n");
chmodSync(join(project, "tools/shout.sh"), 0o755);
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });

const proposal = (name, title) => ({
  name,
  entry: { title, about: "Prints its input in capitals.", program: "tools/shout.sh", arguments: [], parameters: { text: ["input", "your words"] }, reach: "reads", seconds: 20 },
});
const shouter = [
  "```elm",
  "module Shouter exposing (main)",
  "",
  "import Commands",
  "import Feed exposing (Feed)",
  "import Json.Encode as Encode",
  "import Live",
  "import Widget",
  "",
  "",
  "type Msg",
  "    = Shout",
  "    | Shouted (Feed Commands.ShoutSay)",
  "",
  "",
  "main : Live.Program String Msg (Widget.Widget Msg)",
  "main =",
  "    Live.program",
  '        { init = ( "", Cmd.none )',
  "        , update =",
  "            \\msg model ->",
  "                case msg of",
  "                    Shout ->",
  '                        ( model, Commands.shoutSayOnce (Encode.object [ ( "text", Encode.string "hello" ) ]) Shouted )',
  "",
  "                    Shouted (Feed.Ready answer) ->",
  "                        ( answer.stdout, Cmd.none )",
  "",
  "                    Shouted _ ->",
  "                        ( model, Cmd.none )",
  '        , view = \\said -> Widget.column [ Widget.button "Shout" Shout, Widget.text said ]',
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
  "```",
];
writeFileSync(
  join(project, ".teaide/replay.json"),
  JSON.stringify({
    widgets: [
      { widget: "shouter", turns: [{ reply: "Look: .\nLook: tools" }, { reply: ["```json", JSON.stringify(proposal("shout.say", "shout")), "```"] }, { reply: shouter }] },
      { widget: "whisperer", turns: [{ reply: ["```json", JSON.stringify(proposal("whisper.say", "whisper")), "```"] }] },
    ],
  }),
);
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: ".teaide/replay.json" }));
const declarations = join(project, ".teaide/commands.json");
const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const logged = (kind) => events().filter((event) => event.kind === kind);
const received = () =>
  existsSync(join(project, ".teaide/replay/received.jsonl"))
    ? readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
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
const url = new URL(await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length)))));
const socket = new WebSocket(`ws://${url.host}/ws?token=${url.searchParams.get("token")}`, { headers: { origin: url.origin } });
const problems = [];
const answers = new Map();
socket.onmessage = (message) => {
  const reply = JSON.parse(String(message.data)).reply ?? {};
  if (reply.kind === "problem") problems.push(reply.payload);
  if (reply.kind === "tool.answered" || reply.kind === "tool.refused") answers.set(reply.payload.call, reply);
};
await new Promise((opened, refused) => ((socket.onopen = opened), (socket.onerror = refused)));
const send = (kind, payload) => socket.send(JSON.stringify({ kind, payload }));
const agentsOf = (goal) => logged("agent.spawned").filter((event) => event.payload.goal === goal).map((event) => event.payload.agent);
const submitted = async (words) => {
  const before = logged("goal.created").length;
  send("input.submit", { text: words });
  return until(() => logged("goal.created")[before]?.payload.goal, 15000);
};
const proposed = (agents) => logged("consent.asked").find((event) => agents?.includes(event.payload.asker?.[1]) && event.payload.call?.[0] === "command_proposal");

const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];

// Add command: the card in words, the core writes the file, the maker goes on and the widget runs.
const shouting = await submitted("widget: a shouter, my words on the left and them in capitals on the right");
const shouters = await until(() => (agentsOf(shouting).length > 0 ? agentsOf(shouting) : null), 10000);
const asked = await until(() => proposed(shouters), 90000);
check("the maker proposes a command, asked as a consent of its agent", !!asked, JSON.stringify({ problems, steps: logged("agent.step").map((event) => event.payload.description) }));
const looks = received().filter((one) => /^widget: .*shouter/.test(one.cue)).map((one) => one.last);
check("the maker looked at the project read only before it proposed", looks.length >= 2 && /README\.md/.test(looks[1]) && /tools\/shout\.sh/.test(looks[1]), JSON.stringify(looks).slice(0, 600));
check("nothing is written before the person answers", !existsSync(declarations));
const call = asked?.payload.call?.[1] ?? {};
check(
  "the card carries the command in words: program, input, reach, time and the entry",
  call.title === "shout" && call.program === "tools/shout.sh" && JSON.stringify(call.parameters) === JSON.stringify([["input", { name: "text", noun: "your words" }]]) && call.reach === "reads" && call.seconds === 20 && /"shout\.say"/.test(call.entry),
  JSON.stringify(call),
);
for (const [width, height] of [
  [390, 844],
  [1440, 900],
]) {
  const phone = width < 768;
  const view = await browser.newContext({ viewport: { width, height }, hasTouch: phone, isMobile: phone, deviceScaleFactor: 2, colorScheme: "dark" });
  const tab = await view.newPage();
  tab.on("pageerror", (e) => errors.push(`${width}: ${e}`));
  await tab.goto(`${url}&workspace=home`);
  const card = phone ? '.hs-island-held[data-held^="consent:"]' : '.hs-banner[data-held^="consent:"]';
  if (phone) await tab.locator(".hs-island-line").click({ timeout: 30000 }).catch(() => {});
  const banner = tab.locator(card).first();
  const shown = await banner.waitFor({ timeout: 30000 }).then(() => true, () => false);
  const bannerText = shown ? await banner.innerText() : "";
  check(`${width}: the system layer holds the proposal`, /add the command shout to this project/.test(bannerText), bannerText);
  const offered = shown ? (await banner.locator("[data-answer]").allInnerTexts()).map((text) => text.trim()) : [];
  check(`${width}: it offers Add command, Deny and Review, and no Always`, offered.includes("Add command") && offered.includes("Deny") && offered.includes("Review") && !offered.some((text) => /Always/.test(text)), JSON.stringify(offered));
  if (shown) await banner.locator('[data-answer="Review"]').click();
  const sheet = tab.locator(".hs-sheet");
  const opened = await sheet.waitFor({ timeout: 10000 }).then(() => true, () => false);
  const words = opened ? await sheet.innerText() : "";
  check(`${width}: the sheet's heading is the board's`, opened && (await sheet.locator(".hs-sheet-heading").innerText()).trim() === "Add shout to this project's commands?", words.slice(0, 300));
  check(
    `${width}: the sheet says the command in words, one row each`,
    ["The agent read the project and proposes this command", "Runs a program in this project", "tools/shout.sh", "Takes your words as its input", "On its standard input, never as an argument.", "Only reads", "Stops after 20 seconds.", "Show what TeaIDE writes to .teaide/commands.json", "Nothing runs now. Every run asks you first."].every((part) => words.includes(part)),
    words,
  );
  const presses = opened ? (await sheet.locator(".hs-sheet-actions button").allInnerTexts()).map((text) => text.trim()).sort() : [];
  check(`${width}: the sheet offers Deny and Add command`, presses.join("|") === "Add command|Deny", JSON.stringify(presses));
  await tab.waitForTimeout(500);
  if (shots) await tab.screenshot({ path: join(shots, `proposal-${width}.png`) });
  if (!phone && opened) await sheet.locator('[data-press="Add command"]').click();
  await view.close();
}
check("Add command writes .teaide/commands.json through the core", !!(await until(() => existsSync(declarations), 15000)));
const written = existsSync(declarations) ? JSON.parse(readFileSync(declarations, "utf8")) : {};
check("the file holds the proposed entry", JSON.stringify(written.commands?.["shout.say"]?.parameters) === JSON.stringify({ text: ["input", "your words"] }) && written.commands["shout.say"].program === "tools/shout.sh", JSON.stringify(written));
const keep = await until(() => logged("decision.asked").find((event) => shouters?.includes(event.payload.agent)), 120000);
check("the maker goes on with the command and the widget runs: it asks to keep Shouter", /Keep it\?/.test(keep?.payload.question ?? ""), JSON.stringify({ keep, problems, steps: logged("agent.step").filter((event) => shouters?.includes(event.payload.agent)).map((event) => event.payload.description), failed: logged("agent.failed") }));
const third = received().filter((one) => /^widget: .*shouter/.test(one.cue)).map((one) => one.last)[2] ?? "";
check("the maker's next turn names the declared command", /declared shout\.say/.test(third) && /Commands/.test(third), third.slice(0, 400));
if (keep) send("decision.answer", { decision: keep.payload.decision, choice: "Keep" });
send("tool.call", { call: "shout-1", integration: "commands", tool: "shout_say", arguments: { text: "hello" } });
const ran = await until(() => answers.get("shout-1"), 30000);
check("the declared command answers through the core, sealed", ran?.kind === "tool.answered" && /HELLO/.test(JSON.stringify(ran.payload)), JSON.stringify(ran));
check("what it wrote in its sealed copy never reaches the project", !existsSync(join(project, "shouted.txt")));

// Deny writes nothing.
const before = readFileSync(declarations, "utf8");
const whispering = await submitted("widget: a whisperer of my words");
const whisperers = await until(() => (agentsOf(whispering).length > 0 ? agentsOf(whispering) : null), 10000);
const denied = await until(() => proposed(whisperers), 90000);
check("a second proposal asks again", !!denied, JSON.stringify(problems));
if (denied) send("consent.answer", { consent: denied.payload.consent, grant: "deny" });
const finished = await until(() => logged("agent.finished").find((event) => whisperers?.includes(event.payload.agent)), 30000);
check("Deny ends the maker and says the command was not added", /whisper/.test(finished?.payload.summary ?? "") && /not added/.test(finished?.payload.summary ?? ""), JSON.stringify(finished));
check("Deny writes nothing", readFileSync(declarations, "utf8") === before);

check("the repository is untouched", repo("status", "--porcelain") === "", repo("status", "--porcelain"));
check("no page error", errors.length === 0, JSON.stringify(errors));
await browser.close();
socket.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
