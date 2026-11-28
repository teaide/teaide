// The Diff switch's count against what Waiting for your review lists (fast-check in headless Chrome): random logs of
// goals, agents, staged diffs, rulings, conflicts, questions, consents, stops and ends are folded into the shell's
// Board, with random goals' branches ahead of the person's, and drawn by Diffing.view (test/e2e/waiting/Waiting.elm).
// The badge is exactly the rows drawn, and the rows are exactly what a plain model of the log says still waits: an
// open change or conflict whose agent was not stopped and whose goal has not ended, then a bring-in for each launched
// goal whose branch is ahead and that the person did not leave on its branch.
// Usage: node waiting.mjs. Needs $DARTEA.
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

const out = join(mkdtempSync(join(tmpdir(), "teaide-waiting-")), "waiting.js");
execFileSync(process.env.DARTEA ?? join(homedir(), "Home/dartea/_build/default/bin/main.exe"), ["make", "Waiting.elm", `--output=${out}`], { cwd: join(here, "waiting"), stdio: ["ignore", "ignore", "inherit"] });

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
await page.setContent('<!doctype html><div id="main"></div>');
await page.addScriptTag({ content: readFileSync(out, "utf8") });
await page.evaluate(() => {
  window.app = Dartea.Waiting.init({ node: document.getElementById("main"), flags: null });
  window.told = null;
  window.app.ports.badges.subscribe((said) => (window.told = said));
  window.shown = (input) =>
    new Promise((done) => {
      window.told = null;
      window.app.ports.cases.send(input);
      const wait = () =>
        window.told === null
          ? requestAnimationFrame(wait)
          : requestAnimationFrame(() => requestAnimationFrame(() => done({ said: window.told, rows: [...document.querySelectorAll("#drawn .wb-awaiting-row")].map((row) => row.dataset.waiting) })));
      wait();
    });
});

// One goal's story: launched or only written, its workers, and what happens, in order
const act = fc.oneof(
  { weight: 4, arbitrary: fc.record({ step: fc.constant("stage"), by: fc.nat(2) }) },
  { weight: 2, arbitrary: fc.record({ step: fc.constant("accept"), which: fc.nat(4) }) },
  { weight: 1, arbitrary: fc.record({ step: fc.constant("return"), which: fc.nat(4) }) },
  { weight: 1, arbitrary: fc.record({ step: fc.constant("conflict"), which: fc.nat(4) }) },
  { weight: 1, arbitrary: fc.record({ step: fc.constant("resolve"), which: fc.nat(4) }) },
  { weight: 2, arbitrary: fc.record({ step: fc.constant("ask"), by: fc.nat(2), answered: fc.boolean() }) },
  { weight: 1, arbitrary: fc.record({ step: fc.constant("consent"), by: fc.nat(2), answered: fc.boolean() }) },
  { weight: 1, arbitrary: fc.record({ step: fc.constant("stop"), by: fc.nat(2) }) },
);
const story = fc.record({
  launched: fc.boolean(),
  workers: fc.integer({ min: 1, max: 3 }),
  acts: fc.array(act, { maxLength: 10 }),
  ended: fc.boolean(),
  ahead: fc.boolean(),
  left: fc.boolean(),
});
const scenario = fc.array(story, { minLength: 1, maxLength: 3 }).chain((stories) => fc.tuple(fc.constant(stories), fc.array(fc.nat(stories.length - 1), { minLength: 60, maxLength: 60 }), fc.boolean()));

const told = (stories) =>
  stories.map((story, index) => {
    const goal = `g${index + 1}`;
    const workers = Array.from({ length: story.workers }, (_, at) => `${goal}w${at}`);
    const staged = [];
    const bodies = [["goal.created", { goal, text: `Goal ${index + 1}` }]];
    if (story.launched) bodies.push(["goal.launched", { goal, budget: 400000, branch: `teaide/${goal}`, model: "replay" }]);
    bodies.push(["agent.spawned", { agent: `${goal}p`, goal, parent: null, task: "Plan the goal", title: "Plan the goal" }]);
    for (const worker of workers) bodies.push(["agent.spawned", { agent: worker, goal, parent: `${goal}p`, task: `Part of ${goal}`, title: `Part of ${goal}` }]);
    story.acts.forEach((step, at) => {
      const key = `${goal}k${at}`;
      const worker = workers[(step.by ?? 0) % workers.length];
      const earlier = staged.length === 0 ? null : staged[(step.which ?? 0) % staged.length];
      if (step.step === "stage") {
        staged.push(key);
        bodies.push(["diff.staged", { diff: key, author: { tag: "agent", value: worker }, claim: `Change ${key}`, hunks: [{ file: "a.ml", before: "a\n", after: "b\n" }] }]);
      } else if (step.step === "accept" && earlier) bodies.push(["diff.accepted", { diff: earlier }]);
      else if (step.step === "return" && earlier) bodies.push(["diff.returned", { diff: earlier, note: "again" }]);
      else if (step.step === "conflict" && earlier) bodies.push(["merge.conflicted", { diff: earlier, goal, files: ["a.ml"] }]);
      else if (step.step === "resolve" && earlier) bodies.push(["merge.resolved", { diff: earlier, side: { tag: "theirs" } }]);
      else if (step.step === "ask") {
        bodies.push(["decision.asked", { decision: key, agent: worker, question: "Which?", options: ["A", "B"] }]);
        if (step.answered) bodies.push(["decision.answered", { decision: key, choice: "A" }]);
      } else if (step.step === "consent") {
        bodies.push(["consent.asked", { consent: key, asker: { tag: "agent", value: worker }, call: { tag: "teagent_question", question: "Send it?" } }]);
        if (step.answered) bodies.push(["consent.answered", { consent: key, grant: { tag: "once" } }]);
      } else if (step.step === "stop") bodies.push(["agent.stopped", { agent: worker, cause: { tag: "person_stopped" } }]);
    });
    if (story.ended) bodies.push(["goal.ended", { goal, ending: { tag: "stopped" } }]);
    return bodies;
  });

