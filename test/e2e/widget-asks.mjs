// Asks for a widget on a plain repository with no widgets/ folder, on the replay provider (no tokens): "widget: …"
// (D58), "Build todomvc widget" (D62) and a widget mended by blocks of changes each take one step: the hints route them
// to the widget maker with no planner turn, the widget lands in the person's own TeaIDE, the repository stays untouched,
// nothing asks for consent, and it takes under 2 minutes. A summon word typed in that widget chat's composer ("show widgets") summons the panel as it
// does from the start prompt, and never reaches the chat's maker. A widget that runs and then stops while the maker
// reviews it is never called ready: no Keep, no card, and the chat says it did not build and why. A stub that does not
// do what was asked is sent back and never called ready either.
// Usage: node widget-asks.mjs [build dir].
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

const project = mkdtempSync(join(tmpdir(), "teaide-widget-asks-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# A plain project\n");
writeFileSync(join(project, "main.py"), "print('hello')\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
const widget = (name, title) => [
  "```elm",
  `module ${name} exposing (main)`,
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
  `        , view = \\count -> Widget.column [ Widget.emptyState Widget.NoData "${title}" ("Started " ++ String.fromInt count ++ " times") [], Widget.button "Start" () ]`,
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
  "```",
];
// A stub that only says its function is unavailable: first with nothing that can ever change it, then with a button
// whose message changes nothing, then still again. The review sends it back each time and it is never called ready.
const stub = (lines) => ["```elm", "module Converter exposing (main)", "", "import Live", "import Widget", "", "", "type Msg", "    = NoOp", "", "", ...lines, "```"];
const still = stub([
  "main : Live.Program () Msg (Widget.Widget Msg)",
  "main =",
  "    Live.program",
  "        { init = ( (), Cmd.none )",
  "        , update = \\_ model -> ( model, Cmd.none )",
  '        , view = \\_ -> Widget.emptyState Widget.NoData "Converter unavailable" "It needs a call this project does not have." []',
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
]);
const pressable = stub([
  "main : Live.Program () Msg (Widget.Widget Msg)",
  "main =",
  "    Live.program",
  "        { init = ( (), Cmd.none )",
  "        , update = \\_ model -> ( model, Cmd.none )",
  '        , view = \\_ -> Widget.column [ Widget.emptyState Widget.NoData "Converter unavailable" "It needs a call this project does not have." [], Widget.button "Convert" NoOp ]',
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
]);
const shortOfAsk = ["```json", JSON.stringify(["falls_short", { lacks: "it converts nothing: Convert changes nothing and the result is never shown", needs: "a call that converts the text, from an integration or a command the project declares" }]), "```"];
// A 2048 is driven by the maker with the arrow keys (D69), so its widget binds them and every press changes what it shows.
const played = (name) => [
  "```elm",
  `module ${name} exposing (main)`,
  "",
  "import Live",
  "import Widget",
  "",
  "",
  "main : Live.Program Int () (Widget.Widget ())",
  "main =",
  "    Live.program",
  "        { init = ( 0, Cmd.none )",
  "        , update = \\_ moves -> ( moves + 1, Cmd.none )",
  "        , view =",
  "            \\moves ->",
  "                Widget.keys [ ( \"ArrowLeft\", () ), ( \"ArrowRight\", () ), ( \"ArrowUp\", () ), ( \"ArrowDown\", () ) ]",
  "                    (Widget.emptyState Widget.NoData (\"Moves: \" ++ String.fromInt moves) \"Press an arrow key or swipe.\" [])",
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
  "```",
];
// A first draft sent bare, with no fence, that does not build, and the blocks of changes that fix it; a maker that first
// asks to see tools with a `Show:` line: the chat shows the maker's steps, never its module, its blocks or its asks.
const unbuilt = widget("Ticker", "Ticking").slice(1, -1).map((line) => line.replace("Widget.emptyState", "Widget.emptyStat"));
const mended = ["<<<<<<< SEARCH", unbuilt.find((line) => line.includes("Widget.emptyStat")), "=======", widget("Ticker", "Ticking").find((line) => line.includes("Widget.emptyState")), ">>>>>>> REPLACE"];
// A widget that builds and runs, then stops once the maker's self-review begins: its view divides by zero when an agent
// at work says "dock" (the step "Checking the widget at a dock's and a tab's size"), as a recorder stopped on its first clip.
const watcher = [
  "```elm",
  "module Watcher exposing (main)",
  "",
  "import Bus",
  "import Live",
  "import Widget",
  "",
  "",
  "main : Live.Program Int Int (Widget.Widget Int)",
  "main =",
  "    Live.program",
  "        { init = ( 1, Cmd.none )",
  "        , update = \\docked _ -> ( docked, Cmd.none )",
  "        , view = \\docked -> Widget.text (\"Agents at work, \" ++ String.fromInt (modBy docked 7))",
  "        , subscriptions = \\_ -> Bus.on Bus.agents (\\agents -> if List.any (\\agent -> String.contains \"dock\" agent.doing) agents then 0 else 1)",
  "        }",
  "```",
];
writeFileSync(
  join(project, ".teaide/replay.json"),
  JSON.stringify({
    widgets: [
      { widget: "2048", turns: [{ reply: played("Game2048") }] },
      { widget: "todomvc", turns: [{ reply: widget("Todomvc", "No todos yet") }] },
      { widget: "ticker", turns: [{ reply: unbuilt }, { reply: mended }] },
      { widget: "recorder", turns: [{ reply: "Show: Terminal.startProcess, Terminal.runCommand" }, { reply: widget("Recorder", "Ready to record") }] },
      { widget: "watcher", turns: [{ reply: watcher }] },
      { widget: "converter", turns: [{ reply: still }, { reply: pressable }, { reply: still }] },
    ],
    critiques: [{ subject: "whether the widget Converter does what the person asked", turns: [{ reply: shortOfAsk }] }],
  }),
);
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: ".teaide/replay.json" }));
const config = process.env.TEAIDE_CONFIG;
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
const answers = new Map();
socket.onmessage = (message) => {
  const reply = JSON.parse(String(message.data)).reply ?? {};
  if (reply.kind === "problem") problems.push(reply.payload);
  if (reply.kind === "tool.answered" || reply.kind === "tool.refused") answers.set(reply.payload.call, reply);
};
await new Promise((opened, refused) => ((socket.onopen = opened), (socket.onerror = refused)));
const send = (kind, payload) => socket.send(JSON.stringify({ kind, payload }));
const agentsOf = (goal) => logged("agent.spawned").filter((event) => event.payload.goal === goal).map((event) => event.payload.agent);
const submitted = async (words) => {
  const before = logged("goal.created").length;
  send("input.submit", { text: words });
  return until(() => logged("goal.created")[before]?.payload.goal, 15000);
};

