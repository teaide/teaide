// The Classic IDE pack's agent pane on the replay provider: a goal whose agent runs out of the token budget says so and
// offers to go on; raising the budget resumes the agent from its journal (its first turn is not asked of the model
// again), warns at 80 % of the new budget, and the goal ends done. No tokens are spent.
// Usage: node agent-pane.mjs [build dir] [screenshots dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, copyFileSync, readFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-pane-"));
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
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ budget: 400000 }));
const touched = () =>
  repo("status", "--porcelain", "--untracked-files=all")
    .split("\n")
    .filter((line) => line !== "" && !line.startsWith("?? _build/") && line !== "?? .teaide/agents.json")
    .join("\n");
const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const logged = (kind) => events().filter((event) => event.kind === kind);

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy" },
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(200);
  }
};
const pane = () => page.evaluate(() => document.querySelector('.wb-view[data-view="agent"]')?.innerText ?? "");
const shoot = async (name, selector) => {
  if (!shots) return;
  const box = selector ? await page.locator(selector).first().boundingBox() : null;
  await page.screenshot({ path: join(shots, `pane-${name}.png`), ...(box ? { clip: box } : {}) });
};
const tool = (name, args) =>
  page.evaluate(
    async ({ name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `pane-${Math.random().toString(16).slice(2)}`;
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

await page.goto(`${url}&workspace=classic-ide&layout=Code`);
check("the pack draws the workbench", await settled(() => document.querySelector(".wb-rail") && document.querySelector(".wb-composer-field"), null, 120000));
await page.locator(".wb-composer-field").click();
await page.keyboard.type("Profile the posts API");
await page.keyboard.press("Enter");

// the budget runs out
check(
  "a goal its budget stopped says so plainly in the agent pane",
  await settled(() => /Stopped: the last turn went 100k past the 400k token budget/.test(document.querySelector('.wb-view[data-view="agent"]')?.innerText ?? ""), null, 60000),
  await pane(),
);
const ended = logged("goal.ended").at(-1);
check(
  "the goal ended over its budget, and it and the turn that passed it journal by how much",
  ended?.payload.ending.tag === "over_budget" &&
    ended.payload.ending.over === ended.payload.ending.spent - ended.payload.ending.budget &&
    logged("budget.tick").filter((tick) => tick.payload.over !== undefined && tick.payload.over !== null).map((tick) => tick.payload.over).join() === String(ended.payload.ending.over),
  JSON.stringify(ended),
);
const goal = ended?.payload.goal;
check("its agent stopped because the budget is spent", logged("agent.stopped").some((event) => event.payload.cause.tag === "budget_spent"));
const raise = page.locator('.wb-view[data-view="agent"] .wb-ruling', { hasText: "Raise budget and continue" });
check("the stopped goal offers to raise the budget and continue", (await raise.count()) === 1);
check("and to open .teaide/agents.json", /Open \.teaide\/agents\.json/.test(await pane()));
await shoot("stopped", '.wb-pane[data-pane="right"]');

const below = await tool("continue", { goal, budget: 400100 });
check("continuing below what the goal spent is refused", below.kind === "tool.refused" || /budget_below_spent/.test(JSON.stringify(below)), JSON.stringify(below));
const unknown = await tool("continue", { goal: "g999", budget: 900000 });
check("continuing a goal that does not exist is refused", /goal_not_found/.test(JSON.stringify(unknown)), JSON.stringify(unknown));

// raise it
await raise.click();
check("the raise opens a small dialog with the choices", await settled(() => !!document.querySelector("#goal-raise cds-radio-button[value='twice']"), null, 5000));
await shoot("raise", "#goal-raise");
await page.locator("#goal-raise cds-radio-button[value='twice']").click();
check("×2 doubles the budget", await settled(() => /Continue with 800k/.test(document.querySelector("#goal-raise-confirm")?.textContent ?? ""), null, 5000), await page.evaluate(() => document.querySelector("#goal-raise-confirm")?.textContent));
await page.locator("#goal-raise cds-radio-button[value='typed']").click();
await page.locator("#goal-raise-tokens").locator("input").fill("300k");
check("a custom budget below what it spent cannot be confirmed", await settled(() => document.querySelector("#goal-raise-confirm")?.hasAttribute("disabled"), null, 5000));
await page.locator("#goal-raise-tokens").locator("input").fill("800k");
check("a custom budget above it can", await settled(() => !document.querySelector("#goal-raise-confirm")?.hasAttribute("disabled") && /800k/.test(document.querySelector("#goal-raise-confirm")?.textContent ?? ""), null, 5000));
await page.locator("#goal-raise-confirm").click();

const raised = await until(() => logged("goal.budget_raised")[0], 10000);
check("the raise is journaled with the old and the new budget", raised?.payload.previous === 400000 && raised?.payload.budget === 800000 && raised?.payload.goal === goal, JSON.stringify(raised));
const resumed = await until(() => logged("agent.resumed")[0], 10000);
check("the stopped agent resumes from its journal", (resumed?.payload.replayed ?? 0) > 0, JSON.stringify(resumed));
check("the agents settings file is unchanged", JSON.parse(readFileSync(join(project, ".teaide/agents.json"), "utf8")).budget === 400000);
check("a running goal cannot be raised", /goal_still_running/.test(JSON.stringify(await tool("continue", { goal, budget: 900000 }))));

check(
  "past 80 % of the budget the pane warns calmly",
  await settled(() => /\d+% of the budget is spent/.test(document.querySelector('.wb-view[data-view="agent"]')?.innerText ?? ""), null, 30000),
  await pane(),
);
const answer = page.locator('.wb-view[data-view="agent"] .wb-ruling', { hasText: "In memory" });
check("the resumed agent goes on and asks its question", await answer.first().waitFor({ timeout: 30000 }).then(() => true, () => false), await pane());
await shoot("warning", '.wb-pane[data-pane="right"]');
await answer.first().click();
const done = await until(() => logged("goal.ended").filter((event) => event.payload.goal === goal).at(1), 30000);
check("the goal then ends done", done?.payload.ending.tag === "completed", JSON.stringify(done));
const received = readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line));
check(
  "the agent's first turn is not asked of the model again",
  received.filter((turn) => turn.cue === "part: Measure the posts query: time GET /api/posts in app/api/posts/route.ts and say what a cache would save").length === 3,
  JSON.stringify(received.map((turn) => turn.cue)),
);
// a widget for the IDE goes to the widget maker in the person's own TeaIDE, never into the project
const goalsBefore = logged("goal.created").length;
// The composer replies in the chat shown; New chat (⌘N) starts another one
const fresh = async () => {
  const link = page.locator('.wb-view[data-view="agent"] .wb-composer-new');
  if ((await link.count()) > 0) await link.first().click();
};
const ask = async (text) => {
  await fresh();
  await page.locator(".wb-composer-field").click();
  await page.keyboard.type(text);
  await page.keyboard.press("Enter");
  return until(() => logged("goal.created")[goalsBefore + (text === "make a 2048 widget for the IDE" ? 0 : 1)]?.payload.goal, 10000);
};
const widgetGoal = await ask("make a 2048 widget for the IDE");
const routedTo = await until(() => logged("goal.routed").find((event) => event.payload.goal === widgetGoal), 10000);
check("a widget for the IDE routes to the person's TeaIDE by its words", routedTo?.payload.target.tag === "workspace" && routedTo?.payload.target.place.tag === "personal" && routedTo?.payload.by.tag === "hints", JSON.stringify(routedTo));
check(
  "the maker's row shows what it does and for how long",
  await settled(() => [...document.querySelectorAll('.wb-view[data-view="agent"] .w-since')].some((line) => /Writing the widget|Building Game2048/.test(line.innerText) && /\d+ s/.test(line.innerText)), null, 30000),
  await pane(),
);
const keep = page.locator('.wb-view[data-view="agent"] .wb-ruling', { hasText: "Keep" });
check("the maker builds it and asks whether to keep it", await keep.first().waitFor({ timeout: 60000 }).then(() => true, () => false), await pane());
const spawnedFor = (goal) => logged("agent.spawned").filter((event) => event.payload.goal === goal);
check("no planner and no fan-out: one maker agent", spawnedFor(widgetGoal).length === 1 && spawnedFor(widgetGoal)[0].payload.title === "Widget for your TeaIDE", JSON.stringify(spawnedFor(widgetGoal).map((event) => event.payload.title)));
await shoot("widget-keep", '.wb-pane[data-pane="right"]');
await keep.first().click();
check("kept, the agent says where the widget lives", !!(await until(() => logged("agent.finished").find((event) => event.payload.agent === spawnedFor(widgetGoal)[0].payload.agent && /Game2048 is in your own TeaIDE/.test(event.payload.summary)), 10000)));
check("the widget is in the person's TeaIDE folder", existsSync(join(process.env.TEAIDE_CONFIG, "widgets/Game2048.elm")));
check("and not in the project", !existsSync(join(project, "widgets/Game2048.elm")) && touched() === "", touched());
check("the widget goal ends done", !!(await until(() => logged("goal.ended").find((event) => event.payload.goal === widgetGoal && event.payload.ending.tag === "completed"), 10000)));
const order = (kind, test) => events().find((event) => event.kind === kind && test(event))?.seq ?? Infinity;
check(
  "a widget goal ends once, after its maker finished, never as no work",
  logged("goal.ended").filter((event) => event.payload.goal === widgetGoal).length === 1 &&
    order("goal.ended", (event) => event.payload.goal === widgetGoal) > order("agent.finished", (event) => event.payload.agent === spawnedFor(widgetGoal)[0].payload.agent),
  JSON.stringify(logged("goal.ended").filter((event) => event.payload.goal === widgetGoal)),
);

const databaseGoal = await ask("можешь сделать виджет чтобы можно было подключиться к локальной бд и видеть таблицы");
check(
  "the sqlgg sentence routes to the workspace, and with no database integration the maker says what it needs",
  !!(await until(() => logged("agent.finished").find((event) => spawnedFor(databaseGoal).some((spawned) => spawned.payload.agent === event.payload.agent) && /needs an integration first: a SQLite or Postgres integration/.test(event.payload.summary)), 30000)),
  JSON.stringify(logged("goal.routed").at(-1)),
);
check("nothing was written to the project", touched() === "", touched());

// stopping: a bare stop word while a goal runs offers to stop it instead of starting a goal; the header's Stop asks first
const typed = async (text) => {
  await page.locator(".wb-composer-field").click();
  await page.keyboard.type(text);
  await page.keyboard.press("Enter");
};
const created = () => logged("goal.created").length;
await typed("стоп");
check("a stop word with no goal running starts nothing and says so", await settled(() => /nothing to stop/.test(document.body.innerText), null, 5000) && created() === goalsBefore + 2, String(created()));
await fresh();
await typed("Fix the posts API crash after the Prisma migration");
const crash = await until(() => logged("goal.created")[goalsBefore + 2]?.payload.goal, 10000);
await until(() => logged("agent.spawned").filter((event) => event.payload.goal === crash).length >= 4, 30000);
const before = created();
await typed("стоп");
check("a bare stop word while a goal runs offers to stop it", await settled(() => /Stop the running goal\?/.test(document.querySelector("#halt")?.innerText ?? ""), null, 5000));
check("and starts no goal", created() === before, String(created()));
await shoot("stop-confirm", "#halt");
await page.keyboard.press("Escape");
check("Keep going leaves it running", await settled(() => !document.querySelector("#halt"), null, 5000) && !logged("goal.ended").some((event) => event.payload.goal === crash));
const headerStop = page.locator('.wb-view[data-view="agent"] .wb-ruling', { hasText: "Stop goal" });
check("a running goal has Stop in its header", (await headerStop.count()) >= 1);
await headerStop.first().click();
check("which asks first", await settled(() => !!document.querySelector("#halt-confirm"), null, 5000));
await page.locator("#halt-confirm").click();
check("and then stops the goal", !!(await until(() => logged("goal.ended").find((event) => event.payload.goal === crash && event.payload.ending.tag === "stopped"), 15000)));
check("a stopped goal offers no Stop", await settled(() => !document.querySelector('.wb-view[data-view="agent"] .wb-ruling[data-ruling="Stop goal"]'), null, 5000));

// The workbench holds at every width the session screens are drawn for: from a phone's 320 px to a desktop's, nothing
// in the header or the agent pane, wherever it is open, runs past the window or scrolls sideways.
for (const [width, height] of [[320, 640], [390, 844], [768, 1024], [1024, 768], [1440, 900]]) {
  await page.setViewportSize({ width, height });
  await page.waitForTimeout(400);
  const runs = await page.evaluate(() => {
    const header = document.querySelector(".wb-header");
    const found = document.querySelector('.wb-view[data-view="agent"]');
    const view = found && found.checkVisibility() && found.getBoundingClientRect().width > 0 ? found : null;
    return {
      page: document.documentElement.scrollWidth - document.documentElement.clientWidth,
      header: [...(header?.children ?? [])].filter((node) => node.checkVisibility() && node.getBoundingClientRect().right > innerWidth + 0.5).map((node) => node.id || node.className),
      pane: view ? view.scrollWidth - view.clientWidth : 0,
      past: view ? [...view.querySelectorAll("*")].filter((node) => node.checkVisibility() && node.getBoundingClientRect().right > view.getBoundingClientRect().right + 0.5).slice(0, 3).map((node) => `${node.tagName.toLowerCase()}.${[...node.classList].join(".")}`) : [],
    };
  });
  check(`at ${width} px nothing in the header or the agent pane runs past the window`, runs.page <= 0 && runs.header.length === 0 && runs.pane <= 1, JSON.stringify(runs));
}
check("no page errors", errors.length === 0, errors.join("\n"));

await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
