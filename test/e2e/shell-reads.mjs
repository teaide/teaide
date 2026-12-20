// A compound shell line made only of reads runs with no question: a for loop over a glob, if, [ ], && and ||, pipes and
// a program's --version. The two lines a Codex run asked about on the maintainer's machine run unasked from the goal's
// worktree; Node.command runs from home, where .teaide is TeaIDE's own ~/.teaide, so there the first line goes without
// it. A loop that removes still asks, and the question shows the line as code, verbatim, with its * kept. Replay only, a scratch home with a fake ~/.opam.
// Usage: node shell-reads.mjs [build dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-shell-reads-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "home");
const stub = join(scratch, "commands.json");
const env = {
  ...process.env,
  HOME: home,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(home, "Work"),
  TEAIDE_COMMAND_STUB: "file://" + stub,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const git = (path, ...args) => execFileSync("git", ["-C", path, ...args], { stdio: "ignore" });

const project = join(home, "Work", "puppetx");
mkdirSync(join(project, ".teaide"), { recursive: true });
git(project, "init", "-b", "main");
git(project, "config", "user.name", "Fixture");
git(project, "config", "user.email", "fixture@example.invalid");
writeFileSync(join(project, "README.md"), "puppetx\n");
git(project, "add", "README.md");
git(project, "commit", "-m", "Fixture");
for (const switched of ["default", "test54"]) {
  mkdirSync(join(home, ".opam", switched, "bin"), { recursive: true });
  mkdirSync(join(home, ".opam", switched, "lib", "qcheck-core"), { recursive: true });
  writeFileSync(join(home, ".opam", switched, "bin", "dune"), "#!/bin/sh\necho 3.20.2\n", { mode: 0o755 });
}

const switches =
  "ls ~/.opam/*/bin/dune 2>&1; ls .teaide 2>&1; cat .teaide/toolchain.json 2>&1; opam switch list 2>&1 | head; for s in ~/.opam/*/bin/dune; do echo $s; $s --version; done";
const found =
  "head -5 _build/log 2>&1; for s in $HOME/.opam/*/; do if [ -d $s/lib/ppx_deriving_yojson ] && [ -d $s/lib/qcheck-core ]; then echo FOUND $s; fi; done; opam switch show 2>&1";
const homed = "ls ~/.opam/*/bin/dune 2>&1; opam switch list 2>&1 | head; for s in ~/.opam/*/bin/dune; do echo $s; $s --version; done";
const removing = "for s in ~/.opam/*/; do rm -rf $s/lib/qcheck-core; done";
writeFileSync(stub, JSON.stringify({ commands: [homed, found, removing].map((line) => ({ line, code: 0, output: "default\n" })) }));

const program = (said, lines, imports) => [
  said, "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", ...imports.map((name) => "import " + name), "", "",
  "main : Task String String", "main =", ...lines, "```",
];
const shell = (line) => program("Looking.", [`    shell ${JSON.stringify(line)}`, "        |> map .out"], []);
const command = (line) => program("Looking.", [`    Node.command { line = ${JSON.stringify(line)} }`, '        |> mapErr (\\_ -> "not allowed")'], ["Node"]);
const turns = (...replies) => replies.map((reply) => ({ reply }));
const cases = { worktree: "find the opam switch here", node: "Which opam switch has qcheck?", removes: "Clear qcheck from every opam switch?" };
const brief = "Find the opam switch with qcheck";
const replay = join(scratch, "replay.json");
writeFileSync(replay, JSON.stringify({
  goals: [
    {
      goal: cases.worktree,
      planner: turns(
        program("Looking.", ['    grep { pattern = "opam", glob = "**" }', '        |> map (\\_ -> "looked")'], []),
        ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Opam switch", brief }] }), "```"],
      ),
      parts: [{ part: brief, turns: turns(shell(switches), shell(found), ["The worktree reads found the switch."]) }],
    },
  ],
  questions: [
    { question: cases.node, turns: turns(command(homed), command(found), "Node.command found the switch.") },
    { question: cases.removes, turns: turns(command(removing), "You did not let me remove it.") },
  ],
}));
writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));

let browser;
try {
  const url = new URL(JSON.parse(execFileSync(core, ["open", project, "--json"], { env, encoding: "utf8", timeout: 30000 })).project.url);
  url.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.goto(url.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  const message = page.locator("#ch-say");
  const thread = page.locator(".ch-thread");
  const decision = thread.locator(".ch-decision");
  const start = async (words) => {
    await page.locator("[data-chat-new]").click();
    await message.fill(words);
    await message.press("Enter");
    await thread.getByText(words, { exact: true }).waitFor();
  };

  for (const [words, said] of [[cases.worktree, "The worktree reads found the switch."], [cases.node, "Node.command found the switch."]]) {
    await start(words);
    await thread.getByText(said, { exact: true }).waitFor({ timeout: 30000 });
    assert.equal(await decision.count(), 0, `${words}: a question showed`);
    assert.doesNotMatch(await thread.innerText(), /cannot place|on this computer\?/);
  }
  console.log("Both compound reads ran unasked, from the goal's worktree and through Node.command.");

  await start(cases.removes);
  await decision.waitFor({ timeout: 30000 });
  assert.equal(await decision.locator(".ch-decision-question code").textContent(), removing);
  assert.equal(await decision.locator("em").count(), 0);
  assert.match(await decision.innerText(), /^Needs you\s+Run for s in ~\/\.opam\/\*\/; do rm -rf \$s\/lib\/qcheck-core; done on this computer\?/);
  await decision.getByRole("button", { name: "Not now", exact: true }).click();
  await thread.getByText("You did not let me remove it.", { exact: true }).waitFor({ timeout: 30000 });
  assert.equal(await thread.locator("em").count(), 0);
  execFileSync("test", ["-d", join(home, ".opam", "default", "lib", "qcheck-core")]);
  console.log("A loop that removes asks, shows the line as code with its * kept, and Not now keeps the files.");
} finally {
  await browser?.close();
}