// One widget ask, from words to a kept widget: what it was routed to, the cues the model got, and how long it took.
const asked = async (words, name) => {
  const began = Date.now();
  const cuesBefore = cues().length;
  const goal = await submitted(words);
  check(`“${words}” starts a goal`, !!goal, JSON.stringify(problems));
  const routed = logged("goal.routed").find((event) => event.payload.goal === goal)?.payload;
  check(`“${words}” is routed by the hints to a widget in the person's layer`, routed?.target?.[0] === "workspace" && routed.target[1].surface === "widget" && routed.target[1].place === "personal" && routed.by === "hints", JSON.stringify(routed));
  const agents = await until(() => (agentsOf(goal).length > 0 ? agentsOf(goal) : null), 10000);
  check(`“${words}” takes one step: one agent, the maker`, agents?.length === 1, JSON.stringify(agents));
  const keep = await until(() => logged("decision.asked").find((event) => agents?.includes(event.payload.agent)), 90000);
  check(`the maker asks to keep ${name}`, /Keep it\?/.test(keep?.payload.question ?? ""), JSON.stringify({ keep, problems }));
  if (keep) send("decision.answer", { decision: keep.payload.decision, choice: "Keep" });
  check(`${name}'s goal ends`, !!(await until(() => logged("goal.ended").find((event) => event.payload.goal === goal), 15000)));
  const made = logged("widget.made").find((event) => event.payload.goal === goal)?.payload;
  check(`${name} lands in the person's own TeaIDE`, !!made && !made.path.startsWith(project) && made.path.endsWith(join("widgets", `${name}.elm`)) && existsSync(join(config, "widgets", `${name}.elm`)), JSON.stringify(made));
  const asking = cues().slice(cuesBefore);
  check(`no planner turn for “${words}”, only the maker's and its critic's`, asking.length > 0 && asking.every((cue) => /^(widget|critic): /.test(cue)), JSON.stringify(asking));
  check(`“${words}” finishes in under 2 minutes`, Date.now() - began < 120000, `${Date.now() - began} ms`);
  return goal;
};

