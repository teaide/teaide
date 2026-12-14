// The words an agent's prompt spends, by section: a core on a small fixture project with the catalog's default
// integrations, a goal, and a stand-in model (the "command" provider) that keeps every prompt it is given and answers
// with a one-task plan, then "I changed no file." No tokens are spent.
//
//   node test/eval/prompt-words.mjs [build dir] [scratch dir]
import "../e2e/lifetime.mjs";
import { spawn, execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { chmodSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = resolve(fileURLToPath(new URL("../..", import.meta.url)));
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const scratch = resolve(process.argv[3] ?? mkdtempSync(join(tmpdir(), "teaide-words-")));
const project = join(scratch, "fixture");
const prompts = join(scratch, "prompts");
const model = join(scratch, "model.mjs");
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

mkdirSync(join(project, "lib"), { recursive: true });
mkdirSync(join(project, ".teaide"), { recursive: true });
mkdirSync(prompts, { recursive: true });
writeFileSync(join(project, "dune-project"), "(lang dune 3.0)\n");
writeFileSync(join(project, "lib/dune"), "(library (name hello))\n");
writeFileSync(join(project, "lib/hello.ml"), 'let name = "world"\n');
const git = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
git("init", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
git("add", "-A");
git("commit", "-m", "Fixture");
writeFileSync(
  model,
  `#!/usr/bin/env node
import { readFileSync, readdirSync, writeFileSync } from "node:fs";
const prompt = readFileSync(0, "utf8");
writeFileSync(${JSON.stringify(prompts)} + "/" + String(readdirSync(${JSON.stringify(prompts)}).length).padStart(3, "0") + ".txt", prompt);
const plan = { target: "project", tasks: [{ title: "Greeting", brief: "Add a greet function to lib/hello.ml." }] };
process.stdout.write(prompt.includes("Plan this goal") ? "Planning.\\n\\n\`\`\`json\\n" + JSON.stringify(plan) + "\\n\`\`\`" : prompt.includes("Your task, part of the goal") ? "I changed no file." : "project");
`,
);
chmodSync(model, 0o755);
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "command", command: model }));

const env = {
  ...process.env,
  TMPDIR: scratch,
  TEAIDE_HOME: join(scratch, "home"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: join(scratch, "projects"),
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const child = spawn(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs"), "--safe"], {
  stdio: ["ignore", "pipe", "pipe"],
  env,
  detached: true,
});
const url = await Promise.race([
  new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length)))),
  sleep(90000).then(() => null),
]);
if (url === null) throw new Error("the core did not start");
const address = new URL(url);
const socket = new WebSocket(`ws://${address.host}/ws?token=${address.searchParams.get("token")}`, { headers: { Origin: address.origin } });
await new Promise((opened, broke) => {
  socket.onopen = opened;
  socket.onerror = () => broke(new Error("the core's socket did not open"));
});
await sleep(8000);
socket.send(JSON.stringify({ kind: "tool.call", payload: { call: "words-1", integration: "agents", tool: "start_goal", arguments: { text: "Add a greeting function" } } }));
const part = () => readdirSync(prompts).map((name) => readFileSync(join(prompts, name), "utf8")).find((text) => text.includes("Your task, part of the goal"));
for (let waited = 0; part() === undefined && waited < 120; waited++) await sleep(1000);
socket.close();
try {
  process.kill(-child.pid, "SIGKILL");
} catch {}

const words = (text) => text.split(/\s+/).filter(Boolean).length;
const counted = (text) => {
  const at = (marker) => text.indexOf(marker);
  const teagent = at("You are teagent, a coding agent.");
  const modules = at("## The modules");
  const examples = at("The examples below show the style only.");
  const task = [at("Your task, part of the goal"), at("Plan this goal")].filter((index) => index >= 0).sort((a, b) => a - b)[0] ?? text.length;
  const shell = at("## From a shell");
  const handles = at("## Handles");
  return {
    "repository map": words(text.slice(0, teagent)),
    "teagent instructions": words(text.slice(teagent, modules)),
    "  of which From a shell": shell >= 0 ? words(text.slice(shell, handles >= 0 ? handles : modules)) : 0,
    "module signatures": words(text.slice(modules, examples)),
    "examples and briefing": words(text.slice(examples, task)),
    "TeaIDE task text": words(text.slice(task)),
    total: words(text),
  };
};
const planner = readdirSync(prompts).map((name) => readFileSync(join(prompts, name), "utf8")).find((text) => text.includes("Plan this goal"));
const found = part();
if (found === undefined) throw new Error(`no part prompt in ${prompts}`);
console.log(JSON.stringify({ prompts, planner: planner === undefined ? null : counted(planner), part: counted(found) }, null, 2));
const listed = [...found.matchAll(/^module (\w+)/gm)].map((match) => match[1]);
console.log("modules listed for the part:", listed.join(" "));
