// Every goal is a session to go on with (DESIGN.md §13, docs/dogfood D28, D23), end to end on a real core and the
// replay model (demo/agents/sessions.json, no tokens): the maker makes a Snake widget; "make it prettier and add a loop"
// in the composer follows up the same session and changes the same file in place, asking Keep again (D63); Rewind takes that turn back after a
// confirmation; New goal (⌘N) starts another goal, a project goal on a branch, and a follow-up to it after it ended
// continues on that branch with a new agent that goes on from the first; plain words change the session's settings
// (journaled, undoable, letting more run without asking waits for one plain yes); the sessions rail lists both goals,
// finds them by words, pins one and continues it on a click; and all of it is there again after the core restarts.
// Usage: node sessions.mjs [build dir] [screenshots dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start, stop } from "./harness.mjs";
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

const project = mkdtempSync(join(tmpdir(), "teaide-sessions-"));
const git = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
git("init", "-q", "-b", "main");
git("config", "user.name", "Tester");
git("config", "user.email", "tester@example.com");
mkdirSync(join(project, "lib"));
writeFileSync(join(project, "lib/dune"), "(library (name greetings))\n");
writeFileSync(join(project, "README.md"), "# Greetings\n");
git("add", "-A");
git("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/sessions.json") }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ budget: 400000, model: "claude-opus-5-5", models: ["claude-opus-5-5", "claude-sonnet-5", "claude-haiku-5"], edits: "ask_before_changes" }));
const config = process.env.TEAIDE_CONFIG;
const snakeFile = join(config, "widgets/Snake.elm");

const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const logged = (kind) => events().filter((event) => event.kind === kind);

const core = () =>
  start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"], env: process.env });
const address = (child) => new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
let page;
const open = async (url, { width = 1440, height = 900 } = {}) => {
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
const conversation = () => page.evaluate(() => document.querySelector('#canvas[data-view="agent"]')?.innerText ?? "");
const shoot = async (name) => {
  if (!shots) return;
  await page.evaluate(() => document.getAnimations().forEach((animation) => animation.effect?.getComputedTiming().endTime !== Infinity && animation.finish()));
  await page.screenshot({ path: join(shots, `sessions-${name}.png`) });
};
const socketed = (frame) =>
  page.evaluate(async (frame) => {
    const token = new URL(location.href).searchParams.get("token");
    const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
    await new Promise((opened) => (socket.onopen = opened));
    const call = frame.kind === "tool.call" ? frame.payload.call : null;
    const reply = new Promise((answered) => {
      socket.onmessage = (message) => {
        const got = JSON.parse(message.data);
        if (call === null || (got.reply && ["tool.answered", "tool.refused"].includes(got.reply.kind) && got.reply.payload.call === call)) answered(got.reply ?? null);
      };
      if (call === null) setTimeout(() => answered(null), 300);
    });
    socket.send(JSON.stringify(frame));
    const answer = await reply;
    socket.close();
    return answer;
  }, frame);
const tool = (name, args) => socketed({ kind: "tool.call", payload: { call: `sessions-${Math.random().toString(16).slice(2)}`, integration: "agents", tool: name, arguments: args } });
const accept = (diff) => socketed({ kind: "diff.accept", payload: { diff } });
const compose = async (text) => {
  await page.locator("#canvas .wb-composer-field").click();
  await page.keyboard.type(text);
  await page.keyboard.press("Enter");
};
const followedOf = (goal) => logged("goal.followed").filter((event) => event.payload.goal === goal);

// 1. The maker makes Snake from the start prompt
const narrow = async (pane, label) => {
  for (const width of [320, 420, 540]) {
    await page.evaluate((width) => { const canvas = document.querySelector('#canvas[data-view="agent"]'); if (canvas) canvas.style.inlineSize = `${width}px`; }, width);
    await page.evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))));
    const found = await page.evaluate(probe, { pane, inset: 0, top: 0 });
    const faults = [...found.words, ...found.sideways];
    check(`${label} at ${width} px: its text keeps 8 characters a line, no word breaks, no button runs past it`, found.panes > 0 && faults.length === 0, faults.slice(0, 4).join("; "));
  }
  await page.evaluate(() => document.querySelector('#canvas[data-view="agent"]')?.style.removeProperty("inline-size"));
};
let child = core();
let url = await address(child);
page = await open(url);
check("a project opens on Agents, the start prompt alone", await settled(() => !!document.querySelector('#canvas[data-view="start"] .sp-field'), null, 120000));
await page.locator("#canvas .sp-field").click();
await page.keyboard.type("Make a snake widget");
await page.keyboard.press("Enter");
check("the maker asks to keep Snake", await settled(() => !!document.querySelector('#canvas .wb-ruling[data-ruling="Keep"]'), null, 60000), await conversation());
await narrow('#canvas .w-callout:has(.wb-ruling[data-ruling="Keep"])', "the decision to keep Snake");
await page.locator('#canvas .wb-ruling[data-ruling="Keep"]').click();
const snake = await until(() => logged("goal.created")[0]?.payload.goal);
check("Snake is kept in the person's own TeaIDE", await until(() => logged("goal.ended").some((event) => event.payload.goal === snake)) && existsSync(snakeFile));
const first = existsSync(snakeFile) ? readFileSync(snakeFile, "utf8") : "";
check("the first Snake moves by buttons", first.includes('Widget.button "Left"') && !first.includes("Play again"));
await shoot("made");

