// The shell's Waited (shell/src/Waited.elm) under fast-check in headless Chrome (test/e2e/waited/Timed.elm): a chat on
// a computer whose clock is minutes ahead or behind, with steps of any length looked at once a second, or later when the
// browser holds the page's timers. The seconds shown never stand still while a step runs, and from the second step on
// they are the true ones whatever the clocks say.
// Usage: node waited.mjs. Needs $DARTEA.
import "./lifetime.mjs";
import fc from "fast-check";
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const runs = 300 * Math.max(1, Number(process.env.PBT_COUNT ?? 1));
const seed = Number(process.env.PBT_SEED ?? Date.now() % 2 ** 31);
console.log(`PBT_SEED=${seed}`);

const out = join(mkdtempSync(join(tmpdir(), "teaide-waited-")), "timed.js");
execFileSync(process.env.DARTEA ?? join(homedir(), "Home/dartea/_build/default/bin/main.exe"), ["make", "Timed.elm", `--output=${out}`], { cwd: join(here, "waited"), stdio: ["ignore", "ignore", "inherit"] });

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
await page.setContent('<!doctype html><div id="main"></div>');
await page.addScriptTag({ content: readFileSync(out, "utf8") });
await page.evaluate(() => {
  window.app = Dartea.Timed.init({ node: document.getElementById("main"), flags: null });
  window.app.ports.told.subscribe((said) => (window.said = said));
  window.played = (steps) =>
    new Promise((done) => {
      window.said = null;
      window.app.ports.runs.send(steps);
      const wait = () => (window.said === null ? requestAnimationFrame(wait) : done(window.said));
      wait();
    });
});

const start = 1_800_000_000;
const run = fc.record({
  ahead: fc.integer({ min: -600, max: 600 }),
  steps: fc.array(fc.array(fc.integer({ min: 100, max: 90_000 }), { minLength: 1, maxLength: 6 }), { minLength: 1, maxLength: 5 }),
});
const looks = ({ ahead, steps }) => {
  let at = start * 1000;
  return steps.flatMap((gaps, step) => {
    const began = at;
    return gaps.map((gap, look) => {
      at += look === 0 ? Math.min(gap, 1000) : gap;
      return { step, look, true_: (at - began) / 1000, chat: "a", since: began / 1000 + ahead, now: at / 1000 };
    });
  });
};
let failed = 0;
const holds = async (name, property) => {
  try {
    await fc.assert(fc.asyncProperty(run, async (made) => {
      const seen = looks(made);
      return property(made, seen, await page.evaluate((seen) => window.played(seen), seen));
    }), { numRuns: runs, seed });
    console.log(`ok    ${name}`);
  } catch (error) {
    failed += 1;
    console.log(`FAIL  ${name}: ${String(error.message ?? error).split("\n").slice(0, 6).join(" ")}`);
  }
};
await holds("the seconds go on as long as the step does", (_, seen, shown) =>
  seen.every((look, at) => look.look === 0 || Math.abs(shown[at] - shown[at - 1] - (look.now - seen[at - 1].now)) <= 1));
await holds("from the second step on they are true whatever the clocks say", (_, seen, shown) =>
  seen.every((look, at) => look.step === 0 || Math.abs(shown[at] - look.true_) <= 2));
await holds("the first step's are true when the clocks agree, and never below zero", (made, seen, shown) =>
  shown.every((seconds) => seconds >= 0) && (made.ahead !== 0 || seen.every((look, at) => look.step > 0 || Math.abs(shown[at] - look.true_) <= 1)));
if (errors.length) console.log(errors.join("\n"));
await browser.close();
process.exit(failed || errors.length ? 1 : 0);
