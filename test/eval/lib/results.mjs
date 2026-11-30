// A run's numbers: each task's verdict from its checks, route and budget; the run's summary; the comparison of two runs
// as a regression table; the A/B table of variants; and the Markdown of each. Pure: results in, results and text out.
import { overruns } from "./journal.mjs";

export const verdictOf = ({ task, metrics, checks, watchdog }) => {
  const reasons = [
    ...(watchdog === "fired" ? [`the watchdog stopped it after ${task.budget.minutes} min`] : []),
    ...(metrics.route.route === task.route ? [] : [`route: expected ${task.route}, went ${metrics.route.route}${metrics.route.by ? ` (by ${metrics.route.by})` : ""}`]),
    ...checks.filter((check) => check.outcome === "fail").map((check) => `acceptance: ${check.check}: ${check.detail}`),
    ...overruns(task.budget, metrics).map((line) => `budget: ${line}`),
    ...metrics.unrecorded.map((cue) => `replay: no recorded turn for ${cue}; record this task under this variant`),
  ];
  return { verdict: reasons.length === 0 ? "pass" : "fail", reasons };
};

const add = (a, b) => (a === null || b === null ? null : { input: a.input + b.input, output: a.output + b.output });

const tally = (tasks) => ({ tasks: tasks.length, passed: tasks.filter((task) => task.verdict === "pass").length });

export const summarize = (tasks) => {
  const grouped = (key) => Object.fromEntries([...new Set(tasks.map((task) => task[key]))].sort().map((value) => [value, tally(tasks.filter((task) => task[key] === value))]));
  const sum = (pick) => tasks.reduce((total, task) => total + pick(task), 0);
  return {
    ...tally(tasks),
    failed: tasks.filter((task) => task.verdict === "fail").length,
    expected: {
      met: tasks.filter((task) => task.verdict === task.expect).length,
      surprises: tasks.filter((task) => task.verdict !== task.expect).map((task) => task.id),
    },
    routed: { right: tasks.filter((task) => task.metrics.route.route === task.route).length, of: tasks.length },
    tokens: {
      input: sum((task) => task.metrics.tokens.input),
      output: sum((task) => task.metrics.tokens.output),
      total: sum((task) => task.metrics.tokens.total),
      estimated: tasks.reduce((total, task) => add(total, task.metrics.tokens.estimated), tasks.length === 0 ? null : { input: 0, output: 0 }),
    },
    turns: sum((task) => task.metrics.turns),
    live: Math.round(sum((task) => task.metrics.live ?? 0) * 10) / 10,
    seconds: Math.round(sum((task) => task.metrics.seconds ?? 0) * 10) / 10,
    agents: sum((task) => task.metrics.agents),
    asks: sum((task) => task.metrics.asks.total),
    falseConsents: sum((task) => task.metrics.consents.false),
    faults: sum((task) => task.metrics.faults.length),
    unresponsive: sum((task) => task.metrics.unresponsive),
    unrecorded: tasks.filter((task) => task.metrics.unrecorded.length > 0).map((task) => task.id),
    diffFiles: sum((task) => task.diff.files.length),
    byKind: grouped("kind"),
    byRepo: grouped("repo"),
  };
};

export const changeOf = (before, after) =>
  before === undefined ? "added" : after === undefined ? "removed" : before.verdict === after.verdict ? "same" : after.verdict === "pass" ? "fixed" : "regressed";

const grew = (before, after, by) => before > 0 && after > before * (1 + by);

export const compare = (before, after) => {
  const ids = [...new Set([...before.tasks.map((task) => task.id), ...after.tasks.map((task) => task.id)])];
  const rows = ids.map((id) => {
    const was = before.tasks.find((task) => task.id === id);
    const now = after.tasks.find((task) => task.id === id);
    const numbers = (task) => (task === undefined ? null : { verdict: task.verdict, tokens: task.metrics.tokens.total, turns: task.metrics.turns, seconds: task.metrics.seconds ?? 0, asks: task.metrics.asks.total, agents: task.metrics.agents });
    const a = numbers(was);
    const b = numbers(now);
    const flags =
      a === null || b === null
        ? []
        : [
            ...(grew(a.tokens, b.tokens, 0.2) ? ["tokens +20%"] : []),
            ...(grew(a.turns, b.turns, 0.2) ? ["turns +20%"] : []),
            ...(b.asks > a.asks ? ["more asks"] : []),
            ...(b.agents > a.agents ? ["more agents"] : []),
          ];
    return { id, change: changeOf(was, now), before: a, after: b, flags };
  });
  return {
    before: { label: before.label ?? `${before.provider} ${before.variant}`, summary: before.summary },
    after: { label: after.label ?? `${after.provider} ${after.variant}`, summary: after.summary },
    rows,
    regressed: rows.filter((row) => row.change === "regressed").map((row) => row.id),
    fixed: rows.filter((row) => row.change === "fixed").map((row) => row.id),
  };
};

