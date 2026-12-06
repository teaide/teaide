// D109 on the replay provider (no tokens): follow-ups typed into an old widget goal. A widget made from the SQLite
// goal (ShopTables) is kept; then, in that goal's chat:
// - "сделай виджет с летающими частицами…" makes a new widget with its own name and file, its brief holds the ask alone
//   (nothing of the SQLite goal), it moves on Widget.onFrame: open, its frame count grows; hidden, it stands still;
// - "сделай виджет который рисует треугольник…", answered with a module named ShopTables, makes a new file under a
//   name from the ask, and ShopTables.elm stays byte for byte as it was;
// - "какой последний виджет был сделан" goes to Ask: a thread starts, and the goal gets no turn.
// Usage: node widget-follow.mjs [build dir].
import { chromium } from "playwright-core";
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

const scratch = mkdtempSync(join(tmpdir(), "teaide-widget-follow-"));
const project = join(scratch, "project");
const config = join(scratch, "config");
mkdirSync(project);
mkdirSync(config);
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# A shop\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });

const fenced = (lines) => ["```elm", ...lines, "```"];
const tables = fenced([
  "module ShopTables exposing (main)",
  "",
  "import Live",
  "import Widget",
  "",
  "",
  "main : Live.Program () () (Widget.Widget ())",
  "main =",
  "    Live.program",
  "        { init = ( (), Cmd.none )",
  "        , update = \\_ model -> ( model, Cmd.none )",
  '        , view = \\_ -> Widget.emptyState Widget.NoData "No tables yet" "Open a database to list its tables." []',
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
]);
const particles = fenced([
  "module Particles exposing (main)",
  "",
  "import Canvas",
  "import Live",
  "import Widget",
  "",
  "",
  "type Msg",
  "    = Frame",
  "",
  "",
  "main : Live.Program Int Msg (Widget.Widget Msg)",
  "main =",
  "    Live.program",
  "        { init = ( 0, Cmd.none )",
  "        , update = \\_ frames -> ( frames + 1, Cmd.none )",
  "        , view = view",
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
  "",
  "",
  "view : Int -> Widget.Widget Msg",
  "view frames =",
  "    Widget.onFrame Frame",
  "        (Widget.column",
  '            [ Widget.heading ("Frames " ++ String.fromInt frames)',
  "            , Widget.drawing (Canvas.draw { width = 240, height = 160 } (List.map (dot frames) (List.range 0 11)))",
  "            ]",
  "        )",
  "",
  "",
  "dot : Int -> Int -> Canvas.Shape",
  "dot frames index =",
  "    Canvas.Path",
  "        { segments = [ Canvas.Arc { x = toFloat (modBy 220 (frames * 3 + index * 19)) + 10, y = toFloat (modBy 140 (frames * 2 + index * 23)) + 10, radius = 3, from = 0, to = 6.283 } ]",
  "        , fill = Just { red = 0.06, green = 0.38, blue = 0.99, alpha = 1 }",
  "        , stroke = Nothing",
  "        }",
]);
const triangle = fenced([
  "module ShopTables exposing (main)",
  "",
  "import Canvas",
  "import Live",
  "import Widget",
  "",
  "",
  "main : Live.Program () () (Widget.Widget ())",
  "main =",
  "    Live.program",
  "        { init = ( (), Cmd.none )",
  "        , update = \\_ model -> ( model, Cmd.none )",
  "        , view =",
  "            \\_ ->",
  "                Widget.column",
  '                    [ Widget.heading "Triangle"',
  "                    , Widget.drawing",
  "                        (Canvas.draw { width = 200, height = 160 }",
  "                            [ Canvas.Path { segments = [ Canvas.MoveTo 100 10, Canvas.LineTo 190 150, Canvas.LineTo 10 150, Canvas.Close ], fill = Just { red = 0.06, green = 0.38, blue = 0.99, alpha = 1 }, stroke = Nothing } ]",
  "                        )",
  "                    ]",
  "        , subscriptions = \\_ -> Sub.none",
  "        }",
]);
writeFileSync(
  join(project, ".teaide/replay.json"),
  JSON.stringify({
    widgets: [
      { widget: "SQLite", turns: [{ reply: tables }] },
      { widget: "частицами", turns: [{ reply: particles }] },
      { widget: "треугольник", turns: [{ reply: triangle }] },
    ],
  }),
);
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: ".teaide/replay.json" }));

