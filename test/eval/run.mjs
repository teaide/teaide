// The evaluation harness: runs every task of test/eval/tasks on a fresh core over a temporary copy of its repository,
// answers what the goal asks by the task's policy, stops it with a watchdog, runs its acceptance checks and reads its
// numbers from the journal; writes test/eval/results/<date>-<provider>[-<variant>].json and .md, and compares runs.
//
//   node test/eval/run.mjs [--provider replay|command|anthropic] [--variant a,b] [--task id,id] [--skip id,id] [--record] [--live]
//                          [--build DIR] [--out DIR] [--keep] [--shots] [--model FILE]
//   node test/eval/run.mjs --compare before.json after.json [--out FILE.md]
//
// Replay spends nothing. A live provider spends the person's subscription or API key and runs only with --live.
import "../e2e/lifetime.mjs";
import { spawn, spawnSync } from "node:child_process";
import { createInterface } from "node:readline";
import { chmodSync, copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { parseTask, decide } from "./lib/task.mjs";
import { goalOf, measure, ofGoal } from "./lib/journal.mjs";
import { verdictOf, summarize, compare, markdown, comparisonMarkdown, abMarkdown } from "./lib/results.mjs";
import { laid, dated, git } from "./lib/repos.mjs";
import { checked, changes, widgetsOf } from "./lib/checks.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");

const flags = (() => {
  const args = process.argv.slice(2);
  const named = {};
  const positional = [];
  for (let index = 0; index < args.length; index++) {
    const arg = args[index];
    if (!arg.startsWith("--")) positional.push(arg);
    else if (["--record", "--live", "--keep", "--shots"].includes(arg)) named[arg.slice(2)] = "on";
    else named[arg.slice(2)] = args[++index];
  }
  return { named, positional };
})();

const fail = (message) => {
  console.error(`eval: ${message}`);
  process.exit(2);
};

if (flags.named.compare !== undefined) {
  const [before, after] = [flags.named.compare, flags.positional[0]];
  if (after === undefined) fail("--compare BEFORE.json AFTER.json");
  const comparison = compare(JSON.parse(readFileSync(before, "utf8")), JSON.parse(readFileSync(after, "utf8")));
  const text = comparisonMarkdown(comparison);
  if (flags.named.out) writeFileSync(flags.named.out, text);
  console.log(text);
  process.exit(comparison.regressed.length > 0 ? 1 : 0);
}

const provider = flags.named.provider ?? "replay";
if (!["replay", "command", "anthropic"].includes(provider)) fail("--provider replay, command or anthropic");
if (provider !== "replay" && flags.named.live !== "on")
  fail(
    `the ${provider} provider spends real tokens on the person's subscription or key (see docs/eval.md for the estimate); run it only with their yes, and pass --live`,
  );
const build = resolve(flags.named.build ?? join(root, "_build/default"));
const out = resolve(flags.named.out ?? join(here, "results"));
const variants = (flags.named.variant ?? "baseline").split(",").filter(Boolean);
const chosen = flags.named.task === undefined ? null : flags.named.task.split(",");
const skipped = (flags.named.skip ?? "").split(",").filter(Boolean);

Object.assign(process.env, dated);

const tasks = (() => {
  const folder = join(here, "tasks");
  const parsed = readdirSync(folder)
    .filter((name) => name.endsWith(".json"))
    .sort()
    .map((name) => parseTask(JSON.parse(readFileSync(join(folder, name), "utf8")), name));
  const problems = parsed.flatMap((one) => one.problems ?? []);
  if (problems.length > 0) fail(`tasks do not parse:\n${problems.join("\n")}`);
  const all = parsed.map((one) => one.task);
  const ids = all.map((task) => task.id);
  const doubled = ids.filter((id, index) => ids.indexOf(id) !== index);
  if (doubled.length > 0) fail(`task ids appear twice: ${doubled.join(", ")}`);
  return (chosen === null ? all : all.filter((task) => chosen.includes(task.id))).filter((task) => !skipped.includes(task.id));
})();
if (tasks.length === 0) fail("no task to run");