const thousands = (number) => (number === null || number === undefined ? "–" : Number(number).toLocaleString("en-US"));
const delta = (a, b) => (a === null || b === null ? "–" : b === a ? "=" : `${b > a ? "+" : ""}${thousands(b - a)}`);
const cell = (text) => String(text).replace(/\|/g, "\\|").replace(/\n/g, " ");

export const markdown = (run) => {
  const s = run.summary;
  const lines = [
    `# Evaluation: ${run.provider}, ${run.variant}, ${run.date}`,
    "",
    `TeaIDE ${run.commit}. ${s.passed} of ${s.tasks} tasks pass; ${s.expected.met} of ${s.tasks} as the baseline expects${s.expected.surprises.length > 0 ? ` (surprises: ${s.expected.surprises.join(", ")})` : ""}.`,
    `Tokens are ${run.tasks[0]?.metrics.tokens.kind ?? "recorded"}${run.provider === "replay" ? " (the replay scripts' numbers)" : ""}; the estimate is a quarter of the characters of every prompt the core built.`,
    "",
    "| | |",
    "|---|---|",
    `| Passed | ${s.passed} / ${s.tasks} |`,
    `| Routed as expected | ${s.routed.right} / ${s.routed.of} |`,
    `| Tokens (input / output) | ${thousands(s.tokens.input)} / ${thousands(s.tokens.output)} |`,
    `| Estimated from prompts (input / output) | ${s.tokens.estimated === null ? "–" : `${thousands(s.tokens.estimated.input)} / ${thousands(s.tokens.estimated.output)}`} |`,
    `| Estimated live seconds (lib/pace.mjs) | ${s.live ?? "–"} |`,
    `| Turns | ${s.turns} |`,
    `| Agents | ${s.agents} |`,
    `| Minutes | ${(s.seconds / 60).toFixed(1)} |`,
    `| Asks of the person | ${s.asks} |`,
    `| False consents | ${s.falseConsents} |`,
    `| Faults | ${s.faults} |`,
    `| Not responding | ${s.unresponsive} |`,
    `| Replay ran out (needs recording) | ${s.unrecorded.length === 0 ? "none" : s.unrecorded.join(", ")} |`,
    `| Files changed | ${s.diffFiles} |`,
    "",
    "| Kind | Passed |",
    "|---|---|",
    ...Object.entries(s.byKind).map(([kind, count]) => `| ${kind} | ${count.passed} / ${count.tasks} |`),
    "",
    "| Task | Repo | Route (expected → went) | Verdict | Expected | Tokens in / out | Estimated in | Est. live s | Turns | Agents | s | Asks | False consents | Faults | Files |",
    "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|",
    ...run.tasks.map(
      (task) =>
        `| ${task.id} | ${task.repo} | ${task.route} → ${task.metrics.route.route}${task.metrics.route.then ? ` (${task.metrics.route.then})` : ""} | ${task.verdict === "pass" ? "pass" : "**fail**"} | ${task.expect} | ${thousands(task.metrics.tokens.input)} / ${thousands(task.metrics.tokens.output)} | ${task.metrics.tokens.estimated === null ? "–" : thousands(task.metrics.tokens.estimated.input)} | ${task.metrics.live ?? "–"} | ${task.metrics.turns} | ${task.metrics.agents} | ${task.metrics.seconds ?? "–"} | ${task.metrics.asks.total} | ${task.metrics.consents.false} | ${task.metrics.faults.length} | ${task.diff.files.length} |`,
    ),
    "",
    "## Why tasks failed",
    "",
    ...(run.tasks.filter((task) => task.verdict === "fail").length === 0
      ? ["None."]
      : run.tasks
          .filter((task) => task.verdict === "fail")
          .flatMap((task) => [`- **${task.id}**${task.expect === "fail" ? ` (expected: ${task.why})` : ""}`, ...task.reasons.map((reason) => `  - ${cell(reason)}`)])),
    "",
  ];
  return lines.join("\n");
};

