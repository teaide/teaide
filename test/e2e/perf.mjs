import { chromium } from "playwright-core";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, readdirSync, cpSync } from "node:fs";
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

const load = await measured(async () => {
  await page.goto(url);
  await page.waitForFunction(
    (n) => document.querySelectorAll("cds-side-nav-link").length >= 2 && window.performance.now() > 0 && n > 0,
    expected,
    { timeout: 30000 },
  );
  await page.waitForTimeout(1500);
});
check(`initial load with ${expected} widgets < 1000 ms of main-thread work`, load < 1000, `${load} ms`);

const idle = await measured(() => page.waitForTimeout(1000));
console.log(`idle main-thread work over 1 s: ${idle} ms`);
await cdp.send("Profiler.enable");
await cdp.send("Profiler.setSamplingInterval", { interval: 100 });
await cdp.send("Profiler.start");
const switching = await measured(async () => {
  await page.evaluate(() => [...document.querySelectorAll("cds-side-nav-link")].find((item) => /Widgets/.test(item.innerText)).click());
  await page.waitForTimeout(600);
});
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
check("no page errors", errors.length === 0, JSON.stringify(errors));
await browser.close();
stop(child);
process.exit(results.every((r) => r.ok) ? 0 : 1);