const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const logged = (kind) => events().filter((event) => event.kind === kind);
const received = () =>
  existsSync(join(project, ".teaide/replay/received.jsonl"))
    ? readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((later) => setTimeout(later, 200));
  }
};

const env = { ...process.env, TEAIDE_CONFIG: config, TEAIDE_TRUST: "yes", TEAIDE_KEYCHAIN: "off" };
const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"], env });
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
let calls = 0;
const followUp = async (goal, text) => {
  const call = `follow-${++calls}`;
  send("tool.call", { call, integration: "agents", tool: "send", arguments: { goal, text } });
  return until(() => answers.get(call), 15000);
};
const kept = async (agents, name) => {
  const keep = await until(() => logged("decision.asked").find((event) => agents.includes(event.payload.agent)), 90000);
  check(`the maker asks to keep ${name}`, /Keep it\?/.test(keep?.payload.question ?? ""), JSON.stringify({ keep, problems }));
  if (keep) send("decision.answer", { decision: keep.payload.decision, choice: "Keep" });
  return keep;
};
const agentsOf = (goal) => logged("agent.spawned").filter((event) => event.payload.goal === goal).map((event) => event.payload.agent);
const tablesFile = join(config, "widgets", "ShopTables.elm");

// The old goal: a widget from the SQLite ask, kept
const before = logged("goal.created").length;
send("input.submit", { text: "widget: a widget that connects to a local SQLite database and shows its tables" });
const goal = await until(() => logged("goal.created")[before]?.payload.goal, 15000);
check("the SQLite ask starts a goal", !!goal, JSON.stringify(problems));
await until(() => agentsOf(goal).length > 0, 10000);
await kept(agentsOf(goal), "ShopTables");
check("ShopTables is kept in the person's widgets", !!(await until(() => existsSync(tablesFile) && logged("goal.ended").some((event) => event.payload.goal === goal), 20000)));
check("the maker agent carries the role Widget maker", logged("agent.spawned").find((event) => event.payload.goal === goal)?.payload.role?.tag === "widget_maker", JSON.stringify(logged("agent.spawned")[0]?.payload));
const tablesBytes = existsSync(tablesFile) ? readFileSync(tablesFile) : Buffer.alloc(0);
const ended = () => logged("goal.ended").filter((event) => event.payload.goal === goal).length;

// 1. Particles, typed into the old goal's chat
const particlesAsk = "сделай виджет с летающими частицами, которые разлетаются от курсора";
let endedBefore = ended();
let agentsBefore = agentsOf(goal).length;
const particlesAnswer = await followUp(goal, particlesAsk);
check("the particles ask follows up the goal", !!particlesAnswer?.payload?.result?.followed, JSON.stringify(particlesAnswer));
const particlesAim = await until(() => logged("widget.aimed").find((event) => event.payload.goal === goal && /ask for one/.test(event.payload.reason)), 15000);
check("it is aimed at a new widget by its words, with no model", particlesAim?.payload.aim?.tag === "new" && particlesAim?.payload.by?.tag === "words", JSON.stringify(logged("widget.aimed")));
await until(() => agentsOf(goal).length > agentsBefore, 10000);
await kept(agentsOf(goal).slice(agentsBefore), "Particles");
await until(() => ended() > endedBefore, 20000);
const particlesMade = logged("widget.made").find((event) => event.payload.widget === "Particles")?.payload;
check("Particles lands in its own file", !!particlesMade && existsSync(join(config, "widgets", "Particles.elm")), JSON.stringify(logged("widget.made").map((event) => event.payload.widget)));
const particlesPrompt = received().find((line) => (line.cue ?? "").startsWith("widget: " + particlesAsk))?.prompt ?? "";
check("the maker's brief holds the ask alone, nothing of the SQLite goal", particlesPrompt.includes(particlesAsk) && !/SQLite/.test(particlesPrompt.split("The person asks:").slice(1).join("")), particlesPrompt.slice(-400));
check("ShopTables.elm is untouched", existsSync(tablesFile) && Buffer.compare(readFileSync(tablesFile), tablesBytes) === 0);

