import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, copyFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start, stop } from "./harness.mjs";
import { builtinOnly } from "./chrome.mjs";

// The agents integration on the replay provider: goals, agents, timelines, usage, wait and schedules as tools the
// palette lists, a widget calls and an agent calls through the consent card. No tokens are spent.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-orchestra-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
mkdirSync(join(project, "app/api/posts"), { recursive: true });
copyFileSync(join(root, "demo/projects/taxonomy/app/api/posts/route.ts"), join(project, "app/api/posts/route.ts"));
writeFileSync(join(project, ".gitignore"), "widgets/\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
mkdirSync(join(project, "widgets"));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ budget: 400000 }));

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy" },
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const context = await browser.newContext({ viewport: { width: 1600, height: 1000 } });
const page = await context.newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
await page.goto(builtinOnly(url));

const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe().catch(() => null);
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(200);
  }
};
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const tool = (name, args = {}) =>
  page.evaluate(
    async ({ name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `orchestra-${Math.random().toString(16).slice(2)}`;
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused") && frame.reply.payload.call === call) answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration: "agents", tool: name, arguments: args } }));
      const answer = await reply;
      socket.close();
      return answer;
    },
    { name, args },
  );
const answered = async (name, args) => {
  const reply = await tool(name, args);
  return reply.kind === "tool.answered" ? reply.payload.result : { refused: reply.payload.problem };
};
const goals = () => page.evaluate(() => [...document.querySelectorAll(".node.goal")].map((n) => ({ id: n.id.replace(/^g-/, ""), text: n.innerText })));
const heading = () => page.evaluate(() => document.querySelector("#queue cds-modal-heading")?.innerText ?? "");
const footer = (label) => page.locator("#queue cds-modal-footer-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();

await settled(() => document.querySelectorAll("cds-side-nav-link").length >= 2, null, 30000);

// The palette lists the integration's tools with their access tags, and its form starts a goal.
await page.mouse.click(1200, 600);
await page.keyboard.press("Meta+Shift+P");
await settled(() => document.querySelector("#file-search")?.value === ">", null, 5000);
await page.locator("#file-search input").fill(">agents start_goal");
check(
  "the palette lists agents.start_goal, tagged changes",
  await settled(() => [...document.querySelectorAll("#finder [role=option]")].some((o) => /start_goal/.test(o.innerText) && /agents/.test(o.innerText) && /changes/.test(o.innerText)), null, 20000),
);
await page.locator("#file-search input").fill(">agents timeline");
check(
  "the palette lists agents.timeline, tagged reads",
  await settled(() => [...document.querySelectorAll("#finder [role=option]")].some((o) => /timeline/.test(o.innerText) && /reads/.test(o.innerText)), null, 5000),
);
await page.locator("#file-search input").fill(">agents start_goal");
await settled(() => /start_goal/.test(document.querySelector("#finder [role=option]")?.innerText ?? ""), null, 5000);
await page.locator("#file-search input").press("Enter");
check("start_goal opens a form from its schema", await settled(() => !!document.querySelector('#palette-tool cds-text-input[data-field="text"]'), null, 5000));
await page.locator('#palette-tool cds-text-input[data-field="text"] input').fill("Fix the posts API crash after the Prisma migration");
await page.locator("#palette-run").click();
check("the palette's start_goal answers with the goal, drawn by Auto", await settled(() => /g\d+/.test(document.querySelector("#pin .pin-result")?.innerText ?? ""), null, 15000));
const first = await until(async () => (await goals())[0]?.id, 15000);
check("the goal appears on the board", !!first, JSON.stringify(await goals()));
await page.keyboard.press("Escape");

// Reading tools.
const listed = await answered("goals");
check("agents.goals lists the goal with its text", (listed.goals ?? []).some((g) => g.id === first && /posts API crash/.test(g.text)), JSON.stringify(listed));
const waited = await answered("wait", { goal: first, seconds: 60 });
check("agents.wait returns once the goal needs the person", waited.outcome === "needs_you" && waited.waiting.length > 0, JSON.stringify(waited).slice(0, 300));
const crew = await answered("agents", { goal: first });
check("agents.agents lists the goal's planner and its three agents", (crew.agents ?? []).length === 4, JSON.stringify(crew).slice(0, 300));
const queue = await answered("waiting");
check("agents.waiting lists what waits in the review queue", (queue.waiting ?? []).length > 0, JSON.stringify(queue).slice(0, 300));
const told = await answered("timeline", { id: first });
const kinds = new Set((told.events ?? []).map((e) => e.kind));
check(
  "agents.timeline tells the goal's story from the log",
  ["goal.created", "goal.launched", "agent.spawned", "agent.step", "decision.asked"].every((kind) => kinds.has(kind)),
  [...kinds].join(", "),
);
const planner = (crew.agents ?? []).find((a) => /Plan the goal/.test(a.task));
const own = await answered("timeline", { id: planner?.id ?? "" });
check("an agent's timeline holds only its own events", (own.events ?? []).length > 0 && own.events.every((e) => !e.agent || e.agent === planner.id), JSON.stringify(own).slice(0, 300));
const spent = await answered("usage");
check("agents.usage counts tokens per goal against its budget", spent.tokens > 0 && (spent.goals ?? []).some((g) => g.id === first && g.budget === 400000 && /^replay/.test(g.model)), JSON.stringify(spent).slice(0, 300));
const missing = await tool("timeline", {});
check("a missing argument is a typed refusal", missing.kind === "tool.refused" && /missing_argument/.test(JSON.stringify(missing.payload)), JSON.stringify(missing));
const stopped = await answered("stop_goal", { goal: first });
check("agents.stop_goal stops the goal", stopped.goal === first && !!(await until(async () => (await goals()).find((g) => g.id === first && /Stopped/.test(g.text)))), JSON.stringify(stopped));
const again = await tool("stop_goal", { goal: first });
check("stopping it again is refused with goal_not_running", /goal_not_running/.test(JSON.stringify(again.payload)), JSON.stringify(again));

// Schedules.
const made = await answered("schedule_goal", { text: "Hand the crash to a team", every_minutes: 1440, runs: 2 });
check("agents.schedule_goal creates a schedule", /^s\d+$/.test(made.schedule ?? ""), JSON.stringify(made));
const bad = await tool("schedule_goal", { text: "x", every_minutes: 0 });
check("a zero interval is refused", /invalid_interval/.test(JSON.stringify(bad.payload)), JSON.stringify(bad));
let schedules = await answered("schedules");
const listedSchedule = (schedules.schedules ?? []).find((s) => s.id === made.schedule);
check("agents.schedules lists it as active with its next run", listedSchedule?.state === "active" && /^\d{4}-\d\d-\d\dT/.test(listedSchedule?.next ?? ""), JSON.stringify(schedules));
const paused = await answered("pause_schedule", { schedule: made.schedule });
schedules = await answered("schedules");
check("pausing it shows it paused", paused.schedule === made.schedule && schedules.schedules.find((s) => s.id === made.schedule)?.state === "paused", JSON.stringify(schedules));
await answered("resume_schedule", { schedule: made.schedule });
const ran = await answered("run_schedule", { schedule: made.schedule });
check("run_schedule starts its goal now", /^g\d+$/.test(ran.goal ?? ""), JSON.stringify(ran));
schedules = await answered("schedules");
const runningSchedule = schedules.schedules.find((s) => s.id === made.schedule);
check("the schedule waits for its running goal and counts the run", runningSchedule?.state === "waiting" && runningSchedule.fired === 1 && runningSchedule.last_goal === ran.goal, JSON.stringify(runningSchedule));
const held = await tool("run_schedule", { schedule: made.schedule });
check("a second run while its goal runs is refused", /schedule_running/.test(JSON.stringify(held.payload)), JSON.stringify(held));

// The scheduled goal's agent starts another goal through the agents integration: the consent card asks first.
check("the scheduled goal's agent asks before starting a goal", !!(await until(async () => Number((await page.evaluate(() => document.querySelector("#queue-action cds-badge-indicator")?.getAttribute("count"))) ?? "0") > 0, 30000)));
await page.click("#queue-action");
await page.waitForSelector("#queue");
const consent = await until(async () => {
  const shown = await heading();
  if (/^Allow agents\.start_goal\?/.test(shown)) return shown;
  await page.evaluate(() => document.activeElement?.blur());
  await page.keyboard.press("j");
  return null;
}, 15000);
check("the consent card names agents.start_goal", !!consent, await heading());
check(
  "the consent card draws the goal's text with Auto",
  !!(await until(async () => /posts API crash/.test(await page.evaluate(() => document.querySelector("#queue .consent-arguments")?.innerText ?? "")), 10000)),
);
if (shots) await page.screenshot({ path: join(shots, "orchestra-consent.png") });
const before = (await goals()).length;
await footer("Allow once").click();
await page.keyboard.press("Escape");
check(
  "after Allow once the delegated goal appears on the board",
  !!(await until(async () => (await goals()).length > before && (await goals()).some((g) => g.id !== first && /posts API crash/.test(g.text)), 30000)),
  JSON.stringify(await goals()),
);
check(
  "the delegating goal finishes",
  !!(await until(async () => (await answered("goals")).goals.find((g) => g.id === ran.goal)?.ended === "done", 30000)),
  JSON.stringify(await answered("goals")),
);
schedules = await answered("schedules");
check("once its goal ended the schedule is active again", schedules.schedules.find((s) => s.id === made.schedule)?.state === "active", JSON.stringify(schedules));
await answered("run_schedule", { schedule: made.schedule });
await until(async () => (await answered("schedules")).schedules.find((s) => s.id === made.schedule)?.fired === 2, 10000);
const spentRuns = await tool("run_schedule", { schedule: made.schedule });
check("after its runs the schedule is finished", /schedule_finished|schedule_running/.test(JSON.stringify(spentRuns.payload)), JSON.stringify(spentRuns));

// A widget composes the integration with its call module.
const hourly = await answered("schedule_goal", { text: "Hand the crash to a team", every_minutes: 60 });
copyFileSync(join(root, "demo/widgets/73-Orchestra.elm"), join(project, "widgets/Orchestra.elm"));
check("the Orchestra widget is a screen in the side navigation", await settled(() => [...document.querySelectorAll("cds-side-nav-link")].some((l) => /Orchestra/.test(l.innerText)), null, 60000));
await page.locator("cds-side-nav-link", { hasText: /Orchestra/ }).click();
check(
  "the Orchestra widget draws goals and schedules from the agents integration",
  await settled(() => {
    const text = document.querySelector("#screen")?.innerText ?? "";
    return /Hand the crash to a team/.test(text) && /posts API crash/.test(text) && /Schedules/.test(text);
  }, null, 30000),
  await page.evaluate(() => (document.querySelector("#screen")?.innerText ?? "none").slice(0, 300)),
);
if (shots) await page.screenshot({ path: join(shots, "orchestra-widget.png") });
const pause = page.locator("#screen cds-button", { hasText: /^\s*Pause\s*$/ }).first();
if ((await pause.count()) > 0) {
  await pause.click();
  await page.click("#queue-action");
  await page.waitForSelector("#queue");
  const widgetConsent = await until(async () => {
    const shown = await heading();
    if (/^Allow agents\.pause_schedule\?/.test(shown)) return shown;
    await page.evaluate(() => document.activeElement?.blur());
    await page.keyboard.press("j");
    return null;
  }, 15000);
  check("the widget's Pause asks through the consent card", !!widgetConsent, await heading());
  await until(async () => /s\d+/.test(await page.evaluate(() => document.querySelector("#queue .consent-arguments")?.innerText ?? "")), 10000);
  await footer("Allow once").click();
  await page.keyboard.press("Escape");
  check(
    "after Allow once the widget's schedule is paused",
    !!(await until(async () => (await answered("schedules")).schedules.find((s) => s.id === hourly.schedule)?.state === "paused", 15000)),
  );
} else check("the widget offers Pause on the schedule", false, await page.evaluate(() => (document.querySelector("#screen")?.innerText ?? "").slice(0, 400)));
await answered("delete_schedule", { schedule: made.schedule });
await answered("delete_schedule", { schedule: hourly.schedule });
check("delete_schedule removes it", !(await answered("schedules")).schedules.some((s) => s.id === made.schedule || s.id === hourly.schedule));

for (const goal of (await answered("goals")).goals.filter((g) => g.ended === "")) await tool("stop_goal", { goal: goal.id });
check("no page errors", errors.length === 0, JSON.stringify(errors.slice(0, 5)));
await browser.close();
stop(child);
const failed = results.filter((r) => !r.ok).length;
console.log(`${results.length - failed} of ${results.length} checks passed`);
process.exit(failed ? 1 : 0);
