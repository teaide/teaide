import { chromium } from "playwright-core";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, readdirSync, cpSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
console.log(`workspace: ${chrome.mode}`);

const project = mkdtempSync(join(tmpdir(), "teaide-perf-"));
cpSync(join(root, "demo/project"), project, { recursive: true });
mkdirSync(join(project, "widgets"), { recursive: true });
const demo = readdirSync(join(root, "demo/widgets")).filter((file) => file.endsWith(".elm"));
for (const file of demo) copyFileSync(join(root, "demo/widgets", file), join(project, "widgets", file.replace(/^\d+-/, "")));
copyFileSync(join(here, "widgets/Counter.elm"), join(project, "widgets/Counter.elm"));
const expected = demo.length + 1;

const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const waitTrees = async () => {
  for (let i = 0; i < 120; i++) {
    const response = await fetch(new URL("/", url)).catch(() => null);
    if (response) break;
    await new Promise((r) => setTimeout(r, 250));
  }
};
await waitTrees();
await new Promise((r) => setTimeout(r, 12000));

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
const cdp = await page.context().newCDPSession(page);
await cdp.send("Performance.enable");
const busy = async () => {
  const { metrics } = await cdp.send("Performance.getMetrics");
  return 1000 * metrics.find((metric) => metric.name === "TaskDuration").value;
};
const measured = async (action) => {
  const before = await busy();
  await action();
  return Math.round((await busy()) - before);
};

// The shell's chrome drawn: the side navigation's links, or the pack's rail and status bar.
const chromeDrawn = chrome.packed ? () => !!document.querySelector("#rail cds-side-nav-link") && !!document.querySelector(".wb-status-item") : () => document.querySelectorAll("cds-side-nav-link").length >= 2;
const load = await measured(async () => {
  await page.goto(chrome.address(url));
  await page.waitForFunction(chromeDrawn, null, { timeout: 30000 });
  await page.waitForTimeout(1500);
});
check(`initial load with ${expected} widgets < 1000 ms of main-thread work`, load < 1000, `${load} ms`);

const idle = await measured(() => page.waitForTimeout(1000));
console.log(`idle main-thread work over 1 s: ${idle} ms`);
await cdp.send("Profiler.enable");
await cdp.send("Profiler.setSamplingInterval", { interval: 100 });
await cdp.send("Profiler.start");
// Opening the Widgets page: its side navigation link, or the pick of the pack palette's "Show Widgets" (the palette
// opened and the command typed before the measure), which opens the gallery of cards as a document.
const showWidgets = chrome.packed
  ? async () => {
      await page.locator("#command-centre").click();
      await page.locator("#file-search input").fill(">Show Widgets");
      const option = page.locator("#finder [role=option]").filter({ has: page.locator(".palette-name", { hasText: /^\s*Show Widgets\s*$/ }) }).first();
      await option.waitFor({ timeout: 10000 });
      return () => option.click();
    }
  : async () => () => page.evaluate(() => [...document.querySelectorAll("cds-side-nav-link")].find((item) => /Widgets/.test(item.innerText)).click());
const pick = await showWidgets();
// PERF_TRACE=<file> keeps a Chrome trace of the switch (the timeline with JavaScript stacks), for chrome://tracing or
// the DevTools performance panel; the measure then includes the tracer's own cost.
if (process.env.PERF_TRACE) await cdp.send("Tracing.start", { categories: "devtools.timeline,disabled-by-default-devtools.timeline,disabled-by-default-devtools.timeline.stack,v8.execute,disabled-by-default-v8.cpu_profiler", transferMode: "ReturnAsStream" });
const switching = await measured(async () => {
  await pick();
  await page.waitForTimeout(600);
});
if (process.env.PERF_TRACE) {
  const traced = new Promise((r) => cdp.once("Tracing.tracingComplete", r));
  await cdp.send("Tracing.end");
  const { stream } = await traced;
  let raw = "";
  for (;;) {
    const { data, eof } = await cdp.send("IO.read", { handle: stream });
    raw += data;
    if (eof) break;
  }
  await cdp.send("IO.close", { handle: stream });
  writeFileSync(process.env.PERF_TRACE, raw);
  console.log(`the switch's trace: ${process.env.PERF_TRACE}`);
}
await page.locator("#w-Counter").scrollIntoViewIfNeeded();
await page.waitForSelector("#w-Counter cds-button", { timeout: 10000 });
const { profile } = await cdp.send("Profiler.stop");
if (process.env.PROFILE) {
  const self = new Map();
  const byId = new Map(profile.nodes.map((n) => [n.id, n]));
  const dt = (profile.endTime - profile.startTime) / profile.samples.length / 1000;
  for (const id of profile.samples) {
    const n = byId.get(id);
    const k = `${n.callFrame.functionName || "(anon)"} ${n.callFrame.url.split("/").pop()}:${n.callFrame.lineNumber}`;
    self.set(k, (self.get(k) ?? 0) + dt);
  }
  console.log([...self].filter(([k]) => !k.startsWith("(idle)") && !k.startsWith("(program)")).sort((a, b) => b[1] - a[1]).slice(0, 25).map(([k, v]) => `${v.toFixed(1)} ms  ${k}`).join("\n"));
}
check("switching to “Widgets” < 150 ms of main-thread work", switching < 150, `${switching} ms`);