const interleaved = (lists, picks) => {
  const queues = lists.map((list) => [...list]);
  const merged = [];
  let at = 0;
  while (queues.some((queue) => queue.length > 0)) {
    const live = queues.map((queue, index) => [queue, index]).filter(([queue]) => queue.length > 0);
    const [queue] = live[(picks[at++ % picks.length] ?? 0) % live.length];
    merged.push(queue.shift());
  }
  return merged.map(([kind, payload], index) => ({ seq: index + 1, ts: index, session: "s", kind, payload }));
};

const expected = (events, incoming) => {
  const goalOf = new Map();
  const authorOf = new Map();
  const ended = new Set();
  const launched = new Set();
  const order = [];
  const open = new Map();
  for (const { kind, payload } of events) {
    if (kind === "goal.launched") launched.add(payload.branch);
    if (kind === "agent.spawned") goalOf.set(payload.agent, payload.goal);
    if (kind === "diff.staged") {
      authorOf.set(payload.diff, payload.author.value);
      open.set(payload.diff, "open");
      order.push(payload.diff);
    }
    if ((kind === "diff.accepted" || kind === "diff.returned") && open.get(payload.diff) === "open") open.set(payload.diff, "settled");
    if (kind === "merge.conflicted") {
      open.set(`conflict:${payload.diff}`, "open");
      order.push(`conflict:${payload.diff}`);
    }
    if (kind === "merge.resolved" && open.get(`conflict:${payload.diff}`) === "open") open.set(`conflict:${payload.diff}`, "settled");
    if (kind === "agent.stopped")
      for (const [key, state] of open) {
        const diff = key.replace(/^conflict:/, "");
        if (state === "open" && authorOf.get(diff) === payload.agent) open.set(key, "withdrawn");
      }
    if (kind === "goal.ended") {
      ended.add(payload.goal);
      for (const [key, state] of open) {
        const diff = key.replace(/^conflict:/, "");
        if (state === "open" && goalOf.get(authorOf.get(diff)) === payload.goal) open.set(key, "withdrawn");
      }
    }
  }
  const seen = new Set();
  const waiting = order.filter((key) => open.get(key) === "open" && !seen.has(key) && seen.add(key));
  return [...waiting, ...incoming.incoming.filter((branch) => launched.has(branch.name)).map((branch) => `bring:${branch.name}`)];
};

let failures = 0;
const outcome = await fc.check(
  fc.asyncProperty(scenario, async ([stories, picks, stray]) => {
    const events = interleaved(told(stories), picks);
    const incoming = {
      branch: "ir2",
      incoming: [
        ...stories.flatMap((story, index) => (story.ahead ? [{ name: `teaide/g${index + 1}`, ahead: 2, base: "abc", files: [{ path: "a.ml", status: "modified" }] }] : [])),
        ...(stray ? [{ name: "teaide/g99", ahead: 1, base: "abc", files: [] }] : []),
      ],
    };
    const left = stories.flatMap((story, index) => (story.left ? [`teaide/g${index + 1}`] : []));
    const { said, rows } = await page.evaluate((input) => window.shown(input), { events, incoming, left });
    const wanted = expected(events, incoming).filter((key) => !left.some((branch) => key === `bring:${branch}`));
    const ok = said.badge === rows.length && JSON.stringify(rows) === JSON.stringify(said.keys) && JSON.stringify(rows) === JSON.stringify(wanted);
    if (!ok) console.log(JSON.stringify({ badge: said.badge, rows, wanted }));
    return ok;
  }),
  { numRuns: runs, seed },
);
if (outcome.failed) failures += 1;
console.log(outcome.failed ? `FAIL  the Diff switch counts exactly what Waiting for your review lists\n${fc.defaultReportMessage(outcome)}` : "ok    the Diff switch counts exactly what Waiting for your review lists, and it lists exactly what still waits");
console.log(errors.length === 0 ? "ok    no page errors" : `FAIL  page errors: ${errors.slice(0, 3).join(" | ")}`);
await browser.close();
process.exit(failures === 0 && errors.length === 0 ? 0 : 1);