// 2. A follow-up in the composer refines the same widget, in the same place, in the same session
await compose("make it prettier and add a loop");
const followed = await until(() => followedOf(snake)[0]);
check("the composer's words follow up the session shown, as turn 1", followed?.payload.turn === 1 && followed?.payload.target?.tag === "goal", JSON.stringify(followed));
check("no new goal was made of them", logged("goal.created").length === 1, String(logged("goal.created").length));
check("the composer is empty again", (await page.evaluate(() => document.querySelector("#canvas .wb-composer-field")?.value)) === "");
const made = await until(() => (logged("widget.made").length >= 2 ? logged("widget.made") : null), 60000);
check("the maker changed the same file in place", made?.[1]?.payload.path === made?.[0]?.payload.path && made?.[1]?.payload.widget === "Snake" && made?.[1]?.payload.previous === first, JSON.stringify(made?.map((event) => event.payload.path)));
check("the file holds the prettier Snake with its loop", await until(() => existsSync(snakeFile) && readFileSync(snakeFile, "utf8").includes("Play again")));
check("the transcript shows the person's reply as their turn, after the goal's", await settled(() => { const said = [...document.querySelectorAll('#canvas[data-view="agent"] .w-said')].map((turn) => turn.innerText); return said.length === 2 && /Make a snake widget/.test(said[0]) && /make it prettier and add a loop/.test(said[1]) && /^You · /.test(said[1]); }, null, 20000), await conversation());
check("D63: the refinement of a kept widget asks Keep again", await settled(() => !!document.querySelector('#canvas .wb-ruling[data-ruling="Keep"]') && /Keep the change\?/.test(document.querySelector('#canvas[data-view="agent"]')?.innerText ?? ""), null, 30000), await conversation());
await page.locator('#canvas .wb-ruling[data-ruling="Keep"]').click();
check("kept, the change stays", await settled(() => !document.querySelector('#canvas .wb-ruling[data-ruling="Keep"]'), null, 20000) && readFileSync(snakeFile, "utf8").includes("Play again"));
const prompt = followed ? JSON.parse(readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").trim().split("\n").filter((line) => JSON.parse(line).cue.startsWith("widget: make it prettier")).at(0) ?? "{}") : {};
check("the maker got the widget's whole source to change", (prompt.prompt ?? "").includes("change the widget Snake") && (prompt.prompt ?? "").includes('Widget.button "Left"'), (prompt.prompt ?? "").slice(0, 200));
await shoot("followed");

// 3. Rewind the latest turn, after a confirmation
await settled(() => !!document.querySelector('#canvas .wb-ruling[data-ruling="Rewind the latest follow-up"]'), null, 20000);
await page.locator('#canvas .wb-ruling[data-ruling="Rewind the latest follow-up"]').click();
check("Rewind asks first, naming what goes", await settled(() => /make it prettier and add a loop/.test(document.querySelector("#rewind")?.innerText ?? ""), null, 5000));
await shoot("rewind-confirm");
await page.locator("#rewind-confirm").click();
check("the rewind is journaled", !!(await until(() => logged("goal.rewound").find((event) => event.payload.goal === snake && event.payload.turn === 1), 10000)));
check("Snake is back as it was", readFileSync(snakeFile, "utf8") === first);
check("the follow-up leaves the conversation", await settled(() => !/make it prettier/.test(document.querySelector('#canvas[data-view="agent"]')?.innerText ?? ""), null, 10000), await conversation());
check("the goal's own turn cannot be rewound", /nothing_to_rewind/.test(JSON.stringify(await tool("rewind", { goal: snake }))));
check("and the composer is still empty", (await page.evaluate(() => document.querySelector("#canvas .wb-composer-field")?.value)) === "", await page.evaluate(() => document.querySelector("#canvas .wb-composer-field")?.value + " | " + document.body.innerText.slice(-400)));

// 4. New goal (⌘N) starts another goal, a project goal on a branch
await page.locator("#canvas .wb-composer-field").click();
await page.keyboard.press(`${mod}+n`);
check("⌘N opens a new chat", await settled(() => document.querySelector('#canvas .wb-ruling[data-ruling="New chat"]')?.shadowRoot?.querySelector("button")?.getAttribute("aria-pressed") === "true" && /new chat/i.test(document.querySelector("#canvas .wb-composer-field")?.getAttribute("placeholder") ?? ""), null, 5000));
await page.keyboard.type("Add a greeting helper to lib/greet.ml");
await page.keyboard.press("Enter");
const greeting = await until(() => logged("goal.created")[1]?.payload.goal);
check("a new goal is made, not a follow-up", !!greeting && followedOf(greeting).length === 0 && followedOf(snake).length === 1);
const firstDiff = await until(() => logged("diff.staged")[0]?.payload.diff, 60000);
await accept(firstDiff);
check("its change merges into its branch and the goal ends done", !!(await until(() => logged("goal.ended").find((event) => event.payload.goal === greeting && event.payload.ending.tag === "completed"), 60000)));
const branch = logged("goal.launched").find((event) => event.payload.goal === greeting)?.payload.branch;
check("the composer replies in the new chat now", await settled(() => /^Reply in “Add a greeting helper to lib\/greet\.ml”…$/.test(document.querySelector("#canvas .wb-composer-field")?.getAttribute("placeholder") ?? ""), null, 5000), await page.evaluate(() => document.querySelector("#canvas .wb-composer-field")?.getAttribute("placeholder")));

// 5. A follow-up to an ended project goal continues on its branch
await compose("also print it from lib/main.ml");
check("the follow-up goes to the project goal", !!(await until(() => followedOf(greeting)[0], 10000)));
const launches = await until(() => (logged("goal.launched").filter((event) => event.payload.goal === greeting).length >= 2 ? logged("goal.launched").filter((event) => event.payload.goal === greeting) : null), 20000);
check("on the same branch", launches?.[1]?.payload.branch === branch && !!branch, JSON.stringify(launches?.map((event) => event.payload.branch)));
const spawnedNow = await until(() => logged("agent.spawned").filter((event) => event.payload.goal === greeting).at(-1), 20000);
const planner = logged("agent.spawned").find((event) => event.payload.goal === greeting)?.payload.agent;
check("one new agent goes on from the planner, no second plan", spawnedNow?.payload.parent === planner && logged("agent.spawned").filter((event) => event.payload.goal === greeting && event.payload.parent === null).length === 1, JSON.stringify(spawnedNow));
const secondDiff = await until(() => logged("diff.staged")[1]?.payload.diff, 60000);
await accept(secondDiff);
check("the follow-up's change lands on the goal's branch beside the first", !!(await until(() => logged("goal.ended").filter((event) => event.payload.goal === greeting).length >= 2, 60000)) && git("show", `${branch}:lib/main.ml`).includes("Greet.greet") && git("show", `${branch}:lib/greet.ml`).includes("Hello"));
const brief = logged("agent.spawned").find((event) => event.payload.agent === spawnedNow?.payload.agent)?.payload.task ?? "";
check("its brief carries what came before", brief.includes("also print it") && brief.includes("Greeting helper"), brief.slice(0, 300));
await shoot("project-followed");

// 6. Settings in plain words: journaled, undoable; letting more run without asking waits for one yes
await compose("raise the budget to 2M");
check("“raise the budget to 2M” sets the session's budget, journaled", !!(await until(() => logged("session.set").find((event) => event.payload.goal === greeting && event.payload.setting.tag === "budget" && event.payload.setting.budget === 2000000), 10000)));
check("and starts no turn", followedOf(greeting).length === 1);
await compose("use a cheaper model");
check("“use a cheaper model” takes the next one down the person's list", !!(await until(() => logged("session.set").find((event) => event.payload.setting.tag === "model" && event.payload.setting.model === "claude-sonnet-5"), 10000)));
await compose("let it run tests without asking");
const consent = await until(() => logged("decision.asked").find((event) => /without asking you each time\?/.test(event.payload.question)), 10000);
check("letting tests run without asking asks one plain question first", /Let g\d+ run `pytest`.*and the tests integration without asking you each time\?/.test(consent?.payload.question ?? ""), consent?.payload.question);
check("and changes nothing before the yes", !logged("session.set").some((event) => event.payload.setting.tag === "autonomy"));
await settled(() => !!document.querySelector('#canvas .wb-ruling[data-ruling="Allow"]'), null, 10000);
await narrow('#canvas .w-callout:has(.wb-ruling[data-ruling="Allow"])', "the consent to run tests");
await page.locator('#canvas .wb-ruling[data-ruling="Allow"]').first().click();
check("after the yes, tests run without asking", !!(await until(() => logged("session.set").find((event) => event.payload.setting.tag === "autonomy" && event.payload.setting.commands.includes("dune test") && event.payload.setting.tools.includes("tests.*")), 10000)));
await page.locator('#canvas .wb-ruling[data-ruling="Session settings"]').first().click();
check("the session's popover shows its settings", await settled(() => /Session settings/.test(document.querySelector("#session-settings")?.innerText ?? "") && document.querySelector('#session-settings [data-tune="budget"]')?.getAttribute("value") === "2M" && document.querySelector('#session-settings [data-tune="Tests"]')?.hasAttribute("checked"), null, 10000), await page.evaluate(() => document.querySelector("#session-settings")?.outerHTML.slice(0, 600)));
await shoot("settings");
await page.locator("#session-settings .wb-tune-undo").click();
check("Undo in the popover takes the newest change back, journaled", !!(await until(() => logged("session.undone").find((event) => event.payload.goal === greeting), 10000)));
const session = await tool("session", { goal: greeting });
check("after the undo tests ask first again, the budget stays", !JSON.stringify(session).includes("tests.*") && JSON.stringify(session).includes('"budget":2000000'), JSON.stringify(session).slice(0, 400));

// 7. The sessions rail: both goals, search, pin, a click continues the other session
check("the rail beside the conversation lists both goals", await settled(() => { const rail = document.querySelector("#canvas .w-rail"); return rail?.checkVisibility() && /Make a snake widget/.test(rail.innerText) && /Add a greeting helper/.test(rail.innerText); }, null, 10000), await page.evaluate(() => document.querySelector("#canvas .w-rail")?.innerText));
const geometry = await page.evaluate(() => {
  const rail = document.querySelector("#canvas .w-rail")?.getBoundingClientRect();
  const column = document.querySelector('#canvas[data-view="agent"] > .cds--stack-vertical')?.getBoundingClientRect();
  return { rail: rail && [rail.left, rail.right], column: column && [column.left, column.right] };
});
check("at 1440 the rail stands left of the column, which is centred in the space the rail leaves: 504–1224", geometry.rail?.[0] === 0 && Math.round(geometry.rail?.[1]) === 288 && Math.round(geometry.column?.[0]) === 504 && Math.round(geometry.column?.[1]) === 1224, JSON.stringify(geometry));
const found = await page.evaluate(probe, { pane: '#canvas[data-view="agent"] .w-rail', inset: 16, top: 8 });
check(`the rail's text keeps its 16 px inset (${found.texts} texts)`, found.inset.length === 0, found.inset.slice(0, 3).join("; "));
await page.locator("#canvas .w-rail cds-search").locator("input").fill("snake");
check("search narrows the rail to the sessions with those words", await settled(() => { const text = document.querySelector("#canvas .w-rail")?.innerText ?? ""; return /Make a snake widget/.test(text) && !/Add a greeting helper/.test(text); }, null, 5000));
await page.locator("#canvas .w-rail cds-search").locator("input").fill("");
await page.locator('#canvas cds-icon-button:has-text("Pin this session")').first().click();
check("pinning is journaled and the rail puts it under Pinned", !!(await until(() => logged("session.marked").find((event) => event.payload.session.goal === greeting && event.payload.pin.tag === "pinned"), 10000)) && (await settled(() => /Pinned\s*\n[\s\S]*Add a greeting helper/.test(document.querySelector("#canvas .w-rail")?.innerText ?? ""), null, 10000)));
await page.locator("#canvas .w-rail .w-chat", { hasText: "Make a snake widget" }).click();
check("a click on a chat continues it", await settled(() => /Make a snake widget/.test(document.querySelector('#canvas[data-view="agent"] .cds--stack-horizontal > h3')?.textContent ?? "") && /Make a snake widget/.test(document.querySelector("#canvas .w-rail .w-row-picked")?.innerText ?? ""), null, 10000));

// Words that ask for something else in a chat offer a new chat first
await compose("fix the bug in lib/greet.ml");
check("words for another kind of work offer a new chat, and start nothing yet", await settled(() => /Start a new chat for it\?/.test(document.querySelector("#canvas .wb-composer-offer")?.innerText ?? ""), null, 10000) && !logged("goal.created").some((event) => event.payload.text === "fix the bug in lib/greet.ml"));
await narrow("#canvas .wb-composer-offer", "the offer of a new chat");
await page.locator("#offer-new").click();
check("Start a new chat starts it as a chat of its own", !!(await until(() => logged("goal.created").find((event) => event.payload.text === "fix the bug in lib/greet.ml"), 10000)) && followedOf(snake).length === 1);
await settled(() => /fix the bug in lib\/greet\.ml/.test(document.querySelector("#canvas .w-rail .w-chat")?.innerText ?? ""), null, 10000);
await page.locator("#canvas .w-rail .w-chat", { hasText: "Make a snake widget" }).click();
await settled(() => /Make a snake widget/.test(document.querySelector('#canvas[data-view="agent"] .cds--stack-horizontal > h3')?.textContent ?? ""), null, 10000);
await shoot("rail");
const listed = await tool("sessions", { query: "snake" });
check("agents.sessions lists the same sessions, by words", /Make a snake widget/.test(JSON.stringify(listed)) && !/greeting/.test(JSON.stringify(listed)), JSON.stringify(listed).slice(0, 300));

// 8. The sessions outlive the core
await page.context().close();
stop(child);
await new Promise((wait) => setTimeout(wait, 1500));
child = core();
url = await address(child);
page = await open(url);
check("after a restart the conversation and the rail are back", await settled(() => /Make a snake widget/.test(document.querySelector("#canvas .w-rail")?.innerText ?? "") && /Add a greeting helper/.test(document.querySelector("#canvas .w-rail")?.innerText ?? ""), null, 120000));
await compose("make it prettier and add a loop");
check("and a follow-up after the restart goes on with the same session", !!(await until(() => followedOf(snake).length === 2 && logged("widget.made").length >= 3, 60000)) && readFileSync(snakeFile, "utf8").includes("Play again"));
check("no page errors", errors.length === 0, errors.join("\n"));

await browser.close();
stop(child);
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