export const comparisonMarkdown = (comparison) => {
  const a = comparison.before.summary;
  const b = comparison.after.summary;
  return [
    `# ${comparison.before.label} → ${comparison.after.label}`,
    "",
    comparison.regressed.length > 0 ? `Regressed: ${comparison.regressed.join(", ")}.` : "No task regressed.",
    comparison.fixed.length > 0 ? `Fixed: ${comparison.fixed.join(", ")}.` : "",
    "",
    "| | Before | After | Δ |",
    "|---|---|---|---|",
    `| Passed | ${a.passed} / ${a.tasks} | ${b.passed} / ${b.tasks} | ${delta(a.passed, b.passed)} |`,
    `| Routed as expected | ${a.routed.right} | ${b.routed.right} | ${delta(a.routed.right, b.routed.right)} |`,
    `| Tokens | ${thousands(a.tokens.total)} | ${thousands(b.tokens.total)} | ${delta(a.tokens.total, b.tokens.total)} |`,
    `| Estimated input | ${thousands(a.tokens.estimated?.input ?? null)} | ${thousands(b.tokens.estimated?.input ?? null)} | ${delta(a.tokens.estimated?.input ?? null, b.tokens.estimated?.input ?? null)} |`,
    `| Turns | ${a.turns} | ${b.turns} | ${delta(a.turns, b.turns)} |`,
    `| Agents | ${a.agents} | ${b.agents} | ${delta(a.agents, b.agents)} |`,
    `| Asks | ${a.asks} | ${b.asks} | ${delta(a.asks, b.asks)} |`,
    `| False consents | ${a.falseConsents} | ${b.falseConsents} | ${delta(a.falseConsents, b.falseConsents)} |`,
    `| Faults | ${a.faults} | ${b.faults} | ${delta(a.faults, b.faults)} |`,
    "",
    "| Task | Change | Verdict | Tokens | Turns | Seconds | Flags |",
    "|---|---|---|---|---|---|---|",
    ...comparison.rows.map(
      (row) =>
        `| ${row.id} | ${row.change === "regressed" ? "**regressed**" : row.change} | ${row.before?.verdict ?? "–"} → ${row.after?.verdict ?? "–"} | ${thousands(row.before?.tokens ?? null)} → ${thousands(row.after?.tokens ?? null)} | ${row.before?.turns ?? "–"} → ${row.after?.turns ?? "–"} | ${row.before?.seconds ?? "–"} → ${row.after?.seconds ?? "–"} | ${row.flags.join(", ")} |`,
    ),
    "",
  ].join("\n");
};

export const abMarkdown = (runs) => {
  const ids = [...new Set(runs.flatMap((run) => run.tasks.map((task) => task.id)))];
  const head = `| | ${runs.map((run) => run.variant).join(" | ")} |`;
  const rule = `|---|${runs.map(() => "---").join("|")}|`;
  const row = (label, pick) => `| ${label} | ${runs.map((run) => pick(run.summary)).join(" | ")} |`;
  return [
    `# A/B: ${runs.map((run) => run.variant).join(" vs ")} (${runs[0]?.provider ?? ""})`,
    "",
    head,
    rule,
    row("Passed", (s) => `${s.passed} / ${s.tasks}`),
    row("Routed as expected", (s) => `${s.routed.right} / ${s.routed.of}`),
    row("Tokens", (s) => thousands(s.tokens.total)),
    row("Estimated input", (s) => thousands(s.tokens.estimated?.input ?? null)),
    row("Turns", (s) => s.turns),
    row("Agents", (s) => s.agents),
    row("Asks", (s) => s.asks),
    row("False consents", (s) => s.falseConsents),
    row("Faults", (s) => s.faults),
    row("Replay ran out", (s) => s.unrecorded.length),
    "",
    `| Task | ${runs.map((run) => run.variant).join(" | ")} |`,
    rule,
    ...ids.map(
      (id) =>
        `| ${id} | ${runs
          .map((run) => run.tasks.find((task) => task.id === id))
          .map((task) => (task === undefined ? "–" : `${task.verdict === "pass" ? "pass" : "**fail**"}, ${thousands(task.metrics.tokens.total)} tok, ${task.metrics.route.route}`))
          .join(" | ")} |`,
    ),
    "",
  ].join("\n");
};