const game = await asked("widget: a 2048 game", "Game2048");
const todos = await asked("Build todomvc widget", "Todomvc");
const ticker = await asked("widget: a ticker that ticks", "Ticker");
const tickerSteps = logged("agent.step").filter((event) => agentsOf(ticker).includes(event.payload.agent)).map((event) => event.payload.description);
check("the ticker's first draft does not build and its blocks of changes mend it", tickerSteps.some((step) => /didn.t build: /.test(step)) && readFileSync(join(config, "widgets", "Ticker.elm"), "utf8").includes("Widget.emptyState "), JSON.stringify(tickerSteps));
const tickerSaid = logged("agent.message").filter((event) => agentsOf(ticker).includes(event.payload.agent)).map((event) => event.payload.text);
check("the ticker's chat shows the maker's steps and none of its module or blocks", tickerSaid.length === 0 && tickerSteps.length > 0, JSON.stringify(tickerSaid));
const recorder = await asked("widget: a voice recorder", "Recorder");
const recorderSaid = logged("agent.message").filter((event) => agentsOf(recorder).includes(event.payload.agent)).map((event) => event.payload.text);
check("the recorder's chat shows none of the maker's Show: ask", recorderSaid.length === 0 && cues().filter((cue) => /^widget: .*recorder/.test(cue)).length >= 2, JSON.stringify({ recorderSaid, cues: cues() }));
// A widget that stops running after it was built is never called ready: no Keep, no card, and the chat says it did not build and why.
const watching = await submitted("widget: a watcher of agents");
const watchers = await until(() => (agentsOf(watching).length > 0 ? agentsOf(watching) : null), 10000);
const stopped = await until(() => logged("agent.failed").find((event) => watchers?.includes(event.payload.agent)), 120000);
check("a widget that stops running once its review begins ends as not built, with why", /didn.t build/.test(stopped?.payload.reason ?? "") && /division by zero/.test(stopped?.payload.reason ?? ""), JSON.stringify({ stopped, problems }));
check("it is never offered to keep", !logged("decision.asked").some((event) => watchers?.includes(event.payload.agent)), JSON.stringify(logged("decision.asked").map((event) => event.payload.question)));
check("no step says it kept the version with the fewest findings", !logged("agent.step").some((event) => watchers?.includes(event.payload.agent) && /fewest findings/.test(event.payload.description)));
send("tool.call", { call: "watcher-chat", integration: "agents", tool: "chat", arguments: { goal: watching } });
const watcherChat = JSON.stringify((await until(() => answers.get("watcher-chat"), 10000)) ?? null);
check("its chat says it didn't build and shows no ready card", /didn.t build/.test(watcherChat) && !/chat_made|is ready/.test(watcherChat), watcherChat.slice(0, 600));
// A stub that does not do what was asked is sent back by the review and never called ready: no Keep, no card, nothing
// kept, and the chat says plainly what it lacks and what would make it possible.
const converting = await submitted("widget: a converter, text on the left and the converted text on the right");
const converters = await until(() => (agentsOf(converting).length > 0 ? agentsOf(converting) : null), 10000);
const fellShort = await until(() => logged("agent.failed").find((event) => converters?.includes(event.payload.agent)), 120000);
check("a stub that does not do the ask ends as not done, with what it lacks and what would make it possible", /does not do what you asked/.test(fellShort?.payload.reason ?? "") && /What would make it possible/.test(fellShort?.payload.reason ?? "") && /Nothing of it was kept/.test(fellShort?.payload.reason ?? ""), JSON.stringify({ fellShort, problems }));
const converterSteps = logged("agent.step").filter((event) => converters?.includes(event.payload.agent)).map((event) => event.payload.description);
check("the review sends the stub back twice, once by its stillness and once by the judge", converterSteps.filter((step) => /^Must fix: it does not do what you asked: /.test(step)).length === 2 && converterSteps.some((step) => /converts nothing/.test(step)), JSON.stringify(converterSteps));
const sentBack = readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)).filter((received) => /^widget: .*converter/.test(received.cue)).map((received) => received.last);
check("the maker's second and third turns carry the judge's words", sentBack.length === 3 && sentBack.slice(1).every((last) => /does not do what they asked/.test(last)), JSON.stringify(sentBack));
check("the stub is never offered to keep, never announced and not left in the widgets folder", !logged("decision.asked").some((event) => converters?.includes(event.payload.agent)) && !logged("widget.made").some((event) => event.payload.goal === converting) && !existsSync(join(config, "widgets", "Converter.elm")), JSON.stringify(logged("decision.asked").map((event) => event.payload.question)));
send("tool.call", { call: "converter-chat", integration: "agents", tool: "chat", arguments: { goal: converting } });
const converterChat = JSON.stringify((await until(() => answers.get("converter-chat"), 10000)) ?? null);
check("its chat says it does not do what was asked and shows no ready card", /does not do what you asked/.test(converterChat) && !/chat_made|is ready|Keep it/.test(converterChat), converterChat.slice(0, 600));
check("no chat message holds a block of changes", !logged("agent.message").some((event) => event.payload.text.includes("<<<<<<< SEARCH")), JSON.stringify(logged("agent.message").map((event) => event.payload.text)));