// It animates while it is shown, and stands still while it is hidden
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
try {
  const page = await browser.newPage({ viewport: { width: 1280, height: 900 } });
  page.on("pageerror", (error) => errors.push(String(error)));
  const address = new URL(url);
  address.searchParams.set("workspace", "classic-ide");
  address.searchParams.set("alone", "Particles");
  await page.goto(address.toString());
  const frames = () => page.evaluate(() => Number((/Frames (\d+)/.exec(document.body.innerText) ?? [])[1] ?? -1));
  const first = await until(async () => ((await frames()) >= 0 ? await frames() : null), 60000);
  check("the particles widget draws in the shell, inside its ticker", first !== null && (await page.locator("x-ticker x-drawing").count()) === 1, String(first));
  await page.waitForTimeout(1500);
  const later = await frames();
  check("shown, it moves: its frame count grows on the clock", later > (first ?? 0) + 3, `${first} → ${later}`);
  check("never faster than the 33 ms bound", later - (first ?? 0) <= Math.ceil(1500 / 33) + 2, `${first} → ${later}`);
  await page.evaluate(() => document.querySelector("x-ticker").parentElement.style.setProperty("display", "none"));
  await page.waitForTimeout(400);
  const hidden = await frames();
  await page.waitForTimeout(1200);
  check("hidden, it stands still: no ticks while it is off screen", (await frames()) === hidden, `${hidden} → ${await frames()}`);
  await page.evaluate(() => document.querySelector("x-ticker").parentElement.style.removeProperty("display"));
  await page.waitForTimeout(1200);
  check("shown again, it moves again", (await frames()) > hidden, `${hidden} → ${await frames()}`);
  await page.close();
} finally {
  await browser.close();
}
check("no page errors", errors.length === 0, errors.join("; "));

// 2. A triangle, answered with a module named ShopTables
const triangleAsk = "сделай виджет который рисует треугольник на канвасе";
endedBefore = ended();
agentsBefore = agentsOf(goal).length;
const madeBefore = logged("widget.made").length;
const triangleAnswer = await followUp(goal, triangleAsk);
check("the triangle ask follows up the goal", !!triangleAnswer?.payload?.result?.followed, JSON.stringify(triangleAnswer));
await until(() => agentsOf(goal).length > agentsBefore, 10000);
await kept(agentsOf(goal).slice(agentsBefore), "the triangle");
await until(() => ended() > endedBefore, 20000);
const triangleMade = logged("widget.made").slice(madeBefore)[0]?.payload;
check(
  "the triangle is a new widget in a file of its own, named from the ask, though the model called it ShopTables",
  !!triangleMade && triangleMade.widget !== "ShopTables" && triangleMade.previous === null && existsSync(triangleMade.path) && /^module Risuet/.test(readFileSync(triangleMade.path, "utf8")),
  JSON.stringify(triangleMade),
);
check("ShopTables.elm is still byte for byte as it was kept", existsSync(tablesFile) && Buffer.compare(readFileSync(tablesFile), tablesBytes) === 0);

// 3. A question goes to Ask, not to the goal
const turnsBefore = logged("goal.followed").filter((event) => event.payload.goal === goal).length;
const question = await followUp(goal, "какой последний виджет был сделан");
check("the question starts an Ask thread", !!question?.payload?.result?.questioned?.thread, JSON.stringify(question));
await new Promise((later) => setTimeout(later, 1000));
check("the goal gets no turn of it", logged("goal.followed").filter((event) => event.payload.goal === goal).length === turnsBefore, JSON.stringify(logged("goal.followed").map((event) => event.payload.text)));
check("no widget is made of it", logged("widget.made").length === madeBefore + 1);

socket.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
