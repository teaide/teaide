import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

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
const first = "Add a comment to README.md and check the build";
const save = "Save the build-switch for this project";
const next = "Update README.md and run the build";
const works = [
  { words: first, work: "new", brief: "Check the initial build twice", files: {}, commands: ["dune build", "dune build --display quiet"], done: "Checked the initial build." },
  { words: save, brief: save, mcp: ["toolchain__set", { opam_switch: "build-switch" }] },
  { words: next, work: "new", brief: "Check the configured build", files: {}, commands: ["dune build"], done: "Checked the configured build." },
];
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
const fake = join(dirname(fileURLToPath(import.meta.url)), "fake-codex-work.mjs");
writeFileSync(join(bin, "codex"), `#!/bin/sh
FAKE_WORK='${JSON.stringify(works)}' exec node ${JSON.stringify(fake)} "$@"
`, { mode: 0o755 });
writeFileSync(join(repo, ".teaide/model.json"), JSON.stringify({ provider: "codex", model: "gpt-fake" }));
writeFileSync(join(repo, "README.md"), "# Build fixture\n");
writeFileSync(join(repo, ".gitignore"), ".teaide/\n");
git("init", "-q", "-b", "main");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "add", ".");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-qm", "Fixture");

let browser;
try {
  const url = new URL(JSON.parse(invoke(["open", repo, "--json"])).project.url);
  url.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
  let connection;
  await page.routeWebSocket(/\/ws\?/, (socket) => {
    connection = socket.connectToServer();
  });
  await page.goto(url.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.getByRole("button", { name: "New chat in project", exact: true }).click();
  const message = page.locator("#ch-say");
  const ask = async (text) => { await message.fill(text); await message.press("Enter"); };
  const log = join(repo, ".teaide/log/events.jsonl");
  const events = () => readFileSync(log, "utf8").trim().split("\n").map((line) => JSON.parse(line));
  const until = async (found) => {
    for (let attempt = 0; attempt < 400; attempt++) {
      const value = found(events());
      if (value) return value;
      await new Promise((done) => setTimeout(done, 100));
    }
    throw new Error("Expected event was not seen: " + JSON.stringify(events().slice(-15)).slice(-4500));
  };

  await ask(first);
  await until((rows) => rows.find((event) => event.kind === "goal.ended"));
  const misses = events().filter((event) => event.kind === "agent.ran" && event.payload.code === 127);
  assert.equal(misses.length, 2, JSON.stringify(events().filter(event => /^(goal|agent)\./.test(event.kind)).slice(-15)));
  const hint = "You can save this project's build environment with Toolchain.set";
  const hints = events().filter((event) => event.kind === "agent.acted" && JSON.stringify(event.payload).includes(hint));
  assert.equal(hints.length, 1);
  assert.equal(existsSync(config), false);
  console.log("Two missing commands produce one toolchain hint.");

  await ask(save);
  const card = await until((rows) => rows.find((event) =>
    event.kind === "consent.asked" && event.payload.call[1].integration === "toolchain"));
  assert.equal(existsSync(config), false);
  connection.send(JSON.stringify({ kind: "consent.answer", payload: { consent: card.payload.consent, grant: "once" } }));
  await until((rows) => rows.find((event) => event.kind === "question.answered"
    && event.payload.answer === "Saved the toolchain. Later commands in this project will use it."));
  assert.deepEqual(JSON.parse(readFileSync(config, "utf8")), { opam_switch: "build-switch" });
  console.log("The native chat saves the switch through MCP after consent.");

  await ask(next);
  await until((rows) => rows.some((event) => event.kind === "agent.ran" && event.payload.command === "dune build" && event.payload.code === 0)
    && rows.some((event) => event.kind === "agent.acted" && JSON.stringify(event.payload).includes("built-with-build-switch")));
  console.log("The next goal builds with the dune found only in the saved switch.");
} finally {
  await browser?.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
