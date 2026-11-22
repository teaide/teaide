// A long run of the Step 1 demo (taxonomy, every demo widget, the taxonomy demo world): a browser on the Widgets page
// scrolls to another place every few seconds, so cards mount and unmount while the integrations refresh their data
// every 3 s; the core's memory (its physical footprint on macOS, which counts compressed pages, else its resident set) is
// sampled all along and must not keep growing after the warm-up.
// Usage: node soak.mjs [build dir]. SOAK_MINUTES (default 10), SOAK_WARMUP_MINUTES (default 2) and SOAK_SLOPE (default
// 2: the most MB per minute the core may grow after the warm-up, the least-squares slope of the samples, so a single
// garbage collection does not decide it) tune it; the curve is printed.
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
import { builtinOnly } from "./chrome.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, existsSync, readdirSync, writeFileSync, rmdirSync, symlinkSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const minutes = Number(process.env.SOAK_MINUTES ?? 10);
const warmup = Number(process.env.SOAK_WARMUP_MINUTES ?? 2);
const bound = Number(process.env.SOAK_SLOPE ?? 2);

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
const resident = () => {
  const rss = Number(execFileSync("ps", ["-o", "rss=", "-p", String(child.pid)], { encoding: "utf8" }).trim()) / 1024;
  if (process.platform !== "darwin") return { rss, footprint: rss };
  const found = /Footprint: ([\d.]+) (KB|MB|GB)/.exec(execFileSync("footprint", ["-p", String(child.pid)], { encoding: "utf8" }));
  return { rss, footprint: found === null ? rss : Number(found[1]) * { KB: 1 / 1024, MB: 1, GB: 1024 }[found[2]] };
};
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
await page.goto(builtinOnly(url), { waitUntil: "commit", timeout: 120000 });
await page.waitForFunction(() => [...document.querySelectorAll("cds-side-nav-link")].some((item) => /Widgets/.test(item.innerText)), null, { timeout: 120000 });
await page.evaluate(() => [...document.querySelectorAll("cds-side-nav-link")].find((item) => /Widgets/.test(item.innerText)).click());

const samples = [];
const began = Date.now();
let place = 0;
const sampled = () => {
  const sample = { minute: (Date.now() - began) / 60000, ...resident(), log: logged(), frames };
  console.log(`${sample.minute.toFixed(1).padStart(6)}   ${sample.footprint.toFixed(1).padStart(12)}   ${sample.rss.toFixed(1).padStart(7)}   ${String(sample.log).padStart(9)}   ${String(sample.frames).padStart(14)}`);
  samples.push(sample);
};
console.log("minute   footprint MB    RSS MB   log bytes   display frames");
while (Date.now() - began < minutes * 60000) {
  sampled();
  for (let tick = 0; tick < 3; tick++) {
    place = (place + 7) % 23;
    await page.evaluate((place) => {
      const scroller = document.querySelector("#screen");
      if (scroller !== null) scroller.scrollTop = (scroller.scrollHeight - scroller.clientHeight) * (place / 22);
    }, place);
    await page.waitForTimeout(5000);
  }
}
sampled();
await browser.close();

const settled = samples.find((sample) => sample.minute >= warmup) ?? samples[0];
const last = samples[samples.length - 1];
const peak = Math.max(...samples.map((sample) => sample.footprint));
console.log(`after the warm-up (${settled.minute.toFixed(1)} min) ${settled.footprint.toFixed(1)} MB, at the end ${last.footprint.toFixed(1)} MB, peak ${peak.toFixed(1)} MB (physical footprint, compressed pages included); the log grew ${last.log - settled.log} bytes meanwhile`);
const after = samples.filter((sample) => sample.minute >= warmup);
const mean = (values) => values.reduce((total, value) => total + value, 0) / values.length;
const meanMinute = mean(after.map((sample) => sample.minute));
const meanSize = mean(after.map((sample) => sample.footprint));
const slope =
  after.reduce((total, sample) => total + (sample.minute - meanMinute) * (sample.footprint - meanSize), 0) /
  after.reduce((total, sample) => total + (sample.minute - meanMinute) ** 2, 0);
const ok = after.length >= 3 && slope <= bound;
console.log(`${ok ? "ok  " : "FAIL"}  the core's memory grows at most ${bound} MB a minute after the warm-up — ${slope.toFixed(2)} MB a minute over ${after.length} samples`);
child.kill();
process.exit(ok ? 0 : 1);
