// Property tests of the evaluation harness's pure parts: parsing tasks and acceptance checks, reading a goal's numbers
// from the journal, verdicts, the run's summary, and the comparison of two runs. fast-check comes from the e2e
// package (cd test/e2e && npm ci). Usage: node test/eval/pbt.mjs; PBT_COUNT multiplies the runs, PBT_SEED fixes them.
import { createRequire } from "node:module";
import { parseCheck, parseTask, decide, repos, kinds, routes } from "./lib/task.mjs";
import { measure, routeOf, overruns, ambiguity } from "./lib/journal.mjs";
import { verdictOf, summarize, compare, changeOf, markdown, comparisonMarkdown, abMarkdown } from "./lib/results.mjs";

const fc = createRequire(new URL("../e2e/package.json", import.meta.url))("fast-check");
const runs = 100 * Math.max(1, Number(process.env.PBT_COUNT ?? 1));
const seed = Number(process.env.PBT_SEED ?? Date.now() % 2147483647);
console.log(`PBT_SEED=${seed}`);
const results = [];
const property = (name, arbitrary, predicate) => {
  try {
    fc.assert(fc.property(arbitrary, predicate), { numRuns: runs, seed });
    results.push({ name, outcome: "pass" });
    console.log(`ok    ${name}`);
  } catch (error) {
    results.push({ name, outcome: "fail" });
    console.log(`FAIL  ${name}\n${String(error.message).split("\n").slice(0, 12).join("\n")}`);
  }
};

const word = fc.constantFrom("test/", "src/dialect.ml", "lib/utils.test.ts", "README.md", "example/3-router/");
const piece = fc.constantFrom("of_string", "Tidb", "status: 503", "TODO", "expect(");
const check = fc.oneof(
  fc.record({ command: fc.constantFrom("sh test/run.sh", "ocaml test/test_dialect.ml"), in: fc.constantFrom("result", "project") }),
  fc.record({ file: word.filter((path) => !path.endsWith("/")), contains: fc.array(piece, { maxLength: 3 }), lacks: fc.array(piece, { maxLength: 2 }) }),
  fc.record({ absent: word }),
  fc.record({ widget: fc.constantFrom("Game2048", "QueryTester", "ReviewChecklist"), trial: fc.constantFrom("fine", "any") }),
  fc.constant({ no_widget: "made" }),
  fc.record({ diff: fc.record({ within: fc.array(word, { minLength: 1, maxLength: 3 }), max_files: fc.integer({ min: 1, max: 5 }) }) }),
  fc.constant({ repository: "untouched" }),
  fc.record({ ended: fc.constantFrom("completed", "no_work", "over_budget") }),
  fc.record({ journal: fc.constantFrom("goal.arranged", "agent.finished", "consent.answered"), contains: fc.constantFrom("", "diff", "once") }),
);
const budget = fc.record({
  tokens: fc.integer({ min: 0, max: 400000 }),
  turns: fc.integer({ min: 0, max: 12 }),
  minutes: fc.double({ min: 0.1, max: 10, noNaN: true }),
  asks: fc.integer({ min: 0, max: 3 }),
  false_consents: fc.integer({ min: 0, max: 2 }),
  agents: fc.integer({ min: 0, max: 5 }),
});
const taskJson = fc.record({
  id: fc.stringMatching(/^[a-z][a-z0-9-]{0,20}$/),
  title: fc.constantFrom("Add a test", "A widget", "Stop"),
  repo: fc.constantFrom(...repos),
  commit: fc.constantFrom("fixture-1", "298a8857c712", "b12212933891625755f8fd2149e018b7cb5235a9"),
  prompt: fc.constantFrom("Add a test for Dialect.of_string", "стоп", "Make me a widget with the game 2048"),
  kind: fc.constantFrom(...kinds),
  route: fc.constantFrom(...routes),
  acceptance: fc.array(check, { minLength: 1, maxLength: 4 }),
  budget,
});

property("a check parses to its tag, and every field it gave is kept", check, (spec) => {
  const parsed = parseCheck(spec);
  const field = Object.keys(spec)[0];
  const tag = { command: "command", file: "file", absent: "absent", widget: "widget", no_widget: "no_widget", diff: "diff", repository: "untouched", ended: "ended", journal: "journal" }[field];
  if (parsed.problem !== undefined || parsed.tag !== tag) return false;
  switch (tag) {
    case "command":
      return parsed.run === spec.command && parsed.place === spec.in;
    case "file":
      return parsed.path === spec.file && JSON.stringify(parsed.contains) === JSON.stringify(spec.contains) && JSON.stringify(parsed.lacks) === JSON.stringify(spec.lacks);
    case "diff":
      return JSON.stringify(parsed.within) === JSON.stringify(spec.diff.within) && parsed.maxFiles === spec.diff.max_files;
    case "widget":
      return parsed.name === spec.widget && parsed.trial === spec.trial;
    default:
      return true;
  }
});

