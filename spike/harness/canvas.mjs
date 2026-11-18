import { chromium } from "playwright-core";
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";

const page_url = pathToFileURL(resolve(process.argv[2] ?? "../canvas/index.html")).href;
const headless = process.env.HEADED ? false : true;

const browser = await chromium.launch({ channel: "chrome", headless });
const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2 });
const page = await context.newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
await page.goto(page_url);
await page.waitForSelector(".node");
const cdp = await context.newCDPSession(page);
await cdp.send("Performance.enable");

await page.evaluate(() => {
  window.__frames = [];
  const loop = (t) => { window.__frames.push(t); requestAnimationFrame(loop); };
  requestAnimationFrame(loop);
});

const metrics = async () => {
  const { metrics } = await cdp.send("Performance.getMetrics");
  return Object.fromEntries(metrics.map((m) => [m.name, m.value]));
};

const quantile = (xs, q) => {
  const s = [...xs].sort((a, b) => a - b);
  return s[Math.min(s.length - 1, Math.floor(q * s.length))];
};

const measure = async (name, action) => {
  await page.evaluate(() => { window.__frames = []; });
  const before = await metrics();
  await action();
  const after = await metrics();
  const frames = await page.evaluate(() => window.__frames);
  const deltas = frames.slice(1).map((t, i) => t - frames[i]);
  const ms = (k) => (after[k] - before[k]) * 1000;
  const n = Math.max(1, deltas.length);
  return {
    scenario: name,
    frames: deltas.length,
    "interval p50": quantile(deltas, 0.5).toFixed(1),
    "interval p95": quantile(deltas, 0.95).toFixed(1),
    "interval max": Math.max(...deltas).toFixed(1),
    "frames >20ms": deltas.filter((d) => d > 20).length,
    "main thread / frame": (ms("TaskDuration") / n).toFixed(2),
    "script / frame": (ms("ScriptDuration") / n).toFixed(2),
    "style+layout / frame": ((ms("RecalcStyleDuration") + ms("LayoutDuration")) / n).toFixed(2),
  };
};

const paced = async (steps, act) => {
  for (let i = 0; i < steps; i++) {
    await act(i);
    await page.waitForTimeout(16);
  }
};

const results = [];
results.push(await measure("idle + status ticks (5 s)", () => page.waitForTimeout(5000)));
results.push(await measure("drag pan (300 moves)", async () => {
  await page.mouse.move(700, 450);
  await page.mouse.down();
  await paced(300, (i) => page.mouse.move(700 - i * 2, 450 - Math.sin(i / 20) * 150));
  await page.mouse.up();
}));
results.push(await measure("trackpad pan (300 wheels)", () =>
  paced(300, (i) => page.mouse.wheel(i % 60 < 30 ? 6 : -6, 4))));
results.push(await measure("pinch zoom (200 ctrl+wheels)", async () => {
  await page.mouse.move(720, 450);
  await page.keyboard.down("Control");
  await paced(200, (i) => page.mouse.wheel(0, i < 100 ? 3 : -3));
  await page.keyboard.up("Control");
}));

const state = await page.evaluate(() => ({
  nodes: document.querySelectorAll(".node").length,
  lines: document.querySelectorAll(".edges line").length,
  running: document.querySelectorAll(".node.running").length,
  transform: document.querySelector(".world").style.transform,
}));

console.log(JSON.stringify({ state, errors }, null, 1));
console.table(results);
await browser.close();
