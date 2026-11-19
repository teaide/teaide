import { chromium } from "playwright-core";
import { spawn } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const build = resolve(process.argv[2] ?? "../../_build/default");
const www = join(build, "shell/www");
const project = mkdtempSync(join(tmpdir(), "teaide-e2e-"));
const results = [];
const check = (name, ok, detail = "") => results.push({ name, ok, detail });

const launch = (exe, args) => {
  const child = spawn(exe, args, { stdio: ["ignore", "pipe", "inherit"] });
  process.on("exit", () => child.kill());
  const lines = createInterface({ input: child.stdout });
  const url = new Promise((r) => lines.once("line", r));
  const done = new Promise((r) => lines.on("line", (line) => line === "script done" && r()));
  return { child, url, done };
};

const snapshot = (page) =>
  page.evaluate(() =>
    [...document.querySelectorAll(".node")].map((node) => node.innerText.replace(/\s+/g, " ").trim()),
  );

process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
const errors = [];
const foreign = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));

const live = launch(join(build, "test/live/live.exe"), [project, www]);
const liveUrl = await live.url;
const origin = new URL(liveUrl).origin;
page.on("request", (r) => !r.url().startsWith(origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
await page.goto(liveUrl);
await page.waitForSelector(".node.goal", { timeout: 10000 });
check("goal node appears as soon as goal.created is logged", true);
await page.waitForFunction(() => document.querySelectorAll(".node.agent").length >= 1, null, { timeout: 5000 });
const early = await page.evaluate(() => (document.querySelector(".node.agent .cds--tag")?.className.match(/cds--tag--(gray|blue|green|red|magenta)/) ?? ["", ""])[1]);
check("first agent shows a live status", /^(gray|blue)$/.test(early), early);
await live.done;
await page.waitForTimeout(300);
const finished = await snapshot(page);
check("three agents on the canvas", finished.length === 4, JSON.stringify(finished));
const states = await page.evaluate(() => [...document.querySelectorAll(".node.agent .cds--tag")].map((b) => (b.className.match(/cds--tag--(gray|blue|green|red|magenta)/) ?? ["", ""])[1]));
check(
  "statuses settle: plan done, code done, tests failed",
  states.filter((v) => v === "green").length === 2 && states.filter((v) => v === "red").length === 1,
  JSON.stringify(states),
);
check("status is never colour alone: icon and word present", finished.slice(1).every((t) => /(Done|Failed|Running|Queued|Needs you)/.test(t)), JSON.stringify(finished));
check("every status tag carries a Carbon icon", await page.evaluate(() => [...document.querySelectorAll(".node.agent .cds--tag")].every((tag) => !!tag.querySelector(".cds--tag__custom-icon x-icon svg"))));
const tokens = await page.getAttribute("#tokens", "aria-label");
check("budget indicator sums budget.tick", tokens.includes("4220"), tokens);

await page.reload();
await page.waitForSelector(".node.goal");
await page.waitForTimeout(300);
check("reload restores the same canvas from the log", JSON.stringify(await snapshot(page)) === JSON.stringify(finished));

live.child.kill();
await page.waitForSelector('#connection[aria-label="Connection to the core lost"]', { timeout: 5000 });
check("lost core is shown with sign and word", (await page.evaluate(() => document.querySelector("#connection x-icon")?.glyph)) === "warning--alt/20");

const core = launch(join(build, "core/bin/main.exe"), [project, "--shell", www]);
const coreUrl = await core.url;
const page2 = await browser.newPage({ viewport: { width: 1440, height: 900 } });
page2.on("pageerror", (e) => errors.push(String(e)));
await page2.goto(coreUrl.replace(/^TeaIDE: /, ""));
await page2.waitForSelector(".node.goal");
await page2.waitForTimeout(300);
check("restarted core restores the canvas from .teaide/log", JSON.stringify(await snapshot(page2)) === JSON.stringify(finished));

await page2.fill("#command-line input", "add a JSON export");
await page2.press("#command-line input", "Enter");
await page2.waitForSelector(".notice", { timeout: 3000 });
const notice = await page2.getAttribute(".notice", "subtitle");
check("input.submit reaches the core and gets an honest answer: a goal needs a model", notice.includes(".teaide/model.json"), notice);
check("command line clears after submit", (await page2.inputValue("#command-line input")) === "");

const bad = await page2.evaluate(async (port) => {
  const ws = new WebSocket(`ws://127.0.0.1:${port}/ws?token=wrong`);
  return await new Promise((r) => { ws.onopen = () => r("open"); ws.onerror = () => r("refused"); });
}, new URL(coreUrl.replace(/^TeaIDE: /, "")).port);
check("socket with a wrong token is refused", bad === "refused", bad);

check("no requests outside the core origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.filter((e) => !e.includes("WebSocket")).length === 0, JSON.stringify(errors));

core.child.kill();
await browser.close();
for (const r of results) console.log(`${r.ok ? "ok  " : "FAIL"}  ${r.name}${r.ok || !r.detail ? "" : " — " + r.detail}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
