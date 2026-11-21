// A long run of the Step 1 demo (taxonomy, every demo widget, the taxonomy demo world): a browser on the Widgets page
// scrolls to another place every few seconds, so cards mount and unmount while the integrations refresh their data
// every 3 s; the core's resident memory is sampled all along and must not keep growing after the warm-up.
// Usage: node soak.mjs [build dir]. SOAK_MINUTES (default 10), SOAK_WARMUP_MINUTES (default 2) and SOAK_BOUND_MB
// (default 64: the most the core may grow from the end of the warm-up to the end) tune it; the curve is printed.
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, existsSync, readdirSync, writeFileSync, rmdirSync, symlinkSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const minutes = Number(process.env.SOAK_MINUTES ?? 10);
const warmup = Number(process.env.SOAK_WARMUP_MINUTES ?? 2);
const bound = Number(process.env.SOAK_BOUND_MB ?? 64);

const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}
const modules = join(tmpdir(), "teaide-taxonomy-modules");
if (!existsSync(join(modules, "node_modules/typescript/package.json"))) {
  console.log("installing the taxonomy dependencies once into " + modules);
  mkdirSync(modules, { recursive: true });
  copyFileSync(join(source, "package.json"), join(modules, "package.json"));
  execFileSync("npm", ["install", "--no-audit", "--no-fund", "--ignore-scripts", "--legacy-peer-deps"], { cwd: modules, stdio: "ignore" });
}
const project = mkdtempSync(join(tmpdir(), "teaide-soak-"));
rmdirSync(project);
execFileSync("git", ["clone", "-q", source, project]);
symlinkSync(join(modules, "node_modules"), join(project, "node_modules"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\nnode_modules\n", { flag: "a" });
mkdirSync(join(project, "widgets"));
for (const file of readdirSync(join(root, "demo/widgets")).filter((file) => file.endsWith(".elm"))) copyFileSync(join(root, "demo/widgets", file), join(project, "widgets", file.replace(/^\d+-/, "")));
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy" },
});
process.on("exit", () => child.kill());
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const resident = () => Number(execFileSync("ps", ["-o", "rss=", "-p", String(child.pid)], { encoding: "utf8" }).trim()) / 1024;
const logged = () => {
  try {
    return statSync(join(project, ".teaide/log/events.jsonl")).size;
  } catch {
    return 0;
  }
};

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
let frames = 0;
page.on("websocket", (socket) => socket.on("framereceived", (frame) => String(frame.payload).includes('"kind":"display.frame"') && (frames += 1)));
await page.goto(url, { waitUntil: "commit", timeout: 120000 });
await page.waitForFunction(() => [...document.querySelectorAll("cds-side-nav-link")].some((item) => /Widgets/.test(item.innerText)), null, { timeout: 120000 });
await page.evaluate(() => [...document.querySelectorAll("cds-side-nav-link")].find((item) => /Widgets/.test(item.innerText)).click());

const samples = [];
const began = Date.now();
let place = 0;
while (Date.now() - began < minutes * 60000) {
  samples.push({ minute: (Date.now() - began) / 60000, rss: resident(), log: logged(), frames });
  for (let tick = 0; tick < 3; tick++) {
    place = (place + 7) % 23;
    await page.evaluate((place) => {
      const scroller = document.querySelector("#screen");
      if (scroller !== null) scroller.scrollTop = (scroller.scrollHeight - scroller.clientHeight) * (place / 22);
    }, place);
    await page.waitForTimeout(5000);
  }
}
samples.push({ minute: (Date.now() - began) / 60000, rss: resident(), log: logged(), frames });
await browser.close();

console.log("minute   core RSS MB   log bytes   display frames");
for (const sample of samples) console.log(`${sample.minute.toFixed(1).padStart(6)}   ${sample.rss.toFixed(1).padStart(11)}   ${String(sample.log).padStart(9)}   ${String(sample.frames).padStart(14)}`);
const settled = samples.find((sample) => sample.minute >= warmup) ?? samples[0];
const last = samples[samples.length - 1];
const peak = Math.max(...samples.map((sample) => sample.rss));
console.log(`after the warm-up (${settled.minute.toFixed(1)} min) ${settled.rss.toFixed(1)} MB, at the end ${last.rss.toFixed(1)} MB, peak ${peak.toFixed(1)} MB; the log grew ${last.log - settled.log} bytes meanwhile`);
const ok = last.rss - settled.rss <= bound;
console.log(`${ok ? "ok  " : "FAIL"}  the core's memory grows at most ${bound} MB over ${minutes - warmup} minutes after the warm-up — ${(last.rss - settled.rss).toFixed(1)} MB`);
child.kill();
process.exit(ok ? 0 : 1);
