// An evaluation task as its JSON file says it, parsed once: every field is checked here and the rest of the harness
// works with the refined task. A file that does not parse gives every problem it has, never a half-read task.

export const repos = ["sqlgg", "taxonomy", "dream"];
export const kinds = ["workspace", "code_change", "ambiguous", "no_work", "outside"];
export const routes = ["workspace", "project", "ambiguous", "none"];
export const outcomes = ["pass", "fail"];
export const grants = ["once", "deny"];
export const places = ["result", "project"];

const text = (value) => typeof value === "string" && value.trim() !== "";
const whole = (value) => Number.isInteger(value) && value >= 0;
const texts = (value) => Array.isArray(value) && value.every(text);

export const parseCheck = (json) => {
  if (json === null || typeof json !== "object" || Array.isArray(json)) return { problem: "a check is an object" };
  const keys = Object.keys(json);
  const only = (...allowed) => keys.filter((key) => !allowed.includes(key));
  const extra = (...allowed) => (only(...allowed).length > 0 ? { problem: `unknown fields ${only(...allowed).join(", ")}` } : null);
  if ("command" in json) {
    const place = json.in ?? "result";
    if (!text(json.command)) return { problem: "command: a command line" };
    if (!places.includes(place)) return { problem: `in: one of ${places.join(", ")}` };
    return extra("command", "in") ?? { tag: "command", run: json.command, place };
  }
  if ("file" in json) {
    const contains = json.contains ?? [];
    const lacks = json.lacks ?? [];
    if (!text(json.file) || json.file.startsWith("/") || json.file.split("/").includes("..")) return { problem: "file: a path inside the repository" };
    if (!texts(contains) || !texts(lacks)) return { problem: "contains and lacks: lists of text" };
    return extra("file", "contains", "lacks") ?? { tag: "file", path: json.file, contains, lacks };
  }
  if ("absent" in json) {
    if (!text(json.absent) || json.absent.startsWith("/") || json.absent.split("/").includes("..")) return { problem: "absent: a path inside the repository" };
    return extra("absent") ?? { tag: "absent", path: json.absent };
  }
  if ("widget" in json) {
    const trial = json.trial ?? "fine";
    if (!text(json.widget) || !/^[A-Z][A-Za-z0-9]*$/.test(json.widget)) return { problem: "widget: a module name" };
    if (!["fine", "any"].includes(trial)) return { problem: "trial: fine or any" };
    return extra("widget", "trial") ?? { tag: "widget", name: json.widget, trial };
  }
  if ("no_widget" in json) {
    if (json.no_widget !== "made") return { problem: 'no_widget: "made"' };
    return extra("no_widget") ?? { tag: "no_widget" };
  }
  if ("diff" in json) {
    const diff = json.diff;
    if (diff === null || typeof diff !== "object") return { problem: "diff: { within, max_files }" };
    const within = diff.within ?? [];
    if (!texts(within) || within.length === 0) return { problem: "diff.within: the paths the change may touch" };
    if (diff.max_files !== undefined && !(whole(diff.max_files) && diff.max_files > 0)) return { problem: "diff.max_files: a positive count" };
    const unknown = Object.keys(diff).filter((key) => !["within", "max_files"].includes(key));
    if (unknown.length > 0) return { problem: `diff: unknown fields ${unknown.join(", ")}` };
    return extra("diff") ?? { tag: "diff", within, maxFiles: diff.max_files ?? null };
  }
  if ("repository" in json) {
    if (json.repository !== "untouched") return { problem: 'repository: "untouched"' };
    return extra("repository") ?? { tag: "untouched" };
  }
  if ("ended" in json) {
    if (!text(json.ended)) return { problem: "ended: a goal ending such as completed or no_work" };
    return extra("ended") ?? { tag: "ended", ending: json.ended };
  }
  if ("journal" in json) {
    const contains = json.contains ?? "";
    if (!text(json.journal) || !/^[a-z]+\.[a-z_]+$/.test(json.journal)) return { problem: "journal: an event kind such as goal.arranged" };
    if (typeof contains !== "string") return { problem: "contains: text" };
    return extra("journal", "contains") ?? { tag: "journal", kind: json.journal, contains };
  }
  return { problem: `a check is one of command, file, absent, widget, no_widget, diff, repository, ended, journal; got ${keys.join(", ") || "nothing"}` };
};

const parseBudget = (json) => {
  const problems = [];
  const fields = { tokens: "tokens", turns: "turns", minutes: "minutes", asks: "asks", false_consents: "falseConsents", agents: "agents" };
  if (json === null || typeof json !== "object") return { problems: ["budget: an object"] };
  const budget = {};
  for (const [key, name] of Object.entries(fields)) {
    const value = json[key];
    if (key === "minutes" ? !(typeof value === "number" && value > 0) : !whole(value)) problems.push(`budget.${key}: ${key === "minutes" ? "a positive number" : "a count"}`);
    else budget[name] = value;
  }
  const unknown = Object.keys(json).filter((key) => !(key in fields));
  if (unknown.length > 0) problems.push(`budget: unknown fields ${unknown.join(", ")}`);
  return problems.length > 0 ? { problems } : { budget };
};