await page.locator("#w-Counter").scrollIntoViewIfNeeded();
await page.waitForTimeout(500);
await cdp.send("Profiler.start");
const press = await measured(async () => {
  await page.evaluate(() => document.querySelector("#w-Counter cds-button").click());
  await page.waitForFunction(() => /count: 1/.test(document.querySelector("#w-Counter")?.innerText ?? ""), null, { timeout: 10000 }).catch(() => {});
});
{
  const { profile } = await cdp.send("Profiler.stop");
  if (process.env.PROFILE) {
    const self = new Map();
    const byId = new Map(profile.nodes.map((n) => [n.id, n]));
    const dt = (profile.endTime - profile.startTime) / profile.samples.length / 1000;
    for (const id of profile.samples) {
      const n = byId.get(id);
      const k = `${n.callFrame.functionName || "(anon)"} ${n.callFrame.url.split("/").pop()}:${n.callFrame.lineNumber}`;
      self.set(k, (self.get(k) ?? 0) + dt);
    }
    console.log([...self].filter(([k]) => !k.startsWith("(idle)") && !k.startsWith("(program)")).sort((a, b) => b[1] - a[1]).slice(0, 20).map(([k, v]) => `${v.toFixed(1)} ms  ${k}`).join("\n"));
  }
}
check("the pressed widget redraws", /count: 1/.test(await page.evaluate(() => document.querySelector("#w-Counter")?.innerText ?? "")));
check("one widget update (button press round-trip) < 50 ms of main-thread work", press < 50, `${press} ms`);

// the display channel's budgets (docs/os.md §4.6) with every demo widget mounted
const percentile = (values, at) => (values.length === 0 ? null : [...values].sort((a, b) => a - b)[Math.min(values.length - 1, Math.floor(values.length * at))]);
const frames = [];
page.on("websocket", (socket) => socket.on("framereceived", (frame) => String(frame.payload).includes('"kind":"display.frame"') && frames.push(Date.now())));
const logged = () => readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8");

{
  let live = "";
  for (let quiet = 0, tries = 0; quiet < 6 && tries < 120; tries++) {
    const now = await page.evaluate((counts) => [...document.querySelectorAll(counts)].map((tags) => tags.innerText).join(" "), chrome.packed ? '[data-status="widgets"]' : ".w-page-tags");
    quiet = now === live ? quiet + 1 : 0;
    live = now;
    await page.waitForTimeout(500);
  }
  console.log(`widgets before the reload: ${live.replace(/\s+/g, " ")}`);
  const started = Date.now();
  await page.reload({ waitUntil: "commit" });
  await page.waitForFunction(chrome.packed ? chromeDrawn : () => [...document.querySelectorAll("cds-side-nav-link")].some((item) => /Widgets/.test(item.innerText)), null, { timeout: 30000 });
  const chromeAt = Date.now() - started;
  if (!chrome.packed) await page.evaluate(() => [...document.querySelectorAll("cds-side-nav-link")].find((item) => /Widgets/.test(item.innerText)).click());
  const drawn = await page
    .waitForFunction(() => {
      const first = document.querySelector(".hosted .w-card-scroll x-lazy");
      return first !== null && first.querySelector(".cds--skeleton__placeholder, .cds--skeleton__text") === null && [...first.children].some((child) => child.tagName !== "X-SURFACE");
    }, null, { timeout: 30000 })
    .then(() => Date.now() - started, () => null);
  check("first render after a reload, the core settled: the shell's chrome < 1000 ms", chromeAt < 1000, `${chromeAt} ms`);
  check(`first render after a reload, the core settled: the first widget card's content < 1000 ms`, drawn !== null && drawn < 1000, drawn === null ? "not drawn" : `${drawn} ms`);
}

