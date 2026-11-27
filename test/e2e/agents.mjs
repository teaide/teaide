import { chromium } from "playwright-core";
import { spawn, execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, copyFileSync, readFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import * as chrome from "./chrome.mjs";
import "./harness.mjs";

// Live agents on the replay provider: goal → planner → agents → question → consent card → diff return and accept →
// merge into the goal branch → stop, and a goal that runs out of its token budget. No tokens are spent.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  if (!ok) console.log(`FAIL  ${name}${detail ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-agents-"));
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

const child = spawn(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy" },
});
process.on("exit", () => child.kill());
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1600, height: 1000 } });
const errors = [];
const foreign = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("request", (r) => !r.url().startsWith(new URL(url).origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
await page.goto(chrome.address(url));
await chrome.drawn(page);
console.log(`workspace: ${chrome.mode}`);
await chrome.go(page, "Agents");

const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe().catch(() => null);
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(200);
  }
};
const nodes = (selector) => page.evaluate((s) => [...document.querySelectorAll(s)].map((n) => n.innerText), selector);
const goalText = (goal) => page.evaluate((id) => document.getElementById(`g-${id}`)?.innerText ?? "", goal);
const goals = () => page.evaluate(() => [...document.querySelectorAll(".node.goal")].map((n) => n.id.replace(/^g-/, "")));
const submit = async (text) => {
  const before = await goals();
  const line = await chrome.composer(page);
  await line.fill(text);
  await line.press("Enter");
  return until(async () => (await goals()).find((goal) => !before.includes(goal)), 15000);
};
const waiting = () => page.evaluate(() => Number(document.querySelector("#queue-action cds-badge-indicator")?.getAttribute("count") ?? "0"));
const heading = () => page.evaluate(() => document.querySelector("#queue cds-modal-heading")?.innerText ?? "");
const kind = () =>
  page.evaluate(() => {
    const modal = document.querySelector("#queue");
    if (!modal) return "closed";
    if (modal.querySelector("x-diff")) return "diff";
    if (modal.querySelector(".consent-arguments") || /^Allow /.test(modal.querySelector("cds-modal-heading")?.innerText ?? "")) return "consent";
    if (/Merge conflict/.test(modal.querySelector("cds-modal-heading")?.innerText ?? "")) return "conflict";
    if (modal.querySelector("cds-modal-body cds-button")) return "question";
    return "empty";
  });
