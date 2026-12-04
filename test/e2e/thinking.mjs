// D52 on the replay provider: an agent's model turn streams its thinking into the session screen's Stage, in a Thinking
// section that is open while the turn runs and grows as the pieces arrive; once the turn is over it closes to one line,
// "Thought for N s", which opens again to the whole thinking. The journal keeps each turn's thinking and its time, and
// the tokens charged are the recorded usage, counted as reported. No tokens are spent.
// Usage: node thinking.mjs [build dir] [screenshots dir].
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

const thinking =
  "The person wants the posts API profiled. Before measuring anything I should find where the posts are read: " +
  "a grep for db.post under app/api will show the route and any helper it calls. Then one part can time GET /api/posts " +
  "and say what a cache would save, without touching the code.";
const project = mkdtempSync(join(tmpdir(), "teaide-thinking-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
mkdirSync(join(project, "app/api/posts"), { recursive: true });
writeFileSync(join(project, "app/api/posts/route.ts"), "import { db } from \"@/lib/db\";\n\nexport async function GET() {\n  return Response.json(await db.post.findMany());\n}\n");
writeFileSync(join(project, ".gitignore"), "widgets/\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
const script = JSON.parse(readFileSync(join(root, "demo/agents/taxonomy.json"), "utf8"));
const profiled = script.goals.find((goal) => goal.goal === "Profile the posts API");
profiled.planner[0] = { ...profiled.planner[0], thinking, wait: 6 };
writeFileSync(join(project, ".teaide/replay.json"), JSON.stringify(script));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: ".teaide/replay.json" }));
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
    await page.waitForTimeout(150);
  }
};
const shoot = async (name) => {
  if (shots) await page.screenshot({ path: join(shots, `thinking-${name}.png`) });
};
const live = () =>
  page.evaluate(() => {
    const found = document.querySelector('.wb-view[data-view="agent"] .w-thought[data-thought="live"]');
    return found ? { open: found.open, summary: found.querySelector("summary")?.innerText ?? "", text: found.querySelector(".w-thought-thinking")?.innerText ?? "" } : null;
  });

await page.goto(`${url}&workspace=classic-ide&layout=Code`);
check("the pack draws the workbench", await settled(() => document.querySelector(".wb-rail") && document.querySelector(".wb-composer-field"), null, 120000));
await page.locator(".wb-composer-field").click();
await page.keyboard.type("Profile the posts API");
await page.keyboard.press("Enter");

const first = await until(async () => {
  const seen = await live();
  return seen && seen.text.length > 0 ? seen : null;
}, 30000);
check("while the planner thinks, its turn shows an open Thinking section", first?.open === true && /^Thinking · \d+ s/.test(first?.summary ?? ""), JSON.stringify(first));
await shoot("live");
const lengths = [];
for (let sample = 0; sample < 12; sample++) {
  const seen = await live();
  if (seen) lengths.push(seen.text.length);
  await page.waitForTimeout(250);
}
const grew = lengths.filter((length, index) => index > 0 && length > lengths[index - 1]).length;
check(
  "the thinking streams in: it grows while the turn runs and never shrinks",
  grew >= 3 && lengths.every((length, index) => index === 0 || length >= lengths[index - 1]),
  JSON.stringify(lengths),
);
check("what streamed is the recorded thinking, in order", thinking.startsWith((await live())?.text ?? first.text), JSON.stringify(await live()));

// the planner's two turns are over and the part's thread shows now, so pick the planner to read its thread again
await until(() => logged("agent.thought").length >= 2, 30000);
await page.locator('.wb-view[data-view="agent"] .w-row-title', { hasText: "Plan the goal" }).first().click();
const closed = await until(
  () =>
    page.evaluate(() => {
      const done = document.querySelector('.wb-view[data-view="agent"] details.w-thought[data-thought="done"]');
      return done ? { open: done.open, summary: done.querySelector("summary")?.innerText ?? "" } : null;
    }),
  30000,
);
check("once the turn is over the section closes to how long it thought", closed?.open === false && /^Thought for \d+ s$/.test(closed?.summary ?? ""), JSON.stringify(closed));
await shoot("closed");
check(
  "the planner's thread keeps a line per turn: the thought one closed, the other with how long it took",
  await settled(
    () =>
      document.querySelector('.wb-view[data-view="agent"] details.w-thought[data-thought="done"]')?.open === false &&
      /^Answered in \d+ s$/.test(document.querySelector('.wb-view[data-view="agent"] p.w-thought[data-thought="done"]')?.innerText ?? ""),
    null,
    15000,
  ),
);
await page.locator('.wb-view[data-view="agent"] details.w-thought[data-thought="done"] > summary').first().click();
const reopened = await page.evaluate(() => {
  const done = document.querySelector('.wb-view[data-view="agent"] details.w-thought[data-thought="done"]');
  return { open: done?.open, text: done?.querySelector(".w-thought-thinking")?.innerText ?? "" };
});
check("it opens again to the whole thinking", reopened.open === true && reopened.text === thinking, JSON.stringify(reopened));
await page.waitForTimeout(1500);
check(
  "and stays open while the goal goes on",
  await page.evaluate(() => document.querySelector('.wb-view[data-view="agent"] details.w-thought[data-thought="done"]')?.open === true),
);
await shoot("reopened");

const thought = await until(() => logged("agent.thought").find((event) => event.payload.thinking === thinking), 10000);
check("the journal keeps the turn's thinking and how long it took", thought !== undefined && thought.payload.seconds >= 5, JSON.stringify(thought));
const tick = logged("budget.tick").find((event) => event.payload.agent === thought?.payload.agent);
check(
  "the turn is charged its recorded usage, counted as reported",
  tick?.payload.input_tokens === profiled.planner[0].input && tick?.payload.output_tokens === profiled.planner[0].output && tick?.payload.counted?.tag === "reported",
  JSON.stringify(tick),
);
check("no page errors", errors.length === 0, errors.join("\n"));

await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
