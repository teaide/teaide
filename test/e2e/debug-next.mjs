import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import { builtinOnly } from "./chrome.mjs";
import { existsSync, mkdirSync, cpSync, rmSync, appendFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const project = process.argv[3] ?? join(tmpdir(), "teaide-taxonomy-debug");
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  if (!ok) console.log(`FAIL  ${name}${detail ? " — " + detail : ""}`);
};

if (!existsSync(join(project, "node_modules/.bin/next"))) {
  const source = join(root, "demo/projects/taxonomy");
  if (!existsSync(join(source, "package.json"))) {
    console.log("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
    process.exit(1);
  }
  console.log(`preparing ${project}: clone, mocks, npm install (about 700 MB, a few minutes)`);
  rmSync(project, { recursive: true, force: true });
  execFileSync("git", ["clone", "-q", source, project]);
  appendFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\npackage-lock.json\nprisma/dev.db\nprisma/dev.db-journal\nsrc/\n");
  execFileSync("git", ["-C", project, "apply", join(root, "demo/projects/taxonomy-mocks/taxonomy.patch")]);
  cpSync(join(root, "demo/projects/taxonomy-mocks/files"), project, { recursive: true });
  execFileSync("npm", ["install", "--no-audit", "--no-fund", "--ignore-scripts", "--legacy-peer-deps"], { cwd: project, stdio: "ignore" });
  execFileSync(join(project, "node_modules/.bin/prisma"), ["db", "push"], { cwd: project, stdio: "ignore" });
  execFileSync(join(project, "node_modules/.bin/prisma"), ["db", "seed"], { cwd: project, stdio: "ignore" });
}
const spawned = () =>
  execFileSync("ps", ["-axo", "pid=,command="])
    .toString()
    .split("\n")
    .filter((line) => /dapDebugServer|next dev|next-router-worker|next-render-worker/.test(line));
const before = new Set(spawned().map((line) => line.trim().split(" ")[0]));
mkdirSync(join(project, "widgets"), { recursive: true });
const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
await page.goto(builtinOnly(url));

const until = async (probe, timeout = 15000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe();
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(500);
  }
};
const answer = (name, args = {}) =>
  page.evaluate(
    async ({ name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `next-${Math.random().toString(16).slice(2)}`;
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused") && frame.reply.payload.call === call)
            answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration: "debug", tool: name, arguments: args } }));
      const answer = await reply;
      socket.close();
      return answer.kind === "tool.answered" ? answer.payload.result : { refused: answer.payload };
    },
    { name, args },
  );

await until(async () => !(await answer("debug_state")).refused, 60000);
check("a breakpoint goes into the API route", (await answer("debug_set_breakpoints", { path: "app/api/posts/route.ts", lines: [16] })).breakpoints?.[0]?.line === 16);
const launched = await until(async () => {
  const reply = await answer("debug_launch", { command: "npm run dev", language: "node", name: "npm: dev" });
  return JSON.stringify(reply.refused ?? "").includes("adapter_installing") ? null : reply;
}, 240000);
check("npm run dev starts under js-debug", ["running", "starting"].includes(launched?.state), JSON.stringify(launched));
const site = await until(async () => (await answer("debug_output", { tail: 100 })).lines?.map((line) => /url: (http:\/\/\S+)/.exec(line.text)?.[1]).find(Boolean), 120000);
check("next dev announces its address in the debug console", !!site);
const request = fetch(`${site}/api/posts`).then((response) => response.status, (error) => String(error));
const stopped = await until(async () => {
  const state = await answer("debug_state");
  return state.state === "stopped" ? state : null;
}, 120000);
check(
  "GET /api/posts stops at the breakpoint in app/api/posts/route.ts",
  stopped?.path === "app/api/posts/route.ts" && stopped.line === 16 && stopped.frames?.[0]?.name === "GET",
  JSON.stringify(stopped)?.slice(0, 600),
);
check("the paused route evaluates its imports", (await answer("debug_evaluate", { expression: "typeof authOptions" })).result === "'object'");
const stepped = await answer("debug_step_over");
check("step over moves to the session check", stepped.line === 18 && stepped.path === "app/api/posts/route.ts", JSON.stringify(stepped).slice(0, 300));
await answer("debug_set_breakpoints", { path: "app/api/posts/route.ts", lines: [] });
await answer("debug_continue");
check("the request completes after continue (403 without a session)", (await request) === 403);
check("debug_stop ends the session", (await answer("debug_stop")).state === "ended");
await browser.close();
stop(child);
await new Promise((r) => setTimeout(r, 4000));
const left = spawned().filter((line) => !before.has(line.trim().split(" ")[0]));
check("no next dev process outlives the session", left.length === 0, JSON.stringify(left));
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
