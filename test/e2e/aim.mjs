// The phone's composer (shell/src/Mobile.elm, shell/src/Aim.elm) under fast-check in headless Chrome
// (test/e2e/aim/Aimed.elm), D63: random runs of goals that come and end and of the person's taps (Start a goal,
// Follow up on a goal, the composer's Sends to, the context picker and back, a reload), each with a submit after it.
// Whatever came before, words sent after Start a goal start a new goal, ended goals or not; and a follow-up only ever
// goes to the goal the composer shows, the one the person picked last.
// Usage: node aim.mjs. Needs $DARTEA.
import fc from "fast-check";
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const runs = 150 * Math.max(1, Number(process.env.PBT_COUNT ?? 1));
const seed = Number(process.env.PBT_SEED ?? Date.now() % 2 ** 31);
console.log(`PBT_SEED=${seed}`);

const out = join(mkdtempSync(join(tmpdir(), "teaide-aim-")), "aimed.js");
execFileSync(process.env.DARTEA ?? join(homedir(), "Home/dartea/_build/default/bin/main.exe"), ["make", "Aimed.elm", `--output=${out}`], { cwd: join(here, "aim"), stdio: ["ignore", "ignore", "inherit"] });

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
await page.setContent('<!doctype html><div id="main"></div>');
await page.addScriptTag({ content: readFileSync(out, "utf8") });
await page.evaluate(() => {
  const node = document.getElementById("main");
  window.app = Dartea.Aimed.init({ node, flags: null });
  const root = () => document.body.firstElementChild;
  window.played = (steps) =>
    new Promise((done) => {
      const seen = [];
      let at = 0;
      const next = () => {
        if (at === steps.length) return done(seen);
        const step = steps[at++];
        const heard = (said) => {
          window.app.ports.told.unsubscribe(heard);
          requestAnimationFrame(() => {
            if (step.kind === "submit") {
              const aim = root()?.querySelector("#mobile-aim");
              seen.push({ sent: said?.sent ?? null, shown: aim ? aim.getAttribute("value") : "none", title: root()?.querySelector("h1, .cds--page-header__title, [class*=heading]")?.textContent ?? "", page: root()?.innerText ?? "" });
            }
            next();
          });
        };
        window.app.ports.told.subscribe(heard);
        window.app.ports.steps.send(step);
      };
      next();
    });
});

const goalIds = ["g1", "g2", "g3", "g4"];
const step = fc.oneof(
  { weight: 2, arbitrary: fc.record({ kind: fc.constant("came"), goal: fc.constantFrom(...goalIds) }) },
  { weight: 2, arbitrary: fc.record({ kind: fc.constant("ended"), goal: fc.constantFrom(...goalIds) }) },
  { weight: 3, arbitrary: fc.record({ kind: fc.constant("start") }) },
  { weight: 3, arbitrary: fc.record({ kind: fc.constant("follow"), goal: fc.constantFrom(...goalIds) }) },
  { weight: 1, arbitrary: fc.record({ kind: fc.constant("context") }) },
  { weight: 1, arbitrary: fc.record({ kind: fc.constant("reload") }) },
);
const run = fc.array(step, { maxLength: 16 }).map((steps) => [{ kind: "reset" }, ...steps.flatMap((each) => [each, { kind: "submit" }])]);

const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const expected = (steps) => {
  const goals = [];
  let chosen = null;
  let screen = "inbox";
  const wanted = [];
  for (const each of steps.slice(1)) {
    if (each.kind === "came" && !goals.includes(each.goal)) goals.push(each.goal);
    if (each.kind === "start") [chosen, screen] = [null, "compose"];
    if (each.kind === "follow") [chosen, screen] = [each.goal, "compose"];
    if (each.kind === "submit") wanted.push({ screen, chosen, target: chosen !== null && goals.includes(chosen) ? chosen : null, after: steps });
  }
  return wanted;
};

try {
  await fc.assert(
    fc.asyncProperty(run, async (steps) => {
      const seen = await page.evaluate((steps) => window.played(steps), steps);
      const wanted = expected(steps);
      return wanted.every((want, at) => {
        const got = seen[at];
        if (want.chosen === null) return got.sent === null && (want.screen !== "compose" || got.shown === "");
        if (want.target === null) return got.sent === null && got.shown === "";
        return got.sent === want.target && got.shown === want.target && got.page.includes(`Replying to “Goal ${want.target}”`);
      });
    }),
    { numRuns: runs, seed },
  );
  check("a Start never becomes a follow-up, and a follow-up only goes to the goal the composer shows, the one picked last", true);
} catch (error) {
  check("a Start never becomes a follow-up, and a follow-up only goes to the goal the composer shows, the one picked last", false, String(error.message ?? error).split("\n").slice(0, 8).join(" "));
}

check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} aim checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
