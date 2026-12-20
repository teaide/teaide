// A program that fails in a chat (replayed): its failure's text opens to real lines, never a string with \n in it;
// the edits it held are undone and one plain line says so; a turn out of calls says so in one plain line and never
// shows the model's own instruction; and a later program that succeeds ends with Changed, which opens the diff.
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-failed-output-")));
const core = join(build, "core/bin/main.exe");
const env = {
  ...process.env,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 25000 });

const repo = join(scratch, "sqlgg");
mkdirSync(join(repo, "lib"), { recursive: true });
const git = (...args) => execFileSync("git", ["-C", repo, ...args], { encoding: "utf8" });
git("init", "-b", "master");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
writeFileSync(join(repo, "lib/tables.ml"), "let store = ref []\n");
git("add", ".");
git("commit", "-m", "Fixture");
mkdirSync(join(repo, ".teaide"));

const request = "Comment the tables store";
const brief = "Add a comment above store in lib/tables.ml";
const commented = "(* Tables known so far, newest first. *)\nlet store = ref []\n";
const buildOutput = "xcodebuild: DVTFilePathFSEvents: Failed to start fs event stream.\nWarning: 33 states have shift/reduce conflicts.\nEXIT=0\n5\t0\tlib/tables.ml";
const spent = "This turn's calls are spent: call nothing more. Say in one or two sentences what you did and what stopped you.";
const program = (said, failure) => [
  said, "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "",
  "type Err", "    = Io IoErr", "    | Check String", "", "",
  "main : Task Err String", "main =",
  `    write "lib/tables.ml" ${JSON.stringify(commented)}`,
  "        |> mapErr Io",
  failure ? `        |> andThen (\\_ -> fail (${failure}))` : '        |> map (\\_ -> "written")',
  "```",
];
const replay = join(repo, ".teaide", "replay.json");
writeFileSync(replay, JSON.stringify({
  goals: [{
    goal: request,
    planner: [
      { reply: program("Reading the store.", null).map((line) => line.replace(/write "lib\/tables.ml" .*/, 'read "lib/tables.ml"')) },
      { reply: ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Comment the store", brief }] }), "```"] },
    ],
    parts: [{
      part: brief,
      turns: [
        { reply: program("Adding the comment, then building.", `Check ${JSON.stringify(buildOutput)}`) },
        { reply: program("Trying again.", `Io (Denied ${JSON.stringify(spent)})`) },
        { reply: program("Adding the comment once more.", null) },
        { reply: ["The store has its comment."] },
      ],
    }],
  }],
}));
writeFileSync(join(repo, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));

let browser;
try {
  const url = new URL(JSON.parse(invoke(["open", repo, "--json"])).project.url);
  url.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.goto(url.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.getByRole("button", { name: "New chat in sqlgg", exact: true }).click();
  const message = page.locator("#ch-say");
  await message.fill(request);
  await message.press("Enter");
  const thread = page.locator(".ch-thread");
  const changed = thread.locator(".ch-changed");
  await changed.waitFor({ timeout: 60000 });

  const failed = thread.locator("details.ch-act").filter({ has: page.locator("summary", { hasText: "the program" }) }).filter({ hasText: "Warning: 33 states" });
  assert.equal(await failed.count(), 1);
  const output = await failed.locator("pre").textContent();
  assert.equal(output, buildOutput);
  assert.ok(output.split("\n").length >= 4);
  assert.ok(!(await thread.textContent()).includes("\\n"));
  console.log("The failed program's text opens to its real lines, with no \\n in the thread.");

  const filed = (text) => thread.locator("[data-filed]").filter({ hasText: text });
  assert.equal(await filed("No changes kept: the program failed, so its edits to lib/tables.ml were undone.").count(), 1);
  assert.equal(await filed("No changes kept: this turn used all its calls, so its edits to lib/tables.ml were undone.").count(), 1);
  assert.ok(!(await thread.textContent()).includes("calls are spent"));
  console.log("Each undone program says so in one plain line; the turn out of calls never shows the model's instruction.");

  assert.match(await changed.innerText(), /^Changed 1 file/);
  assert.equal(readFileSync(join(repo, "lib/tables.ml"), "utf8"), commented);
  await changed.click();
  await page.locator('.ed-body[aria-label="Diff of lib/tables.ml"]').waitFor({ timeout: 30000 });
  console.log("The kept edit ends with Changed 1 file, which opens its diff.");
} finally {
  await browser?.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
