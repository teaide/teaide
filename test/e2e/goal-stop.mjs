// Stop goal on a goal whose planned part is working, on the replay provider (no tokens): goal.stop stops the part's
// running agent within 5 s, the stop is the person's, and the goal ends as stopped, never as completed; stopping a
// goal's only part with agent.stop ends it as stopped too.
// Usage: node goal-stop.mjs [build dir].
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

const project = mkdtempSync(join(tmpdir(), "teaide-goal-stop-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
mkdirSync(join(project, "src"));
writeFileSync(join(project, "README.md"), "# A project\n");
writeFileSync(join(project, "src/cli.ml"), 'let () = print_endline "hello"\n');
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
const goalOf = (named, part) => ({
  goal: named,
  planner: [
    {
      reply: [
        "Finding the command line first.",
        "",
        "```elm",
        "module Main exposing (main)",
        "",
        "import Agent exposing (..)",
        "",
        "",
        "main : Task String String",
        "main =",
        '    grep { pattern = "print_endline", glob = "src/**" }',
        '        |> map (\\found -> String.join "\\n" (List.map .path found))',
        "```",
      ],
    },
    { reply: ["One part: the command line.", "", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Command line", brief: `Add the flag to ${part}` }] }), "```"] },
  ],
  parts: [{ part, turns: [{ reply: "never", wait: "never" }] }],
});
writeFileSync(join(project, ".teaide/replay.json"), JSON.stringify({ goals: [goalOf("TypeScript flag", "src/cli.ml"), goalOf("JSON flag", "the JSON option")] }));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: ".teaide/replay.json" }));
const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const logged = (kind) => events().filter((event) => event.kind === kind);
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
process.on("exit", () => child.kill());
const url = new URL(await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length)))));
const socket = new WebSocket(`ws://${url.host}/ws?token=${url.searchParams.get("token")}`, { headers: { origin: url.origin } });
const problems = [];
socket.onmessage = (message) => {
  const reply = JSON.parse(String(message.data));
  if (reply.kind === "problem") problems.push(reply.payload);
};
await new Promise((opened, refused) => ((socket.onopen = opened), (socket.onerror = refused)));
const send = (kind, payload) => socket.send(JSON.stringify({ kind, payload }));
const partOf = (goal) => until(() => logged("agent.spawned").find((event) => event.payload.goal === goal && event.payload.parent)?.payload.agent, 30000);

send("input.submit", { text: "Add a TypeScript flag to the command line" });
const goal = await until(() => logged("goal.created")[0]?.payload.goal, 15000);
check("the order starts a goal", !!goal);
const part = await partOf(goal);
check("its planned part starts working", !!part, JSON.stringify(logged("agent.spawned").map((event) => event.payload)));
await new Promise((later) => setTimeout(later, 1000));
const stopAt = Date.now();
send("goal.stop", { goal });
const stopped = await until(() => logged("agent.stopped").find((event) => event.payload.agent === part), 5000);
check("goal.stop stops the part's running agent, as the person's", stopped?.payload.cause?.tag === "person_stopped", JSON.stringify({ stopped, problems }));
const ended = await until(() => logged("goal.ended").find((event) => event.payload.goal === goal), 5000);
check("and the goal ends as stopped within 5 s", ended?.payload.ending?.tag === "stopped" && Date.now() - stopAt <= 5000, JSON.stringify(ended));
check("goal.stop is not refused", problems.length === 0, JSON.stringify(problems));

send("input.submit", { text: "Add a JSON flag to the command line" });
const second = await until(() => logged("goal.created")[1]?.payload.goal, 15000);
const only = await partOf(second);
check("a second goal's only part starts working", !!only);
await new Promise((later) => setTimeout(later, 1000));
send("agent.stop", { agent: only });
const after = await until(() => logged("goal.ended").find((event) => event.payload.goal === second), 10000);
check("stopping its only part ends the goal as stopped, not completed", after?.payload.ending?.tag === "stopped", JSON.stringify(after));

socket.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