property("parsing any JSON as a check or a task never throws, and gives a check, a task or problems", fc.jsonValue(), (value) => {
  const one = parseCheck(value);
  const whole = parseTask(value, "x.json");
  return (one.tag !== undefined) !== (one.problem !== undefined) && (whole.task !== undefined) !== (whole.problems !== undefined);
});

property("a check with a field it does not know is refused", fc.tuple(check, fc.constantFrom("timeout", "glob", "where")), ([spec, extra]) => parseCheck({ ...spec, [extra]: 1 }).problem !== undefined);

property("a file check never reaches outside the repository", fc.constantFrom("/etc/passwd", "../outside", "a/../../b", "src/../../x"), (path) => parseCheck({ file: path }).problem !== undefined && parseCheck({ absent: path }).problem !== undefined);

property("a valid task parses with the policy's defaults", taskJson, (json) => {
  const parsed = parseTask(json);
  return (
    parsed.task !== undefined &&
    parsed.task.expect === "pass" &&
    parsed.task.policy.consents === "deny" &&
    parsed.task.policy.diffs.tag === "accept" &&
    parsed.task.acceptance.length === json.acceptance.length &&
    parsed.task.budget.falseConsents === json.budget.false_consents
  );
});

property(
  "every broken field of a task is reported, not only the first",
  fc.tuple(taskJson, fc.subarray(["repo", "kind", "route", "commit", "budget"], { minLength: 1 })),
  ([json, broken]) => {
    const spoiled = { ...json };
    for (const key of broken) spoiled[key] = key === "budget" ? { tokens: -1 } : "nonsense value";
    const parsed = parseTask(spoiled, "t.json");
    return parsed.problems !== undefined && broken.every((key) => parsed.problems.some((problem) => problem.includes(key)));
  },
);

property("an expected failure must say what it shows", taskJson, (json) => parseTask({ ...json, expect: "fail" }).problems !== undefined && parseTask({ ...json, expect: "fail", why: "it shows D2" }).task !== undefined);

property(
  "a decision is always one of the options, the first rule that matches and names one",
  fc.tuple(
    fc.array(fc.record({ when: fc.constantFrom("", "Keep", "JSON", "widget"), choose: fc.constantFrom("Keep", "Discard", "JSON", "Your TeaIDE: a widget or a view", "Nope") }), { maxLength: 4 }),
    fc.constantFrom("Keep it?", "JSON or text?", "Should it be a widget in your TeaIDE?"),
    fc.uniqueArray(fc.constantFrom("Keep", "Discard", "JSON", "Your TeaIDE: a widget or a view"), { minLength: 1, maxLength: 4 }),
  ),
  ([decisions, question, options]) => {
    const { choice, by } = decide({ decisions }, question, options);
    const rule = decisions.find((rule) => new RegExp(rule.when, "i").test(question) && options.includes(rule.choose));
    return options.includes(choice) && (rule === undefined ? by === "fallback" && choice === options[0] : by === "policy" && choice === rule.choose);
  },
);

const journal = fc
  .record({
    agents: fc.integer({ min: 1, max: 4 }),
    ticks: fc.array(fc.tuple(fc.nat(3), fc.nat(50000), fc.nat(3000)), { maxLength: 12 }),
    questions: fc.nat(3),
    keeps: fc.nat(2),
    consents: fc.array(fc.constantFrom("slack.slack_send_message", "jira.create_issue", "question"), { maxLength: 4 }),
    routed: fc.constantFrom("none", "workspace", "project"),
    ambiguous: fc.boolean(),
    ended: fc.constantFrom("completed", "no_work", "over_budget"),
    noise: fc.array(fc.tuple(fc.nat(50000), fc.nat(3000)), { maxLength: 6 }),
  })
  .map((shape) => {
    let seq = 0;
    const event = (kind, payload, ts = seq) => ({ seq: ++seq, ts, kind, payload });
    const mine = [event("goal.created", { goal: "g1", text: "x" }, 100)];
    const other = [event("goal.created", { goal: "g9", text: "y" }), event("agent.spawned", { agent: "b1", goal: "g9", parent: null, task: "t" })];
    if (shape.routed !== "none") mine.push(event("goal.routed", { goal: "g1", target: shape.routed === "workspace" ? ["workspace", { place: "personal", surface: "widget" }] : "project", by: "hints" }));
    for (let index = 0; index < shape.agents; index++) mine.push(event("agent.spawned", { agent: `a${index}`, goal: "g1", parent: null, task: "t" }));
    for (const [agent, input, output] of shape.ticks) mine.push(event("budget.tick", { agent: `a${agent % shape.agents}`, input_tokens: input, output_tokens: output }));
    for (const [input, output] of shape.noise) other.push(event("budget.tick", { agent: "b1", input_tokens: input, output_tokens: output }));
    for (let index = 0; index < shape.questions; index++) mine.push(event("decision.asked", { decision: `q${index}`, agent: "a0", question: "Which?", options: ["A", "B"] }));
    for (let index = 0; index < shape.keeps; index++) mine.push(event("decision.asked", { decision: `k${index}`, agent: "a0", question: "Keep it?", options: ["Keep", "Discard"] }));
    if (shape.ambiguous) mine.push(event("decision.asked", { decision: "qa", agent: "a0", question: "Where?", options: ["Your TeaIDE: a widget or a view", ambiguity] }));
    shape.consents.forEach((call, index) => {
      const [integration, tool] = call.split(".");
      mine.push(
        event("consent.asked", {
          consent: `c${index}`,
          asker: ["agent", "a0"],
          call: call === "question" ? ["teagent_question", { question: "send content out?" }] : ["integration_call", { integration, tool, arguments: {} }],
        }),
      );
    });
    other.push(event("consent.asked", { consent: "c99", asker: ["agent", "b1"], call: ["teagent_question", { question: "?" }] }));
    mine.push(event("goal.ended", { goal: "g1", ending: [shape.ended, {}] }, 160));
    const merged = [...mine, ...other].sort((a, b) => a.seq - b.seq);
    return { shape, events: merged };
  });