check("the repository has no widgets/ folder", !existsSync(join(project, "widgets")));
check("the repository is untouched", repo("status", "--porcelain") === "", repo("status", "--porcelain"));
check("the repository has no new commit or branch", repo("rev-list", "--count", "--all") === "1" && repo("branch", "--list").split("\n").length === 1, repo("branch", "--list"));
check("nothing asked for consent", logged("consent.asked").length === 0, JSON.stringify(logged("consent.asked")));

// D62 (a): a summon word typed in a widget chat's composer summons the panel and never reaches the chat's maker
const cuesBefore = cues().length;
const goalsBefore = logged("goal.created").length;
send("tool.call", { call: "summon-1", integration: "agents", tool: "send", arguments: { goal: todos, text: "show widgets" } });
const answered = await until(() => answers.get("summon-1"), 10000);
const started = answered?.payload?.result?.started?.goal;
check("“show widgets” in the widget chat starts nothing in that chat", answered?.kind === "tool.answered" && !!started && started !== todos, JSON.stringify(answered));
const arranged = await until(() => logged("goal.arranged").find((event) => event.payload.goal === started), 10000);
check("it summons the Widgets panel at once, as from the start prompt", arranged?.payload.ops?.[0]?.[0] === "place" && arranged.payload.ops[0][1].view === "widgets", JSON.stringify(arranged?.payload));
check("by the hints, with no model turn", logged("goal.routed").find((event) => event.payload.goal === started)?.payload?.target?.[1]?.surface === "arrangement" && cues().length === cuesBefore, JSON.stringify(cues().slice(cuesBefore)));
check("the chat's maker gets no new turn and no new agent", agentsOf(todos).length === 1 && !logged("goal.followed").some((event) => event.payload.goal === todos), JSON.stringify(agentsOf(todos)));
check("one goal for the summon", logged("goal.created").length === goalsBefore + 1);

// The same words from the start prompt
const fromStart = await submitted("show widgets");
const startArranged = await until(() => logged("goal.arranged").find((event) => event.payload.goal === fromStart), 10000);
check("“show widgets” from the start prompt summons the same panel", startArranged?.payload.ops?.[0]?.view === arranged?.payload.ops?.[0]?.view, JSON.stringify(startArranged?.payload));
check("the first widget's chat was never touched by the summon", agentsOf(game).length === 1);

socket.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
