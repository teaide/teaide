// The hung-agent watchdog on the replay provider: a planner whose model call never returns is marked "Not responding"
// after the project's patience (3 s here), the agent pane says why inline in the goal's turn card with Retry the turn
// and Stop, Retry asks the model anew, and Stop ends it; every transition is journaled. No tokens are spent.
// Usage: node watchdog.mjs [build dir] [screenshots dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync } from "node:fs";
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

const project = mkdtempSync(join(tmpdir(), "teaide-watchdog-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# A project\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(
  join(project, ".teaide/replay.json"),
  JSON.stringify({ goals: [{ goal: "lost model call", planner: [{ reply: "never", wait: "never" }] }] }),
);
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: ".teaide/replay.json" }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ unresponsive_minutes: 0.05 }));
const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const logged = (kind) => events().filter((event) => event.kind === kind);

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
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
  await page.screenshot({ path: join(shots, `watchdog-${name}.png`), ...(box ? { clip: box } : {}) });
};
const asked = () =>
  existsSync(join(project, ".teaide/replay/received.jsonl"))
    ? readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line).cue)
    : [];

await page.goto(`${url}&workspace=classic-ide&layout=Code`);
check("the pack draws the workbench", await settled(() => document.querySelector(".wb-rail") && document.querySelector(".wb-composer-field"), null, 120000));
await page.locator(".wb-composer-field").click();
await page.keyboard.type("Plan around a lost model call");
await page.keyboard.press("Enter");

const spawned = await until(() => logged("agent.spawned")[0], 15000);
const agent = spawned?.payload.agent;
check("the goal's planner starts", !!agent, JSON.stringify(logged("agent.spawned")));
const quiet = await until(() => logged("agent.unresponsive").find((event) => event.payload.agent === agent), 20000);
check("after its patience the silent agent is journaled as not responding, waiting on the model", quiet?.payload.waiting?.tag === "awaiting_model", JSON.stringify(quiet));
const card = '.wb-view[data-view="agent"]';
check(
  "the turn card says it is not responding and why",
  await settled(() => /is not responding/.test(document.querySelector('.wb-view[data-view="agent"]')?.innerText ?? "") && /It asked the model and no reply came\./.test(document.querySelector('.wb-view[data-view="agent"]')?.innerText ?? ""), null, 15000),
  await pane(),
);
check("its row reads Not responding", /Not responding/.test(await pane()), await pane());
const retry = page.locator(`${card} .wb-ruling[data-ruling="Retry the turn"]`);
check("the card offers Retry the turn and Stop", (await retry.count()) === 1 && (await page.locator(`${card} .wb-ruling[data-ruling="Stop agent"]`).count()) >= 1, await pane());
await shoot("quiet", '.wb-pane[data-pane="right"]');

const before = asked().filter((cue) => cue.startsWith("planner:")).length;
await retry.click();
const retried = await until(() => logged("agent.retried").find((event) => event.payload.agent === agent), 10000);
check("Retry is journaled", !!retried, JSON.stringify(logged("agent.retried")));
const back = await until(() => logged("agent.responding").find((event) => event.payload.agent === agent && event.seq > quiet.seq), 10000);
check("the agent comes back and that is journaled too", !!back, JSON.stringify(logged("agent.responding")));
check("the call it waited on is asked of the model anew", !!(await until(() => asked().filter((cue) => cue.startsWith("planner:")).length === before + 1, 10000)), JSON.stringify(asked()));
check("the card no longer says it is not responding", await settled(() => !/is not responding/.test(document.querySelector('.wb-view[data-view="agent"]')?.innerText ?? ""), null, 5000), await pane());
const again = await until(() => logged("agent.unresponsive").find((event) => event.payload.agent === agent && event.seq > retried.seq), 20000);
check("still silent, it is reported again, once", !!again && logged("agent.unresponsive").filter((event) => event.payload.agent === agent).length === 2, JSON.stringify(logged("agent.unresponsive")));
await settled(() => /is not responding/.test(document.querySelector('.wb-view[data-view="agent"]')?.innerText ?? ""), null, 10000);
await page.locator(`${card} .wb-ruling[data-ruling="Stop agent"]`).first().click();
check("Stop asks first", await settled(() => !!document.querySelector("#halt-confirm"), null, 5000));
await page.locator("#halt-confirm").click();
const stopped = await until(() => logged("agent.stopped").find((event) => event.payload.agent === agent), 10000);
check("and stops the agent as the person's", stopped?.payload.cause?.tag === "person_stopped", JSON.stringify(stopped));
check("the goal ends", !!(await until(() => logged("goal.ended").find((event) => event.payload.goal === spawned.payload.goal), 10000)));
check("a stopped agent is not reported again", await page.waitForTimeout(4000).then(() => logged("agent.unresponsive").filter((event) => event.payload.agent === agent).length === 2));
const order = events()
  .filter((event) => ["agent.unresponsive", "agent.responding", "agent.retried", "agent.stopped"].includes(event.kind) && event.payload.agent === agent)
  .map((event) => event.kind);
check(
  "the journal tells the whole story in order",
  JSON.stringify(order) === JSON.stringify(["agent.unresponsive", "agent.retried", "agent.responding", "agent.unresponsive", "agent.stopped"]),
  JSON.stringify(order),
);
check("no page errors", errors.length === 0, errors.join("\n"));

await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