const variantOf = (name) => {
  const file = join(here, "variants", `${name}.json`);
  if (!existsSync(file)) fail(`no variant ${name} (test/eval/variants/${name}.json)`);
  const variant = JSON.parse(readFileSync(file, "utf8"));
  const tuning = { ...(variant.tuning ?? {}) };
  if (typeof tuning.planner === "string") tuning.planner = join(here, "variants", tuning.planner);
  if (tuning.planner && !existsSync(tuning.planner)) fail(`variant ${name}: no planner guidance ${tuning.planner}`);
  return { name, about: variant.about ?? "", tuning };
};

const scriptOf = (task, variant) =>
  [join(here, "replay/recorded", variant.name, `${task.id}.json`), join(here, "replay/authored", variant.name, `${task.id}.json`), join(here, "replay/authored", `${task.id}.json`)].find(existsSync) ??
  null;

const modelOf = (task, variant) => {
  if (flags.named.model) return JSON.parse(readFileSync(flags.named.model, "utf8"));
  if (provider === "replay") return { provider: "replay", script: scriptOf(task, variant) };
  if (provider === "anthropic") return { provider: "anthropic", model: "claude-opus-5-5" };
  return { provider: "command", command: "claude", args: ["-p", "--model", "claude-opus-5-5", "--tools", "", "--strict-mcp-config", "--no-session-persistence"] };
};

const catalog = JSON.parse(spawnSync(join(build, "integrations/teaide_mcp.exe"), ["catalog"], { encoding: "utf8" }).stdout);

const read = (path) =>
  existsSync(path)
    ? readFileSync(path, "utf8")
        .split("\n")
        .filter(Boolean)
        .flatMap((line) => {
          try {
            return [JSON.parse(line)];
          } catch {
            return [];
          }
        })
    : [];

const turnsIn = (json) =>
  Array.isArray(json)
    ? json.flatMap(turnsIn)
    : json !== null && typeof json === "object"
      ? "reply" in json && "estimated" in json
        ? [{ ...json.estimated, model: json.model }]
        : Object.values(json).flatMap(turnsIn)
      : [];

const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

const started = async ({ project, config, env }) => {
  const child = spawn(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs"), "--safe"], {
    stdio: ["ignore", "pipe", "pipe"],
    env,
    detached: true,
  });
  let said = "";
  child.stderr.on("data", (chunk) => (said = (said + chunk).slice(-4000)));
  const url = await Promise.race([
    new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length)))),
    sleep(90000).then(() => null),
  ]);
  if (url === null) return { problem: `the core did not start: ${said}`, stop: () => kill(child) };
  const address = new URL(url);
  const socket = new WebSocket(`ws://${address.host}/ws?token=${address.searchParams.get("token")}`, { headers: { Origin: address.origin } });
  await new Promise((opened, broke) => {
    socket.onopen = opened;
    socket.onerror = () => broke(new Error("the core's socket did not open"));
  });
  const waiting = new Map();
  socket.onmessage = (message) => {
    const reply = JSON.parse(message.data).reply;
    if (reply && (reply.kind === "tool.answered" || reply.kind === "tool.refused")) waiting.get(reply.payload.call)?.(reply);
  };
  let calls = 0;
  return {
    send: (kind, payload) => socket.send(JSON.stringify({ kind, payload })),
    tool: (integration, tool, args) =>
      new Promise((answered) => {
        const call = `eval-${++calls}`;
        waiting.set(call, answered);
        socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration, tool, arguments: args } }));
      }),
    said: () => said,
    stop: async () => {
      socket.close();
      await kill(child);
    },
  };
};

const kill = async (child) => {
  try {
    process.kill(-child.pid, "SIGTERM");
  } catch {}
  await sleep(300);
  try {
    process.kill(-child.pid, "SIGKILL");
  } catch {}
};