const parsePolicy = (json) => {
  const policy = json ?? {};
  const problems = [];
  const decisions = policy.decisions ?? [];
  if (!Array.isArray(decisions) || !decisions.every((rule) => rule && typeof rule.when === "string" && text(rule.choose)))
    problems.push("policy.decisions: a list of { when: a pattern of the question, choose: the answer }");
  else
    for (const rule of decisions)
      try {
        new RegExp(rule.when, "i");
      } catch {
        problems.push(`policy.decisions: ${JSON.stringify(rule.when)} is no pattern`);
      }
  const consents = policy.consents ?? "deny";
  if (!grants.includes(consents)) problems.push(`policy.consents: one of ${grants.join(", ")}`);
  const diffs = policy.diffs ?? "accept";
  if (!(diffs === "accept" || (diffs && typeof diffs.return === "string" && diffs.return.trim() !== "")))
    problems.push('policy.diffs: "accept" or { return: the note, once, then accept }');
  return problems.length > 0
    ? { problems }
    : {
        policy: {
          decisions: decisions.map((rule) => ({ when: rule.when, choose: rule.choose })),
          consents,
          diffs: diffs === "accept" ? { tag: "accept" } : { tag: "return_once", note: diffs.return },
        },
      };
};

const parseConsent = (json) =>
  json && text(json.integration) && text(json.tool) && Object.keys(json).every((key) => ["integration", "tool"].includes(key))
    ? { consent: { integration: json.integration, tool: json.tool } }
    : { problem: "consents: a list of { integration, tool } the task needs the person's yes for" };

export const parseTask = (json, file = "the task") => {
  const problems = [];
  const at = (problem) => problems.push(`${file}: ${problem}`);
  if (json === null || typeof json !== "object" || Array.isArray(json)) return { problems: [`${file}: a task is an object`] };
  const known = ["id", "title", "repo", "commit", "prompt", "kind", "route", "acceptance", "budget", "policy", "consents", "integrations", "world", "expect", "why"];
  for (const key of Object.keys(json)) if (!known.includes(key)) at(`unknown field ${key}`);
  if (!(text(json.id) && /^[a-z0-9][a-z0-9-]*$/.test(json.id))) at("id: lower-case words joined by -");
  if (!text(json.title)) at("title: a short line");
  if (!repos.includes(json.repo)) at(`repo: one of ${repos.join(", ")}`);
  if (!(text(json.commit) && /^([0-9a-f]{7,40}|fixture-[0-9]+)$/.test(json.commit))) at("commit: the repository's commit, or fixture-<version>");
  if (!text(json.prompt)) at("prompt: what the person types");
  if (!kinds.includes(json.kind)) at(`kind: one of ${kinds.join(", ")}`);
  if (!routes.includes(json.route)) at(`route: one of ${routes.join(", ")}`);
  if (!outcomes.includes(json.expect ?? "pass")) at(`expect: one of ${outcomes.join(", ")}`);
  if ((json.expect ?? "pass") === "fail" && !text(json.why)) at("why: an expected failure says what it shows");
  const checks = Array.isArray(json.acceptance) ? json.acceptance.map(parseCheck) : [];
  if (!Array.isArray(json.acceptance) || json.acceptance.length === 0) at("acceptance: at least one check");
  checks.forEach((check, index) => check.problem && at(`acceptance[${index}]: ${check.problem}`));
  const budget = parseBudget(json.budget);
  (budget.problems ?? []).forEach(at);
  const policy = parsePolicy(json.policy);
  (policy.problems ?? []).forEach(at);
  const consents = (Array.isArray(json.consents ?? []) ? json.consents ?? [] : [null]).map(parseConsent);
  consents.forEach((consent) => consent.problem && at(consent.problem));
  const integrations = json.integrations ?? ["workspace", "git", "terminal"];
  if (!texts(integrations)) at("integrations: the integrations the task turns on");
  if (json.world !== undefined && !["kaiten", "taxonomy", "dream"].includes(json.world)) at("world: kaiten, taxonomy or dream");
  if (problems.length > 0) return { problems };
  return {
    task: {
      id: json.id,
      title: json.title,
      repo: json.repo,
      commit: json.commit,
      prompt: json.prompt,
      kind: json.kind,
      route: json.route,
      acceptance: checks,
      budget: budget.budget,
      policy: policy.policy,
      consents: consents.map((consent) => consent.consent),
      integrations,
      world: json.world ?? "kaiten",
      expect: json.expect ?? "pass",
      why: json.why ?? "",
    },
  };
};

export const decide = (policy, question, options) => {
  const rule = policy.decisions.find((rule) => new RegExp(rule.when, "i").test(question) && options.includes(rule.choose));
  return rule === undefined ? { choice: options[0], by: "fallback" } : { choice: rule.choose, by: "policy" };
};
