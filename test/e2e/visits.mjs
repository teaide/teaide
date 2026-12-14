// The shell's Visits (shell/src/Visits.elm, an app's Back and Forward) under fast-check in headless Chrome
// (test/e2e/visits/Walked.elm): random runs of arrivals at numbered places and steps back and forward. Whatever the
// run, Visits behaves as a browser's history does: as a plain model says, a step back and then forward returns to the
// place it left, a new place forgets the way forward, arriving where it already is changes nothing, and at most 50
// places wait behind.
// Usage: node visits.mjs. Needs $DARTEA.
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

const out = join(mkdtempSync(join(tmpdir(), "teaide-visits-")), "walked.js");
execFileSync(process.env.DARTEA ?? join(homedir(), "Home/dartea/_build/default/bin/main.exe"), ["make", "Walked.elm", `--output=${out}`], { cwd: join(here, "visits"), stdio: ["ignore", "ignore", "inherit"] });

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
await page.setContent('<!doctype html><div id="main"></div>');
await page.addScriptTag({ content: readFileSync(out, "utf8") });
await page.evaluate(() => {
  window.app = Dartea.Walked.init({ node: document.getElementById("main"), flags: null });
  window.app.ports.told.subscribe((said) => (window.said = said));
  window.played = (steps) =>
    new Promise((done) => {
      window.said = null;
      window.app.ports.runs.send(steps);
      const wait = () => (window.said === null ? requestAnimationFrame(wait) : done(window.said));
      wait();
    });
});

const place = fc.integer({ min: 0, max: 7 });
const step = fc.oneof(
  { weight: 4, arbitrary: fc.record({ kind: fc.constant("arrive"), left: fc.option(place, { nil: null }), came: place }) },
  { weight: 2, arbitrary: fc.record({ kind: fc.constant("back"), now: place }) },
  { weight: 2, arbitrary: fc.record({ kind: fc.constant("forward"), now: place }) },
);
const run = fc.array(step, { maxLength: 80 });

const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const holds = async (name, arbitrary, property) => {
  try {
    await fc.assert(fc.asyncProperty(arbitrary, async (steps) => property(steps, await page.evaluate((steps) => window.played(steps), steps))), { numRuns: runs, seed });
    check(name, true);
  } catch (error) {
    check(name, false, String(error.message ?? error).split("\n").slice(0, 6).join(" "));
  }
};

await holds("Back and Forward go where a browser's history would, step by step, as a plain model says", run, (steps, said) => {
  let at = null;
  let earlier = [];
  let later = [];
  return steps.every((each, index) => {
    let went = null;
    if (each.kind === "arrive") {
      if (at === null) {
        earlier = each.left === null || each.left === each.came ? [] : [each.left];
        later = [];
      } else if (at !== each.came) {
        earlier = [each.left ?? at, ...earlier].slice(0, 50);
        later = [];
      }
      at = each.came;
    } else if (each.kind === "back" && at !== null && earlier.length > 0) {
      went = earlier[0];
      later = [each.now, ...later];
      earlier = earlier.slice(1);
      at = went;
    } else if (each.kind === "forward" && at !== null && later.length > 0) {
      went = later[0];
      earlier = [each.now, ...earlier];
      later = later.slice(1);
      at = went;
    }
    const expected = { earlier: earlier[0] ?? null, later: later[0] ?? null, went };
    return JSON.stringify(said[index]) === JSON.stringify(expected);
  });
});
await holds(
  "a step back and then forward returns to the place it left, and Back is offered again",
  run.map((steps) => [...steps, { kind: "arrive", left: null, came: 8 }, { kind: "arrive", left: null, came: 9 }, { kind: "back", now: 9 }, { kind: "forward", now: 8 }]),
  (steps, said) => {
    const [, , stepped, returned] = said.slice(-4);
    return stepped.went === 8 && stepped.later === 9 && returned.went === 9 && returned.earlier === 8 && returned.later === null;
  },
);
await holds(
  "arriving at a new place forgets the way forward",
  run.map((steps) => [...steps, { kind: "arrive", left: null, came: 8 }, { kind: "arrive", left: null, came: 9 }, { kind: "back", now: 9 }, { kind: "arrive", left: null, came: 10 }]),
  (steps, said) => said[said.length - 1].later === null && said[said.length - 1].earlier === 8,
);
await holds(
  "at most 50 places wait behind: Back walks 50 steps and no further",
  fc.integer({ min: 51, max: 70 }).map((count) => [
    ...Array.from({ length: count }, (_, index) => ({ kind: "arrive", left: null, came: index })),
    ...Array.from({ length: 51 }, () => ({ kind: "back", now: 0 })),
  ]),
  (steps, said) => {
    const backs = said.slice(-51);
    return backs.slice(0, 50).every((each) => each.went !== null) && backs[50].went === null;
  },
);
check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