const runTask = async (task, variant) => {
  const began = Date.now();
  const folder = mkdtempSync(join(tmpdir(), `teaide-eval-${task.id}-`));
  const project = join(folder, task.repo);
  const config = join(folder, "config");
  mkdirSync(config);
  const repository = (() => {
    try {
      return laid(root, task, project);
    } catch (error) {
      return { problem: `${task.repo} could not be laid out: ${error.message}` };
    }
  })();
  const blank = (problem) => {
    if (flags.named.keep !== "on") rmSync(folder, { recursive: true, force: true });
    return {
      id: task.id,
      title: task.title,
      repo: task.repo,
      kind: task.kind,
      route: task.route,
      expect: task.expect,
      why: task.why,
      verdict: "fail",
      reasons: [problem],
      acceptance: [],
      metrics: measure({ events: [], goal: null }),
      diff: { branch: null, files: [], tree: "unchanged" },
      wall: Math.round((Date.now() - began) / 100) / 10,
    };
  };
  if (repository.problem) return blank(repository.problem);
  const model = modelOf(task, variant);
  if (model.provider === "replay" && !model.script) return blank(`no replay script for ${task.id} (test/eval/replay/authored/${task.id}.json)`);
  mkdirSync(join(project, ".teaide"), { recursive: true });
  writeFileSync(join(project, ".teaide/model.json"), JSON.stringify(model));
  writeFileSync(
    join(project, ".teaide/integrations.json"),
    JSON.stringify({
      integrations: catalog.integrations.map((entry) => ({
        ...entry,
        use: task.integrations.includes(entry.name) ? (entry.name === "terminal" ? "live" : entry.use === "off" ? "live" : entry.use) : "off",
      })),
    }),
  );
  writeFileSync(join(config, "agents.json"), JSON.stringify({ unresponsive_minutes: provider === "replay" ? 0.5 : 5, tuning: variant.tuning }));
  const chrome = join(folder, "no-chrome");
  writeFileSync(chrome, "#!/bin/sh\nexit 1\n");
  chmodSync(chrome, 0o755);
  const tape = join(folder, "tape.json");
  const env = {
    ...process.env,
    TEAIDE_CONFIG: config,
    TEAIDE_TRUST: "yes",
    TEAIDE_KEYCHAIN: "off",
    TEAIDE_VAPID_STORE: "file",
    TEAIDE_TEAM_STORE: "file",
    TEAIDE_DEMO_WORLD: task.world,
    ...(flags.named.shots === "on" ? {} : { TEAIDE_CHROME: chrome }),
    ...(provider === "replay" ? {} : { TEAIDE_RECORD: tape }),
  };
  const widgetsBefore = widgetsOf(config);
  const core = await started({ project, config, env });
  if (core.problem) {
    await core.stop();
    return blank(core.problem);
  }
  const journal = join(project, ".teaide/log/events.jsonl");
  const begun = await core.tool("agents", "start_goal", { text: task.prompt });
  const goal = begun.kind === "tool.answered" ? begun.payload.result.goal : null;
  if (goal === null) {
    await core.stop();
    return blank(`the core refused the goal: ${JSON.stringify(begun.payload)}`);
  }
  const deadline = began + task.budget.minutes * 60000 * 1.5 + 20000;
  const answered = new Set();
  let diffs = task.policy.diffs;
  let watchdog = "quiet";
  for (;;) {
    const events = read(journal);
    const mine = ofGoal(events, goal);
    if (mine.some((event) => event.kind === "goal.ended")) break;
    for (const event of mine) {
      if (answered.has(event.seq)) continue;
      if (event.kind === "decision.asked" && !mine.some((later) => later.kind === "decision.answered" && later.payload.decision === event.payload.decision)) {
        answered.add(event.seq);
        core.send("decision.answer", { decision: event.payload.decision, choice: decide(task.policy, event.payload.question, event.payload.options).choice });
      } else if (event.kind === "consent.asked" && !mine.some((later) => later.kind === "consent.answered" && later.payload.consent === event.payload.consent)) {
        answered.add(event.seq);
        core.send("consent.answer", { consent: event.payload.consent, grant: task.policy.consents });
      } else if (event.kind === "diff.staged" && !mine.some((later) => (later.kind === "diff.accepted" || later.kind === "diff.returned") && later.payload.diff === event.payload.diff)) {
        answered.add(event.seq);
        if (diffs.tag === "return_once") {
          core.send("diff.return", { diff: event.payload.diff, note: diffs.note });
          diffs = { tag: "accept" };
        } else core.send("diff.accept", { diff: event.payload.diff });
      } else if (event.kind === "merge.conflicted") {
        answered.add(event.seq);
        core.send("merge.resolve", { diff: event.payload.diff, side: "ours" });
      }
    }
    if (Date.now() > deadline) {
      watchdog = "fired";
      core.send("goal.stop", { goal });
      for (let tries = 0; tries < 40 && !ofGoal(read(journal), goal).some((event) => event.kind === "goal.ended"); tries++) await sleep(250);
      break;
    }
    await sleep(250);
  }
  await sleep(500);
  const events = read(journal);
  const estimates =
    provider === "replay"
      ? read(join(project, ".teaide/replay/received.jsonl")).map((line) => ({ ...(line.estimated ?? { input: 0, output: 0 }), model: line.model ?? null }))
      : existsSync(tape)
        ? turnsIn(JSON.parse(readFileSync(tape, "utf8")))
        : null;
  const metrics = measure({ events, goal, consents: task.consents, estimates, kind: { replay: "recorded", command: "estimated", anthropic: "reported" }[provider] });
  const base = repository.head;
  const diff = changes({ project, goal, base, before: repository.status });
  const result = diff.branch === null ? project : join(project, ".teaide/worktrees", goal);
  const acceptance = task.acceptance.map((check) => checked({ check, events, goal, project, result: existsSync(result) ? result : project, config, diff, widgetsBefore }));
  const { verdict, reasons } = verdictOf({ task, metrics, checks: acceptance, watchdog });
  await core.stop();
  if (provider !== "replay" && flags.named.record === "on" && existsSync(tape)) {
    const recorded = join(here, "replay/recorded", variant.name);
    mkdirSync(recorded, { recursive: true });
    copyFileSync(tape, join(recorded, `${task.id}.json`));
  }
  if (flags.named.keep === "on") console.log(`  kept ${folder}`);
  else rmSync(folder, { recursive: true, force: true });
  return {
    id: task.id,
    title: task.title,
    repo: task.repo,
    commit: task.commit,
    head: base,
    kind: task.kind,
    route: task.route,
    expect: task.expect,
    why: task.why,
    verdict,
    reasons,
    acceptance,
    watchdog,
    metrics,
    diff,
    script: model.script ? model.script.slice(root.length + 1) : null,
    wall: Math.round((Date.now() - began) / 100) / 10,
  };
};