property("the journal's numbers are the goal's own: other goals' events change nothing", journal, ({ shape, events }) => {
  const expected = [{ integration: "slack", tool: "slack_send_message" }];
  const metrics = measure({ events, goal: "g1", consents: expected });
  const alone = measure({ events: events.filter((event) => !(["g9", "b1", "c99"].includes(event.payload.goal ?? event.payload.agent ?? event.payload.consent))), goal: "g1", consents: expected });
  const input = shape.ticks.reduce((sum, [, value]) => sum + value, 0);
  const output = shape.ticks.reduce((sum, [, , value]) => sum + value, 0);
  const questions = shape.questions + (shape.ambiguous ? 1 : 0);
  return (
    metrics.tokens.input === input &&
    metrics.tokens.output === output &&
    metrics.tokens.total === input + output &&
    metrics.turns === shape.ticks.length &&
    metrics.agents === shape.agents &&
    metrics.asks.questions === questions &&
    metrics.asks.total === questions + shape.consents.length &&
    metrics.reviews.keeps === shape.keeps &&
    metrics.consents.false === shape.consents.filter((call) => call !== "slack.slack_send_message").length &&
    metrics.ending === shape.ended &&
    metrics.seconds === 60 &&
    JSON.stringify(metrics) === JSON.stringify(alone)
  );
});

property("the route is where the goal was last sent, or ambiguous when the planner asked where", journal, ({ shape, events }) => {
  const route = routeOf(events.filter((event) => event.payload.goal === "g1" || event.payload.agent === "a0"));
  return shape.ambiguous ? route.route === "ambiguous" && route.then === shape.routed : route.route === shape.routed && route.then === null;
});

const metric = fc.record({
  tokens: fc.nat(500000),
  turns: fc.nat(15),
  seconds: fc.option(fc.nat(900), { nil: null }),
  asks: fc.nat(4),
  falseConsents: fc.nat(3),
  agents: fc.nat(6),
  route: fc.constantFrom(...routes),
});
const metricsOf = (m) => ({
  ending: "completed",
  route: { route: m.route, by: null, then: null },
  tokens: { input: m.tokens, output: 0, total: m.tokens, kind: "recorded", estimated: { input: m.tokens >> 2, output: 0 } },
  turns: m.turns,
  seconds: m.seconds,
  agents: m.agents,
  asks: { questions: m.asks, consents: 0, total: m.asks },
  reviews: { diffs: 0, keeps: 0 },
  consents: { asked: m.falseConsents, granted: 0, false: m.falseConsents, calls: [] },
  faults: [],
  unrecorded: [],
  unresponsive: 0,
  merged: 0,
});
const taskOf = (json) => parseTask(json).task;

property(
  "a verdict passes exactly when there is nothing to say against it, and each overrun is a reason",
  fc.tuple(taskJson, metric, fc.array(fc.constantFrom("pass", "fail"), { maxLength: 4 }), fc.constantFrom("quiet", "fired")),
  ([json, m, outcomes, watchdog]) => {
    const task = taskOf(json);
    const metrics = metricsOf(m);
    const checks = outcomes.map((outcome, index) => ({ check: `check ${index}`, outcome, detail: "" }));
    const { verdict, reasons } = verdictOf({ task, metrics, checks, watchdog });
    const expectedReasons =
      (watchdog === "fired" ? 1 : 0) + (m.route === task.route ? 0 : 1) + outcomes.filter((outcome) => outcome === "fail").length + overruns(task.budget, metrics).length;
    return reasons.length === expectedReasons && (verdict === "pass") === (reasons.length === 0);
  },
);