const footer = (label) => page.locator("#queue cds-modal-footer-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
const tool = (integration, name, args) =>
  page.evaluate(
    async ({ integration, name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `agents-${Math.random().toString(16).slice(2)}`;
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused") && frame.reply.payload.call === call) answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration, tool: name, arguments: args } }));
      const answer = await reply;
      socket.close();
      return answer;
    },
    { integration, name, args },
  );

// Goal 1: the whole loop.
const first = await submit("Fix the posts API crash after the Prisma migration");
check("a goal typed in the command line becomes a goal node", !!first, String(first));
check(
  "the goal runs on its own branch with a token budget",
  !!(await until(async () => /of 400,000 tokens/.test(await goalText(first)) && /teaide\/g\d+/.test(await goalText(first)))),
  await goalText(first),
);
check(
  "the planner splits the goal into three agents",
  !!(await until(async () => (await nodes(".node.agent")).filter((text) => !/Plan the goal/.test(text) && /Sentry issue|route\.ts|Slack/.test(text)).length === 3)),
  JSON.stringify(await nodes(".node.agent")),
);
check(
  "the planner node finishes with its plan",
  (await nodes(".node.agent")).some((text) => /Plan the goal/.test(text) && /Done/.test(text)),
  JSON.stringify(await nodes(".node.agent")),
);
check("agents spend tokens from the recorded turns", !!(await until(async () => /[1-9][\d,]* of 400,000 tokens/.test(await goalText(first)))), await goalText(first));
check("an agent that waits for the person is marked", !!(await until(async () => (await page.locator(".node.needs-you").count()) > 0)));
await until(async () => (await waiting()) >= 3, 20000);
if (shots) await page.screenshot({ path: join(shots, "agents-board.png") });

await page.click("#queue-action");
await page.waitForSelector("#queue");
let consented = false;
let answered = false;
let returned = false;
let accepted = false;
const moved = (before) => until(async () => (await heading()) !== before, 8000);
for (let i = 0; i < 60 && !(consented && answered && accepted); i++) {
  const now = await until(async () => {
    const value = await kind();
    return value === "empty" ? null : value;
  }, 3000);
  const shown = await heading();
  if (now === "consent" && !consented) {
    check("an irreversible call shows a consent card", /^Allow slack\.slack_send_message\?/.test(shown), shown);
    const drawn = await until(async () => {
      const text = await page.evaluate(() => document.querySelector("#queue .consent-arguments")?.innerText ?? "");
      return /C01/.test(text) && /TAXONOMY-4F/.test(text) ? text : null;
    }, 10000);
    check("the consent card draws the arguments with Auto", !!drawn, String(drawn));
    check(
      "the consent card offers Allow once, Always for this goal and Deny",
      (await footer("Allow once").count()) + (await footer("Always for this goal").count()) + (await footer("Deny").count()) === 3,
    );
    if (shots) await page.screenshot({ path: join(shots, "agents-consent.png") });
    await footer("Allow once").click();
    consented = true;
    await moved(shown);
  } else if (now === "question" && !answered) {
    check("an agent's Person.ask is a question in the queue", /TAXONOMY-4G/.test(shown), shown);
    await page.locator("#queue cds-modal-body cds-button", { hasText: "Yes, both routes" }).click();
    answered = true;
    await moved(shown);
  } else if (now === "diff" && !returned) {
    await page.waitForFunction(() => document.querySelector("#queue x-diff .cm-merge-b .cm-content")?.textContent.includes("posts_unavailable"), null, { timeout: 8000 }).then(
      () => check("the agent's staged edit shows as a diff", true),
      () => check("the agent's staged edit shows as a diff", false),
    );
    if (shots) await page.screenshot({ path: join(shots, "agents-diff.png") });
    await page.keyboard.press("r");
    await page.waitForFunction(() => document.activeElement?.id === "return-note", null, { timeout: 3000 });
    await page.keyboard.type("Add a Retry-After header");
    await page.keyboard.press("Enter");
    returned = true;
    await moved(shown);
  } else if (now === "diff" && returned && !accepted && /Retry-After/.test(shown)) {
    await page.waitForFunction(() => document.querySelector("#queue x-diff .cm-merge-b .cm-content")?.textContent.includes("Retry-After"), null, { timeout: 8000 }).then(
      () => check("a returned diff comes back reworked with the note", true),
      () => check("a returned diff comes back reworked with the note", false),
    );
    await page.evaluate(() => document.activeElement?.blur());
    await page.keyboard.press("a");
    accepted = true;
    await moved(shown);
  } else if (now === null || now === "closed") {
    if (now === "closed") await page.click("#queue-action");
    await until(async () => (await kind()) !== "empty", 4000);
  } else {
    await page.evaluate(() => document.activeElement?.blur());
    await page.keyboard.press("j");
    await until(async () => (await heading()) !== shown || (await kind()) === "empty", 1500);
  }
}
check("the consent was answered", consented);
check("the question was answered", answered);
check("the diff was returned and the rework accepted", returned && accepted);
await page.keyboard.press("Escape");

check("the goal completes with one merged diff", !!(await until(async () => /Done, 1 diff merged/.test(await goalText(first)), 30000)), await goalText(first));
const branch = (await goalText(first)).match(/teaide\/g\d+/)?.[0];
const merged = branch ? repo("show", `${branch}:app/api/posts/route.ts`) : "";
check("the accepted diff is merged into the goal branch", /Retry-After/.test(merged) && /posts_unavailable/.test(merged), branch);
check("the main branch is untouched", !/posts_unavailable/.test(readFileSync(join(project, "app/api/posts/route.ts"), "utf8")));
check("the agent's branch has its commit", /Retry-After/.test(repo("log", "--all", "--format=%s")), repo("log", "--all", "--format=%s"));
const history = await tool("slack", "slack_read_channel", { channel_id: "C01" });
check(
  "the allowed Slack post reached the integration",
  history.kind === "tool.answered" && JSON.stringify(history.payload.result).includes("A fix that answers 503"),
  JSON.stringify(history).slice(0, 300),
);
check(
  "every agent of the goal ends",
  (await nodes(".node.agent")).filter((text) => /Done/.test(text)).length >= 4,
  JSON.stringify(await nodes(".node.agent")),
);

// Spans of the goal: one trace with the goal, its sessions, model turns, steps and calls.
const spans = await until(async () => {
  const file = join(project, ".teaide/telemetry/spans.jsonl");
  if (!existsSync(file)) return null;
  const all = readFileSync(file, "utf8")
    .split("\n")
    .filter(Boolean)
    .flatMap((line) => JSON.parse(line).resourceSpans.flatMap((r) => r.scopeSpans.flatMap((s) => s.spans)));
  const goal = all.find((span) => span.name === "agents.goal");
  if (!goal) return null;
  const names = new Set(all.filter((span) => span.traceId === goal.traceId).map((span) => span.name));
  return ["agents.session", "agents.step", "agents.call", "model.turn"].every((name) => names.has(name)) ? [...names] : null;
}, 15000);
check("agent sessions, steps, calls and model turns are spans in the goal's trace", !!spans, JSON.stringify(spans));

// Goal 2: deny the consent, then stop the goal while a question waits.
const second = await submit("Fix the posts API crash after the Prisma migration, once more");
check("a second goal starts", !!second && second !== first, String(second));
const asked = await until(async () => (await page.locator(".node.needs-you").count()) >= 2 ? true : null, 20000);
await page.click("#queue-action");
await page.waitForSelector("#queue");
let denied = false;
for (let i = 0; i < 12 && !denied; i++) {
  const now = await until(async () => {
    const value = await kind();
    return value === "empty" ? null : value;
  }, 3000);
  const shown = await heading();
  if (now === "consent") {
    await footer("Deny").click();
    denied = !!(await until(async () => (await heading()) !== shown, 8000));
  } else {
    await page.evaluate(() => document.activeElement?.blur());
    await page.keyboard.press("j");
    await until(async () => (await heading()) !== shown, 1500);
  }
}
check("Deny answers the consent card", !!asked && denied);
await page.keyboard.press("Escape");
await page.locator(`#g-${second} .goal-stop`).evaluate((button) => button.click());
await page.locator("#halt-confirm").click();
check("Stop ends the goal", !!(await until(async () => /Stopped/.test(await goalText(second)), 15000)), await goalText(second));
const stoppedAgents = await until(async () => {
  const texts = await page.evaluate(
    (goal) =>
      [...document.querySelectorAll(".node.agent")]
        .filter((node) => node.dataset.goal === goal)
        .map((node) => node.innerText),
    second,
  );
  return texts.some((text) => /Stopped by you/.test(text)) ? texts : null;
}, 10000);
check("a waiting agent shows it was stopped", !!stoppedAgents, JSON.stringify(await nodes(".node.agent")));
check("the stopped goal's pending items leave the queue", (await waiting()) === 0, String(await waiting()));

// Goal 3: a budget smaller than the planner's first turn.
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ budget: 5000 }));
const third = await submit("Fix the posts API crash after the Prisma migration on a budget");
check("a goal stops at its token budget", !!(await until(async () => /Stopped at the budget/.test(await goalText(third)), 15000)), await goalText(third));

await page.reload();
check("a reload folds the same board from the log", !!(await until(async () => /Done, 1 diff merged/.test(await goalText(first)) && /Stopped/.test(await goalText(second)), 15000)));
if (shots) await page.screenshot({ path: join(shots, "agents-after.png") });

check("no page errors", errors.length === 0, errors.join("; "));
check("no requests outside the core", foreign.length === 0, foreign.join(", "));

await browser.close();
child.kill();
const failed = results.filter((r) => !r.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