const date = new Date().toISOString().slice(0, 10);
const commit = git(root, "rev-parse", "--short", "HEAD");
mkdirSync(out, { recursive: true });
const runs = [];
for (const name of variants) {
  const variant = variantOf(name);
  console.log(`eval: ${tasks.length} tasks, ${provider}, variant ${variant.name}`);
  const results = [];
  for (const task of tasks) {
    const result = await runTask(task, variant);
    results.push(result);
    const surprise = result.verdict === task.expect ? "" : `   (expected ${task.expect})`;
    console.log(`${result.verdict === "pass" ? "pass" : "FAIL"}  ${task.id}  ${result.metrics.tokens.total} tok, ${result.metrics.turns} turns, ${result.wall}s${surprise}`);
    for (const reason of result.verdict === task.expect ? [] : result.reasons) console.log(`        ${reason}`);
  }
  const run = { schema: 1, date, provider, variant: variant.name, about: variant.about, tuning: variant.tuning, commit, tasks: results, summary: summarize(results) };
  const stem = join(out, `${date}-${provider}${variant.name === "baseline" ? "" : `-${variant.name}`}`);
  writeFileSync(`${stem}.json`, JSON.stringify(run, null, 2) + "\n");
  writeFileSync(`${stem}.md`, markdown(run));
  console.log(`eval: ${run.summary.passed}/${run.summary.tasks} pass, ${run.summary.expected.met}/${run.summary.tasks} as expected; ${basename(stem)}.json and .md`);
  runs.push(run);
}
if (runs.length > 1) {
  const text = abMarkdown(runs);
  writeFileSync(join(out, `${date}-${provider}-ab-${variants.join("-")}.md`), text);
  console.log(text);
}
const surprises = runs.filter((run) => run.variant === "baseline").flatMap((run) => run.summary.expected.surprises);
process.exit(provider === "replay" && surprises.length > 0 ? 1 : 0);