{
  await chrome.go(page, "Code");
  await page.mouse.move(5, 5);
  await page.keyboard.press("Escape");
  await page.keyboard.press(chrome.packed ? "Meta+p" : " ");
  await page.waitForSelector("#finder", { timeout: 5000 });
  await page.locator("#file-search input").fill("report.ml");
  await page.waitForFunction(() => /src\/report\.ml/.test(document.querySelector("#finder")?.innerText ?? ""), null, { timeout: 5000 });
  await page.locator("#file-search input").press("Enter");
  const active = chrome.packed ? ".wb-layer .code-editor:not([hidden])" : "#code .code-editor:not([hidden])";
  await page.waitForFunction((selector) => !!document.querySelector(`${selector} .cm-content`)?.cmTile, active, { timeout: 15000 });
  await page.evaluate((selector) => {
    const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
    view.dispatch({ selection: { anchor: view.state.doc.length } });
    view.focus();
  }, active);
  await page.keyboard.press("Enter");
  await cdp.send("Tracing.start", { categories: "devtools.timeline,disabled-by-default-devtools.timeline", transferMode: "ReturnAsStream" });
  await page.keyboard.type("(* a comment typed to time each keystroke from input to paint *)", { delay: 40 });
  const traced = new Promise((r) => cdp.once("Tracing.tracingComplete", r));
  await cdp.send("Tracing.end");
  const { stream } = await traced;
  let raw = "";
  for (;;) {
    const { data, eof } = await cdp.send("IO.read", { handle: stream });
    raw += data;
    if (eof) break;
  }
  await cdp.send("IO.close", { handle: stream });
  const events = JSON.parse(raw).traceEvents ?? JSON.parse(raw);
  const main = events.find((event) => event.name === "thread_name" && event.args?.name === "CrRendererMain" && events.some((other) => other.tid === event.tid && other.name === "EventDispatch"));
  const onMain = events.filter((event) => main && event.pid === main.pid && event.tid === main.tid && event.ph === "X").sort((a, b) => a.ts - b.ts);
  const keydowns = onMain.filter((event) => event.name === "EventDispatch" && event.args?.data?.type === "keydown");
  const latencies = keydowns
    .map((keydown, index) => {
      const next = keydowns[index + 1]?.ts ?? Infinity;
      const input = onMain.filter((event) => event.name === "EventDispatch" && event.ts >= keydown.ts && event.ts < next && ["input", "textInput", "keypress", "beforeinput"].includes(event.args?.data?.type)).at(-1) ?? keydown;
      const paint = onMain.find((event) => (event.name === "Paint" || event.name === "PaintImage" || event.name === "Commit") && event.ts >= input.ts + input.dur);
      if (paint === undefined) return null;
      const end = paint.ts + paint.dur;
      const busy = onMain.filter((event) => event.name === "RunTask" && event.ts < end && event.ts + event.dur > keydown.ts).reduce((total, event) => total + Math.min(end, event.ts + event.dur) - Math.max(keydown.ts, event.ts), 0);
      return { wall: (end - keydown.ts) / 1000, busy: busy / 1000 };
    })
    .filter((value) => value !== null);
  const wall = latencies.map((latency) => latency.wall);
  const busy = latencies.map((latency) => latency.busy);
  console.log(`keystrokes traced: ${latencies.length}, main-thread work p95 ${percentile(busy, 0.95)?.toFixed(2)} ms, max ${Math.max(...busy).toFixed(2)} ms; input to paint p50 ${percentile(wall, 0.5)?.toFixed(2)} ms, p95 ${percentile(wall, 0.95)?.toFixed(2)} ms`);
  const p95 = percentile(wall, 0.95);
  check(`keystroke to paint in the editor with ${expected} widgets, input to painted frame (p95) < 16 ms`, p95 !== null && p95 < 16, p95 === null ? "not measured" : `${p95.toFixed(1)} ms`);
}

{
  await chrome.go(page, "Widgets");
  await page.waitForTimeout(1500);
  const before = logged();
  const counted = frames.length;
  await page.waitForTimeout(Number(process.env.PERF_LOG_SECONDS ?? 60) * 1000);
  const grown = logged().slice(before.length);
  const rendering = grown.split("\n").filter((line) => /"kind":"widget\.(tree|patch)"/.test(line) || line.includes('"display.frame"')).join("\n");
  console.log(`over ${process.env.PERF_LOG_SECONDS ?? 60} s on the Widgets page: ${frames.length - counted} display frames, the log grew ${grown.length} bytes (${grown.split("\n").filter(Boolean).map((line) => JSON.parse(line).kind).join(", ") || "nothing"})`);
  check("rendering in the log: 0 bytes while widgets refresh", rendering.length === 0, `${rendering.length} bytes`);
  const shown = await page.evaluate(() => document.querySelectorAll("x-surface").length);
  const hiddenDom = await page.evaluate(() => document.querySelectorAll(".hosted x-lazy .w-unseen").length);
  console.log(`surfaces on screen: ${shown}; cards held as skeletons with no widget DOM: ${hiddenDom}`);
}

check("no page errors", errors.length === 0, JSON.stringify(errors));
await browser.close();
stop(child);
process.exit(results.every((r) => r.ok) ? 0 : 1);
