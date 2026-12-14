// What a goal did, read from the core's journal (.teaide/log/events.jsonl): its route, tokens, turns, time, agents,
// what it asked of the person, which consents it did not need, its faults and its silent agents. Pure: events in,
// numbers out.

export const ambiguity = "The project's code";
const kept = (options) => options.length === 2 && options[0] === "Keep" && options[1] === "Discard";

export const caseOf = (variant) => (typeof variant === "string" ? variant : variant?.[0]);

export const goalOf = (events, text) => events.find((event) => event.kind === "goal.created" && event.payload.text === text)?.payload.goal ?? null;

export const ofGoal = (events, goal) => {
  const agents = new Set(events.filter((event) => event.kind === "agent.spawned" && event.payload.goal === goal).map((event) => event.payload.agent));
  const ours = (author) => caseOf(author) === "agent" && agents.has(author[1]);
  const decisions = new Set(events.filter((event) => event.kind === "decision.asked" && agents.has(event.payload.agent)).map((event) => event.payload.decision));
  const consents = new Set(
    events.filter((event) => event.kind === "consent.asked" && ours(event.payload.asker)).map((event) => event.payload.consent),
  );
  const diffs = new Set(events.filter((event) => event.kind === "diff.staged" && ours(event.payload.author)).map((event) => event.payload.diff));
  return events.filter((event) => {
    const payload = event.payload ?? {};
    return (
      payload.goal === goal ||
      agents.has(payload.agent) ||
      decisions.has(payload.decision) ||
      consents.has(payload.consent) ||
      diffs.has(payload.diff) ||
      ours(payload.asker) ||
      ours(payload.author)
    );
  });
};

export const routeOf = (events) => {
  const asked = events.find((event) => event.kind === "decision.asked" && event.payload.options.includes(ambiguity));
  const routed = events.filter((event) => event.kind === "goal.routed");
  const last = routed.at(-1);
  const target = last === undefined ? "none" : caseOf(last.payload.target) === "workspace" ? "workspace" : "project";
  const by = caseOf(last?.payload.by) ?? null;
  return asked === undefined ? { route: target, by, then: null } : { route: "ambiguous", by: "planner", then: target };
};

const expected = (consents, call) =>
  caseOf(call) === "integration_call" && consents.some((consent) => consent.integration === call[1].integration && consent.tool === call[1].tool);

const described = (call) =>
  caseOf(call) === "integration_call" ? `${call[1].integration}.${call[1].tool}` : caseOf(call) === "teagent_question" ? `question: ${String(call[1].question).slice(0, 120)}` : JSON.stringify(call);

const shortened = (text) => (text.length > 400 ? `${text.slice(0, 150)} … ${text.slice(-250)}` : text);

import { liveSeconds } from "./pace.mjs";

export const measure = ({ events, goal, consents = [], estimates = null, kind = "recorded" }) => {
  const mine = ofGoal(events, goal);
  const of = (name) => mine.filter((event) => event.kind === name);
  const created = of("goal.created")[0];
  const ended = of("goal.ended").at(-1);
  const ticks = of("budget.tick");
  const input = ticks.reduce((sum, event) => sum + event.payload.input_tokens, 0);
  const output = ticks.reduce((sum, event) => sum + event.payload.output_tokens, 0);
  const questions = of("decision.asked").filter((event) => !kept(event.payload.options));
  const asked = of("consent.asked");
  const answers = new Map(of("consent.answered").map((event) => [event.payload.consent, caseOf(event.payload.grant) ?? "unknown"]));
  const unneeded = asked.filter((event) => !expected(consents, event.payload.call));
  return {
    ending: caseOf(ended?.payload.ending) ?? "running",
    route: routeOf(mine),
    tokens: {
      input,
      output,
      total: input + output,
      kind,
      estimated: estimates === null ? null : estimates.reduce((sum, turn) => ({ input: sum.input + turn.input, output: sum.output + turn.output }), { input: 0, output: 0 }),
    },
    turns: ticks.length,
    live: estimates === null ? null : liveSeconds(estimates),
    seconds: created && ended ? Math.round((ended.ts - created.ts) * 10) / 10 : null,
    agents: of("agent.spawned").length,
    asks: { questions: questions.length, consents: asked.length, total: questions.length + asked.length },
    reviews: { diffs: of("diff.staged").length, keeps: of("decision.asked").length - questions.length },
    consents: {
      asked: asked.length,
      granted: [...answers.values()].filter((grant) => grant !== "deny").length,
      false: unneeded.length,
      calls: unneeded.map((event) => described(event.payload.call)),
    },
    faults: [
      ...of("agent.faulted").map((event) => ({ agent: event.payload.agent, fault: caseOf(event.payload.fault) ?? "unknown", detail: shortened(JSON.stringify(event.payload.fault)) })),
      ...of("agent.failed").map((event) => ({ agent: event.payload.agent, fault: "failed", detail: event.payload.reason })),
    ],
    unrecorded: of("agent.faulted")
      .map((event) => event.payload.fault?.[1]?.fault)
      .filter((fault) => ["replay_unmatched", "replay_exhausted"].includes(caseOf(fault)))
      .map(([, { cue }]) => cue),
    unresponsive: of("agent.unresponsive").length,
    merged: of("diff.merged").length,
  };
};

export const overruns = (budget, metrics) =>
  [
    metrics.tokens.total > budget.tokens ? `tokens ${metrics.tokens.total} > ${budget.tokens}` : null,
    metrics.turns > budget.turns ? `turns ${metrics.turns} > ${budget.turns}` : null,
    metrics.seconds !== null && metrics.seconds > budget.minutes * 60 ? `minutes ${(metrics.seconds / 60).toFixed(1)} > ${budget.minutes}` : null,
    metrics.asks.total > budget.asks ? `asks of the person ${metrics.asks.total} > ${budget.asks}` : null,
    metrics.consents.false > budget.falseConsents ? `false consents ${metrics.consents.false} > ${budget.falseConsents} (${metrics.consents.calls.join("; ")})` : null,
    metrics.agents > budget.agents ? `agents ${metrics.agents} > ${budget.agents}` : null,
  ].filter((line) => line !== null);
