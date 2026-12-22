// The widget maker when a wait would hang it, on the replay provider (no tokens). A widget whose self-review measures
// only "verify" findings is not sent to the critic (whose recorded turn never returns) and goes straight to Keep
// (D55). A maker whose model call never returns can retry its turn, which asks the model anew, and Stop goal ends the
// goal within 5 s with agent.stopped and goal.ended journaled (D56).
// Usage: node maker-hang.mjs [build dir].
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-maker-hang-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# A project\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
const todos = [
  "```elm",
  "module Todos exposing (main)",
  "",
  "import Live",
  "import Widget",
  "",
  "",
  "main : Live.Program Int () (Widget.Widget ())",
  "main =",
  "    Live.program",
  "        { init = ( 0, Cmd.none )",
  "        , update = \\_ count -> ( count + 1, Cmd.none )",
  '        , view = \\count -> Widget.keys [ ( "Enter", () ) ] (Widget.emptyState Widget.NoData "No todos yet" ("Press Enter to add one; " ++ String.fromInt count ++ " added.") [])',
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
  "```",
];
writeFileSync(
  join(project, ".teaide/replay.json"),
  JSON.stringify({
    widgets: [
      { widget: "todo list", turns: [{ reply: todos }] },
      { widget: "stuck list", turns: [{ reply: "never", wait: "never" }, { reply: "never", wait: "never" }] },
    ],
    critiques: [{ subject: "the widget Todos, round 0", turns: [{ reply: "never", wait: "never" }] }],
  }),
);
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: ".teaide/replay.json" }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ unresponsive_minutes: 0.05 }));
const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const logged = (kind) => events().filter((event) => event.kind === kind);
const cues = () =>
  existsSync(join(project, ".teaide/replay/received.jsonl"))
    ? readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line).cue)
    : [];
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((later) => setTimeout(later, 200));
  }
};

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = new URL(await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length)))));
const socket = new WebSocket(`ws://${url.host}/ws?token=${url.searchParams.get("token")}`, { headers: { origin: url.origin } });
const problems = [];
socket.onmessage = (message) => {
  const reply = JSON.parse(String(message.data));
  if (reply.kind === "problem") problems.push(reply.payload);
};
await new Promise((opened, refused) => ((socket.onopen = opened), (socket.onerror = refused)));
const send = (kind, payload) => socket.send(JSON.stringify({ kind, payload }));
const agentOf = (goal) => logged("agent.spawned").find((event) => event.payload.goal === goal)?.payload.agent;
const goalNamed = async (words) => {
  const before = logged("goal.created").length;
  send("input.submit", { text: words });
  return until(() => logged("goal.created")[before]?.payload.goal, 15000);
};

// D55: a verify-only self-review ends at once and asks Keep; the critic is never asked
const kept = await goalNamed("Make a todo list widget");
check("the todo list goes to the widget maker", logged("goal.routed").find((event) => event.payload.goal === kept)?.payload.target?.[0] === "workspace");
const maker = await until(() => agentOf(kept), 10000);
const asked = await until(() => logged("decision.asked").find((event) => event.payload.agent === maker), 60000);
const steps = logged("agent.step").filter((event) => event.payload.agent === maker).map((event) => event.payload.description);
check("a verify-only self-review asks Keep at once", !!asked && /Keep it\?/.test(asked.payload.question), JSON.stringify({ steps, problems }));
const critiqued = logged("design.critiqued").flatMap((event) => event.payload.findings.filter((finding) => finding.check !== "accessibility").map((finding) => finding.severity));
check("the self-review measured only verify findings on the widget (the page's accessibility audit never weighs on a widget)", critiqued.length > 0 && critiqued.every((tag) => tag === "verify"), JSON.stringify(critiqued));
check("the critic is not asked of verify-only findings", !cues().some((cue) => cue.startsWith("critic: the widget")), JSON.stringify(cues()));
check("it says it is checked with no must-fix findings", /Checked: no must-fix findings/.test(asked?.payload.question ?? ""), asked?.payload.question);
if (asked) send("decision.answer", { decision: asked.payload.decision, choice: "Keep" });
check("Keep ends the goal", !!(await until(() => logged("goal.ended").find((event) => event.payload.goal === kept), 10000)));

// D56 and the maker's Retry: a model call that never returns
const stuck = await goalNamed("Make a stuck list widget");
const hung = await until(() => agentOf(stuck), 10000);
check("the stuck maker asks the model", !!(await until(() => cues().filter((cue) => cue.startsWith("widget:") && /stuck list/.test(cue)).length === 1, 10000)), JSON.stringify(cues()));
const quiet = await until(() => logged("agent.unresponsive").find((event) => event.payload.agent === hung), 20000);
check("it is reported as not responding, waiting on the model", quiet?.payload.waiting === "awaiting_model", JSON.stringify(quiet));
const refusedBefore = problems.length;
send("agent.retry", { agent: hung });
check("Retry the turn is journaled for a maker", !!(await until(() => logged("agent.retried").find((event) => event.payload.agent === hung), 5000)), JSON.stringify(problems));
check("and asks the model anew", !!(await until(() => cues().filter((cue) => cue.startsWith("widget:") && /stuck list/.test(cue)).length === 2, 5000)), JSON.stringify(cues()));
check("and is not refused", problems.length === refusedBefore, JSON.stringify(problems.slice(refusedBefore)));
const stopAt = Date.now();
send("goal.stop", { goal: stuck });
const stopped = await until(() => logged("agent.stopped").find((event) => event.payload.agent === hung), 5000);
check("Stop goal journals agent.stopped as the person's", stopped?.payload.cause === "person_stopped", JSON.stringify(stopped));
const ended = await until(() => logged("goal.ended").find((event) => event.payload.goal === stuck), 5000);
check("and the hung maker's goal ends as stopped within 5 s", ended?.payload.ending === "stopped" && Date.now() - stopAt <= 5000, JSON.stringify(ended));
check("nothing of the stopped maker is journaled after it", await new Promise((later) => setTimeout(later, 1500)).then(() => !logged("agent.step").some((event) => event.payload.agent === hung && event.seq > stopped.seq)));

socket.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
