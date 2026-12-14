// The system layer's queue (shell/src/System.elm) under fast-check in headless Chrome (test/e2e/system/Queued.elm):
// random runs of items arriving from several feeds (a key may come twice), answered and put aside. Whatever the order,
// the layer shows one item at a time, the oldest waiting; it counts the rest exactly; every waiting item is held once,
// none lost and none twice; what was put aside never shows; answering the front brings the next; and the home screen,
// where an agent's question stays in its card, sees the same queue without the questions.
// Usage: node system.mjs. Needs $DARTEA.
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

const out = join(mkdtempSync(join(tmpdir(), "teaide-system-")), "queued.js");
execFileSync(process.env.DARTEA ?? join(homedir(), "Home/dartea/_build/default/bin/main.exe"), ["make", "Queued.elm", `--output=${out}`], { cwd: join(here, "system"), stdio: ["ignore", "ignore", "inherit"] });

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
await page.setContent('<!doctype html><div id="main"></div>');
await page.addScriptTag({ content: readFileSync(out, "utf8") });
await page.evaluate(() => {
  window.app = Dartea.Queued.init({ node: document.getElementById("main"), flags: null });
  window.app.ports.told.subscribe((said) => (window.said = said));
  window.played = (steps) =>
    new Promise((done) => {
      window.said = null;
      window.app.ports.runs.send(steps);
      const wait = () => (window.said === null ? requestAnimationFrame(wait) : done(window.said));
      wait();
    });
});

const keys = ["q1", "q2", "q3", "c1", "c2", "c3", "f1", "n1"];
const question = (key) => key.startsWith("q");
const step = fc.oneof(
  { weight: 5, arbitrary: fc.constantFrom(...keys).map((key) => ({ step: "came", key, question: question(key) })) },
  { weight: 2, arbitrary: fc.constantFrom(...keys).map((key) => ({ step: "answered", key })) },
  { weight: 1, arbitrary: fc.constantFrom(...keys).map((key) => ({ step: "aside", key })) },
);
const run = fc.array(step, { maxLength: 40 });

const model = (steps) => {
  let fed = [];
  const aside = new Set();
  return steps.map((each) => {
    if (each.step === "came") fed = [...fed, each.key];
    else if (each.step === "answered") fed = fed.filter((key) => key !== each.key);
    else aside.add(each.key);
    return [...new Set(fed)].filter((key) => !aside.has(key));
  });
};

const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const holds = async (name, property) => {
  try {
    await fc.assert(fc.asyncProperty(run, async (steps) => property(steps, await page.evaluate((steps) => window.played(steps), steps), model(steps))), { numRuns: runs, seed });
    check(name, true);
  } catch (error) {
    check(name, false, String(error.message ?? error).split("\n").slice(0, 6).join(" "));
  }
};

await holds("one at a time: the front is the oldest item waiting, and nothing shows when nothing waits", (steps, said, live) =>
  said.every((at, index) => at.front === (live[index][0] ?? null)),
);
await holds("the count is exact: the front and the rest are every item waiting", (steps, said, live) =>
  said.every((at, index) => at.waiting === live[index].length && at.more === Math.max(0, live[index].length - 1)),
);
await holds("nothing lost, nothing twice: the queue holds each waiting item once, oldest first", (steps, said, live) =>
  said.every((at, index) => JSON.stringify(at.items) === JSON.stringify(live[index]) && new Set(at.items).size === at.items.length),
);
await holds("what the person put aside never shows again", (steps, said) => {
  const aside = new Set();
  return steps.every((each, index) => {
    if (each.step === "aside") aside.add(each.key);
    return said[index].items.every((key) => !aside.has(key));
  });
});
await holds("answering the front brings the next in line", (steps, said) =>
  steps.every((each, index) => index === 0 || each.step !== "answered" || said[index - 1].front !== each.key || said[index].front === (said[index - 1].items[1] ?? null)),
);
await holds("the home screen sees the same queue without the questions, in the same order", (steps, said) =>
  said.every((at) => JSON.stringify(at.home.items) === JSON.stringify(at.items.filter((key) => !question(key))) && at.home.front === (at.home.items[0] ?? null) && at.home.more === Math.max(0, at.home.items.length - 1)),
);
check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