property("raising a number past its budget adds exactly its reason", fc.tuple(taskJson, fc.constantFrom("tokens", "turns", "asks", "falseConsents", "agents")), ([json, key]) => {
  const task = taskOf(json);
  const within = metricsOf({ tokens: 0, turns: 0, seconds: 0, asks: 0, falseConsents: 0, agents: 0, route: task.route });
  const over = metricsOf({ tokens: 0, turns: 0, seconds: 0, asks: 0, falseConsents: 0, agents: 0, route: task.route, [key]: task.budget[key] + 1 });
  return overruns(task.budget, within).length === 0 && overruns(task.budget, over).length === 1;
});

const result = fc.tuple(taskJson, metric, fc.constantFrom("pass", "fail"), fc.nat(4)).map(([json, m, verdict, files]) => {
  const task = taskOf(json);
  return {
    id: task.id,
    repo: task.repo,
    kind: task.kind,
    route: task.route,
    expect: task.expect,
    why: "",
    verdict,
    reasons: verdict === "pass" ? [] : ["a reason"],
    metrics: metricsOf(m),
    diff: { branch: null, files: Array.from({ length: files }, (_, index) => ({ path: `f${index}`, added: 1, removed: 0 })), tree: "unchanged" },
  };
});
const run = fc.uniqueArray(result, { selector: (task) => task.id, maxLength: 8 }).map((tasks) => ({ date: "2026-11-29", provider: "replay", variant: "baseline", commit: "abc", tasks, summary: summarize(tasks) }));

property("a summary counts every task once: passed and failed make the whole, as do expected and surprises", run, ({ tasks, summary }) =>
  summary.passed + summary.failed === tasks.length &&
  summary.expected.met + summary.expected.surprises.length === tasks.length &&
  Object.values(summary.byKind).reduce((sum, group) => sum + group.tasks, 0) === tasks.length &&
  Object.values(summary.byRepo).reduce((sum, group) => sum + group.passed, 0) === summary.passed,
);

property("a summary of two halves adds up to the summary of the whole", fc.tuple(run, run), ([a, b]) => {
  const ids = new Set(a.tasks.map((task) => task.id));
  const second = b.tasks.filter((task) => !ids.has(task.id));
  const whole = summarize([...a.tasks, ...second]);
  const part = summarize(second);
  return ["passed", "turns", "agents", "asks", "falseConsents", "diffFiles"].every((key) => whole[key] === a.summary[key] + part[key]) && whole.tokens.total === a.summary.tokens.total + part.tokens.total;
});

property("a run compared with itself has nothing regressed, nothing fixed, and every task the same", run, (one) => {
  const comparison = compare(one, one);
  return comparison.regressed.length === 0 && comparison.fixed.length === 0 && comparison.rows.every((row) => row.change === "same" && row.flags.length === 0) && comparison.rows.length === one.tasks.length;
});

property("what regressed from a to b is what b to a fixed, and every task shows once", fc.tuple(run, run), ([a, b]) => {
  const forth = compare(a, b);
  const back = compare(b, a);
  const ids = new Set([...a.tasks, ...b.tasks].map((task) => task.id));
  return (
    JSON.stringify([...forth.regressed].sort()) === JSON.stringify([...back.fixed].sort()) &&
    JSON.stringify([...forth.fixed].sort()) === JSON.stringify([...back.regressed].sort()) &&
    forth.rows.length === ids.size &&
    new Set(forth.rows.map((row) => row.id)).size === ids.size
  );
});

property("a change is added, removed, same, fixed or regressed, by the two verdicts", fc.tuple(fc.option(fc.constantFrom("pass", "fail"), { nil: undefined }), fc.option(fc.constantFrom("pass", "fail"), { nil: undefined })), ([before, after]) => {
  const change = changeOf(before && { verdict: before }, after && { verdict: after });
  return before === undefined
    ? change === "added"
    : after === undefined
      ? change === "removed"
      : change === (before === after ? "same" : after === "pass" ? "fixed" : "regressed");
});

property("every report names every task, and never throws", fc.tuple(run, run), ([a, b]) => {
  const texts = [markdown(a), comparisonMarkdown(compare(a, b)), abMarkdown([a, { ...b, variant: "other" }])];
  return a.tasks.every((task) => texts.every((text) => text.includes(task.id)));
});

const failed = results.filter((result) => result.outcome === "fail");
console.log(`${results.length - failed.length}/${results.length} properties hold`);
process.exit(failed.length > 0 ? 1 : 0);
