import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { writeCodex } from "./fake-models.mjs";

const build = resolve(process.argv[2] ?? "../../_build/default");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-toolchain-")));
const repo = join(scratch, "project");
const bin = join(scratch, "bin");
const tools = join(scratch, "switch", "bin");
const path = [bin, "/usr/bin", "/bin"].join(":");
const env = {
  ...process.env,
  PATH: path,
  TEAIDE_LOGIN_PATH: path,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "memory",
  OPAM_SWITCH_PREFIX: "",
};
const core = join(build, "core/bin/main.exe");
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
const git = (...args) => execFileSync("git", ["-C", repo, ...args], { env, stdio: "ignore" });
const save = "Save the build-switch for this project";
const scenario = join(scratch, "codex.json");
const config = join(repo, ".teaide/toolchain.json");
mkdirSync(join(repo, ".teaide"), { recursive: true });
mkdirSync(bin, { recursive: true });
mkdirSync(tools, { recursive: true });
symlinkSync(process.execPath, join(bin, "node"));
writeFileSync(join(bin, "opam"), `#!/bin/sh
[ "$1" = env ] && [ "$2" = --switch=build-switch ] || exit 12
printf '%s\\n' '(( "PATH" "${tools}:${path}" ) ( "OPAM_SWITCH_PREFIX" "${dirname(tools)}" ))'
`, { mode: 0o755 });
writeFileSync(join(tools, "dune"), '#!/bin/sh\n[ "$1" = build ] || exit 13\necho built-with-build-switch\n', { mode: 0o755 });
assert.throws(() => execFileSync("/bin/sh", ["-c", "command -v dune"], { env }));
writeFileSync(scenario, JSON.stringify({
  asks: [{ words: save, calls: [{ mcp: ["toolchain__set", { opam_switch: "build-switch" }] }], say: "Saved the build switch." }],
  plans: [],
}));
writeCodex(bin, scenario);
writeFileSync(join(repo, ".teaide/model.json"), JSON.stringify({ provider: "codex", model: "gpt-fake" }));
writeFileSync(join(repo, "README.md"), "# Build fixture\n");
writeFileSync(join(repo, ".gitignore"), ".teaide/\n");
git("init", "-q", "-b", "main");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "add", ".");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "Fixture");

let socket;
try {
  const url = new URL(JSON.parse(invoke(["open", repo, "--json"])).project.url);
  socket = new WebSocket(`ws://${url.host}/ws?token=${url.searchParams.get("token")}`, { headers: { origin: url.origin } });
  const answers = new Map();
  socket.onmessage = (message) => {
    const reply = JSON.parse(String(message.data)).reply;
    if (reply?.kind === "tool.answered" || reply?.kind === "tool.refused") answers.set(reply.payload.call, reply);
  };
  await new Promise((opened, refused) => { socket.onopen = opened; socket.onerror = refused; });
  const send = (kind, payload) => socket.send(JSON.stringify({ kind, payload }));
  const log = join(repo, ".teaide/log/events.jsonl");
  const events = () => existsSync(log) ? readFileSync(log, "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)) : [];
  const until = async (found) => {
    for (let attempt = 0; attempt < 400; attempt++) {
      const value = found(events());
      if (value) return value;
      await new Promise((done) => setTimeout(done, 100));
    }
    throw new Error("Expected event was not seen: " + JSON.stringify(events().slice(-15)).slice(-4500));
  };

  const run = async (purpose) => {
    for (let attempt = 0; attempt < 60; attempt++) {
      const call = `${purpose}-${attempt}`;
      send("tool.call", { call, integration: "terminal", tool: "run_command", arguments: { command: "dune build" } });
      const answer = await until(() => answers.get(call));
      if (answer.kind === "tool.answered") return answer.payload.result;
      assert.equal(answer.payload.problem[0], "integration_unavailable", JSON.stringify(answer));
      await new Promise((done) => setTimeout(done, 200));
    }
    throw new Error("Terminal did not connect.");
  };

  const before = await run("build-before-toolchain");
  assert.equal(before.exitCode, 127, JSON.stringify(before));

  send("chat.new", { text: save, place: ["in_project", { folder: repo }], attachments: null, waiting: null });
  const card = await until((rows) => rows.find((event) =>
    event.kind === "consent.asked" && event.payload.call[1].integration === "toolchain"));
  assert.equal(existsSync(config), false);
  send("consent.answer", { consent: card.payload.consent, grant: "once" });
  await until((rows) => rows.find((event) => event.kind === "question.answered"
    && event.payload.answer === "Saved the build switch."));
  assert.deepEqual(JSON.parse(readFileSync(config, "utf8")), { opam_switch: "build-switch" });
  console.log("The native chat saves the switch through MCP after consent.");

  const after = await run("build-after-toolchain");
  assert.equal(after.exitCode, 0, JSON.stringify(after));
  assert.match(after.output, /built-with-build-switch/);
  assert.equal(events().filter((event) => event.kind === "goal.created").length, 0);
  console.log("The same project runs dune from the saved switch. No goal was started.");
} finally {
  socket?.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
