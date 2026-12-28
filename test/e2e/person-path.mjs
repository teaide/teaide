// The person's path through a release, driven only through the page as a person clicks, on scratch clones with a
// fresh home and config and a replayed model. (1) The launcher with no folder: Home renders, Waiting for you is empty,
// no NaN or blank labels. (2) In a new chat "open project <clone>": the chat moves and the first message stays first.
// (3) In the same chat an edit to 3 files ends with Changed 3 files, which opens the diff, with one answer, no Not
// answered and no spinner after it. (4) A failing program opens to real lines and says No changes kept. (5) Share,
// signed out and signed in against the local fake cloud, with a guest that has no LAN route: guest-cloud.mjs. (6) A
// model at its usage limit says so, with Choose another model, and the one chosen answers the same message. (7) At 390, steps 1, 3 and 5 again.
// Steps 2 and 3 are marked pending on branch chat-move: a failure there is reported as PEND and fails the suite only
// with PERSON_PATH_STRICT=1, until that branch lands. The usage limit comes from a fake Claude Code on the chat's
// command that answers its turn with the refused result line. (8) With no API key, "add comments to 2 files" in a chat on
// the person's own Claude Code (fake-claude-work.mjs) is done by that Claude Code itself through TeaIDE's Session tools,
// with no start_work: Changed 2 files opens the diff, and
// no code word or key reaches the chat; a follow-up in that chat goes on with the work and changes a third file; "show me lib/main.ml" opens it on the person's screen (ui__open); "make a
// widget: …" on the same Claude Code makes the widget; a question there that may ask for work is answered in words with no
// Do it button, and the person's yes in words goes on in that chat's own session, with no goal; a command it runs on this computer outside the
// project waits for Run it. (9) The same edit in a chat on the person's own Codex
// (fake-codex-work.mjs, a fake `codex app-server` first on PATH) whose planner thinks for seconds a turn: the live line
// counts them, two planner turns and a part end in Changed 2 files, and it opens the diff; on a Codex in code mode
// (FAKE_CODE_MODE, its only native tool exec) the same edit is made by its own MCP calls, with no start_work, and when it reads one file 201
// times each read runs, the turn pauses at 200 calls with Continue, and it ends once the person continues. (10) A second message sent at once after "open project …",
// before the move is done: the thread reads first message, the move, the second message, its work; each message is
// said and answered once, and the work carries the second message's words. (11) The same edit on a Codex in code mode
// (fake-codex-work.mjs in a folder named execd): its planner guesses a plan, its first program goes to Codex's own
// `exec` and fails there, and the turn ends in words; the guessed plan still ends in Changed 2 files, never a red line.
// Usage: node person-path.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";
import { start, stop } from "./harness.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const build = resolve(process.argv[2] ?? join(here, "../../_build/default"));
const screenshots = process.argv[3];
const program = join(build, "core/bin/main.exe");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-person-")));
const home = join(scratch, "state");
const env = {
  ...process.env,
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_PROJECTS: join(scratch, "Work"),
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "memory",
  PATH: `${join(scratch, "codex-bin")}:${process.env.PATH}`,
};
const pending = new Set(["2", "3"]);
const strict = process.env.PERSON_PATH_STRICT === "1";
const results = [];
const check = (step, name, ok, detail = "") => {
  const waiting = pending.has(step) && !strict;
  results.push({ step, ok, waiting });
  console.log(`${ok ? "ok  " : waiting ? "PEND" : "FAIL"}  (${step}) ${name}${detail ? " — " + String(detail).slice(0, 300) : ""}`);
};
const attempt = async (step, name, body) => {
  try {
    await body();
  } catch (error) {
    check(step, name, false, error.message.split("\n")[0]);
  }
};
const shot = async (page, name) => {
  if (screenshots) await page.screenshot({ path: join(screenshots, name), animations: "disabled" });
};

const clone = (name, files) => {
  const origin = join(scratch, "origins", name);
  mkdirSync(origin, { recursive: true });
  const git = (folder, ...args) => execFileSync("git", ["-C", folder, ...args], { stdio: "ignore" });
  git(origin, "init", "-b", "main");
  git(origin, "config", "user.name", "Fixture");
  git(origin, "config", "user.email", "fixture@example.invalid");
  for (const [path, text] of Object.entries(files)) {
    mkdirSync(join(origin, dirname(path)), { recursive: true });
    writeFileSync(join(origin, path), text);
  }
  git(origin, "add", ".");
  git(origin, "commit", "-m", "Fixture");
  const folder = join(scratch, "Work", name);
  mkdirSync(join(scratch, "Work"), { recursive: true });
  execFileSync("git", ["clone", "-q", origin, folder], { stdio: "ignore" });
  git(folder, "config", "user.name", "Fixture");
  git(folder, "config", "user.email", "fixture@example.invalid");
  mkdirSync(join(folder, ".teaide"), { recursive: true });
  return folder;
};
const sqlgg = clone("sqlgg", {
  "lib/tables.ml": "let store = ref []\n",
  "lib/sql.ml": "let unique_keys schema = schema\n",
  "src/gen_caml.ml": "let quote s = s\n",
});
const limited = clone("limited", { "README.md": "limited\n" });
const hurried = clone("hurried", { "lib/lexer.ml": "let token = ()\n", "lib/parser.ml": "let parse tokens = tokens\n" });

const elm = (said, lines) => [said, "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "import Node", "", "",
  "type Err", "    = Io IoErr", "    | Check String", "", "", "main : Task Err String", "main =", ...lines, "```"];
const done = (said) => ["```json", JSON.stringify({ target: "project", no_work: said }), "```"];
const opening = `open project ${sqlgg}`;
const commenting = "Add a comment to tables.ml, sql.ml and gen_caml.ml";
const commentBrief = "Comment the three files";
const commented = {
  "lib/tables.ml": "(* Tables known so far. *)\nlet store = ref []\n",
  "lib/sql.ml": "(* Every set of unique columns. *)\nlet unique_keys schema = schema\n",
  "src/gen_caml.ml": "(* Quotes a string for OCaml. *)\nlet quote s = s\n",
};
const commentAnswer = "Each of the three files has its comment.";
const hurriedOpening = `open project ${hurried}`;
const hurriedAsk = "Comment the lexer and the parser";
const hurriedBrief = "Comment lexer.ml and parser.ml";
const hurriedComments = { "lib/lexer.ml": "(* One token of the input. *)\nlet token = ()\n", "lib/parser.ml": "(* Builds the tree from the tokens. *)\nlet parse tokens = tokens\n" };
const hurriedAnswer = "The lexer and the parser have their comments.";
const failing = "Comment the tables store and build";
const failingBrief = "Comment store, then check the build";
const buildOutput = "xcodebuild: DVTFilePathFSEvents: Failed to start fs event stream.\nWarning: 33 states have shift/reduce conflicts.\nEXIT=0";
const writes = (files) =>
  Object.entries(files).map(([path, text], at) => `    ${at === 0 ? "" : "|> andThen (\\_ -> "}write ${JSON.stringify(path)} ${JSON.stringify(text)}${at === 0 ? "" : ")"}`);
const script = join(scratch, "replay.json");
writeFileSync(script, JSON.stringify({
  goals: [
    {
      goal: opening,
      planner: [
        { reply: elm("Moving this chat into sqlgg.", [`    Node.moveChat { project = ${JSON.stringify(sqlgg)} }`, '        |> mapErr (\\_ -> Check "it did not move")', '        |> map (\\_ -> "moved")']) },
        { reply: done("This chat is in sqlgg now.") },
      ],
    },
    {
      goal: commenting,
      planner: [
        { reply: elm("Reading the three files.", ['    read "lib/tables.ml"', "        |> mapErr Io", '        |> map (\\_ -> "read")']) },
        { reply: ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Comment three files", brief: commentBrief }] }), "```"] },
      ],
      parts: [{ part: commentBrief, turns: [{ reply: elm("Writing the comments.", [...writes(commented), "        |> mapErr Io", '        |> map (\\_ -> "written")']) }, { reply: [commentAnswer] }] }],
    },
    {
      goal: hurriedOpening,
      planner: [
        { reply: elm("Moving this chat into hurried.", [`    Node.moveChat { project = ${JSON.stringify(hurried)} }`, '        |> mapErr (\\_ -> Check "it did not move")', '        |> map (\\_ -> "moved")']) },
        { reply: done("This chat is in hurried now.") },
      ],
    },
    {
      goal: hurriedAsk,
      planner: [
        { reply: elm("Reading the lexer.", ['    read "lib/lexer.ml"', "        |> mapErr Io", '        |> map (\\_ -> "read")']) },
        { reply: ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Comment two files", brief: hurriedBrief }] }), "```"] },
      ],
      parts: [{ part: hurriedBrief, turns: [{ reply: elm("Writing the comments.", [...writes(hurriedComments), "        |> mapErr Io", '        |> map (\\_ -> "written")']) }, { reply: [hurriedAnswer] }] }],
    },
    {
      goal: failing,
      planner: [
        { reply: elm("Reading the store.", ['    read "lib/tables.ml"', "        |> mapErr Io", '        |> map (\\_ -> "read")']) },
        { reply: ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Comment and build", brief: failingBrief }] }), "```"] },
      ],
      parts: [{
        part: failingBrief,
        turns: [
          { reply: elm("Adding the comment, then building.", [...writes({ "lib/tables.ml": "(* The store. *)\nlet store = ref []\n" }), "        |> mapErr Io", `        |> andThen (\\_ -> fail (Check ${JSON.stringify(buildOutput)}))`]) },
          { reply: ["The build check failed, so nothing was kept."] },
        ],
      }],
    },
  ],
}));
mkdirSync(join(home, "launcher"), { recursive: true, mode: 0o700 });
for (const folder of [join(home, "launcher"), sqlgg, hurried]) {
  mkdirSync(join(folder, ".teaide"), { recursive: true });
  writeFileSync(join(folder, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script }));
}
const fakeClaude = join(scratch, "bin", "claude");
mkdirSync(dirname(fakeClaude), { recursive: true });
writeFileSync(fakeClaude, `#!/bin/sh
read -r line
printf '%s\\n' '${JSON.stringify({ type: "system", subtype: "init", session_id: "aaaaaaaa-2222-4333-8444-555555555555" })}'
printf '%s\\n' '${JSON.stringify({ type: "user", isReplay: true, session_id: "aaaaaaaa-2222-4333-8444-555555555555", message: { role: "user", content: "What does the README say?" } })}'
printf '%s\\n' '${JSON.stringify({ type: "result", subtype: "success", is_error: true, duration_ms: 412, duration_api_ms: 0, num_turns: 1, result: "You've hit your 5-hour limit · resets 1:30pm (Europe/Istanbul)".replace("'", "’"), stop_reason: "stop_sequence", session_id: "aaaaaaaa-2222-4333-8444-555555555555" })}'
cat > /dev/null
`);
chmodSync(fakeClaude, 0o755);
const readmeSays = "The README has one word: limited.";
const spare = join(scratch, "spare.json");
writeFileSync(spare, JSON.stringify({ goals: [], questions: [{ question: "What does the README say?", turns: [{ reply: [readmeSays] }, { reply: [readmeSays] }] }] }));
writeFileSync(
  join(limited, ".teaide", "model.json"),
  JSON.stringify({ provider: "command", command: fakeClaude, profiles: [["command_model", { command: fakeClaude, args: [] }], ["replay_model", { script: spare }]] }),
);

const owned = clone("owned", { "lib/tables.ml": "let store = ref []\n", "lib/sql.ml": "let unique_keys schema = schema\n", "lib/main.ml": "let () = ()\n", "README.md": "# owned\n" });
const ownReadme = { "README.md": "# owned\n\nReads a schema and prints its tables.\n" };
const ownComments = { "lib/tables.ml": "(* Tables known so far. *)\nlet store = ref []\n", "lib/sql.ml": "(* Every set of unique columns. *)\nlet unique_keys schema = schema\n" };
const ownThird = { "lib/main.ml": "(* Reads a schema and prints its tables. *)\nlet () = ()\n" };
const ownSetUp = { "lib/sql.ml": "(* Set up. *)\nlet unique_keys schema = schema\n" };
const ownApart = { "lib/main.ml": "(* Apart. *)\nlet () = ()\n" };
const ownWork = [
  { words: "add comments to 2 files", work: "new", brief: "Comment the two files", files: ownComments, done: "Both files have their comments." },
  { words: "now also add a comment to a third file", work: "same", brief: "Comment the third file", files: ownThird, done: "The third file has its comment." },
  { words: "a short readme for the project", work: "new", brief: "Answer about a readme", files: {}, done: "", answer: "I can write one. Shall I?" },
  { words: "yes, write the readme", work: "new", brief: "Write a short readme", files: ownReadme, done: "The project has a short readme." },
  { words: "set up what the project lacks", work: "new", brief: "Set up the project", files: ownSetUp, done: "It is set up.", runs: "cp lib/sql.ml lacks.txt" },
  { words: "note the main module in a separate worktree", work: "new", brief: "Note the main module", files: ownApart, done: "The note is in the worktree.", runs: "cp lib/main.ml apart.txt", worktree: "apart" },
];
const ownClaude = join(scratch, "own", "claude");
const ownCalls = join(scratch, "own", "calls");
mkdirSync(dirname(ownClaude), { recursive: true });
writeFileSync(ownClaude, `#!/bin/sh
FAKE_CALLS=${JSON.stringify(ownCalls)} FAKE_WORK='${JSON.stringify(ownWork).replaceAll("'", "'\\''")}' exec node ${JSON.stringify(join(here, "fake-claude-work.mjs"))} "$@"
`);
chmodSync(ownClaude, 0o755);
writeFileSync(join(owned, ".teaide", "model.json"), JSON.stringify({ provider: "command", command: ownClaude }));

const coded = clone("coded", { "lib/lexer.ml": "let token = ()\n", "lib/parser.ml": "let parse tokens = tokens\n" });
const codedComments = { "lib/lexer.ml": "(* One token of the input. *)\nlet token = ()\n", "lib/parser.ml": "(* Builds the tree from the tokens. *)\nlet parse tokens = tokens\n" };
const codedWork = [{ words: "add comments to 2 files", work: "new", brief: "Comment the lexer and the parser", files: codedComments, done: "Both files have their comments." }];
const codeMode = clone("codemode", { "lib/lexer.ml": "let token = ()\n", "lib/parser.ml": "let parse tokens = tokens\n" });
writeFileSync(join(codeMode, ".teaide", "model.json"), JSON.stringify({ provider: "codex", model: "gpt-fake", effort: "xhigh" }));
const codeModeCalls = join(scratch, "codemode-calls");
const ownCodex = join(scratch, "codex-bin", "codex");
mkdirSync(dirname(ownCodex), { recursive: true });
writeFileSync(ownCodex, `#!/bin/sh
case "$(pwd -P)" in */codemode*) export FAKE_CODE_MODE=1 FAKE_CALLS=${JSON.stringify(codeModeCalls)} ;; esac
FAKE_CODE_MODE_IN=execd FAKE_THINKING_MS=6000 FAKE_WORK='${JSON.stringify(codedWork).replaceAll("'", "'\\''")}' exec node ${JSON.stringify(join(here, "fake-codex-work.mjs"))} "$@"
`);
chmodSync(ownCodex, 0o755);
writeFileSync(join(coded, ".teaide", "model.json"), JSON.stringify({ provider: "codex", model: "gpt-fake", effort: "xhigh" }));
const execd = clone("execd", { "lib/lexer.ml": "let token = ()\n", "lib/parser.ml": "let parse tokens = tokens\n" });
writeFileSync(join(execd, ".teaide", "model.json"), JSON.stringify({ provider: "codex", model: "gpt-fake", effort: "xhigh" }));

const served = async (args, cwd) => {
  const core = start(program, args, { cwd, env, stdio: ["ignore", "pipe", "pipe"] });
  let printed = "";
  core.stdout.on("data", (chunk) => (printed += chunk));
  core.stderr.on("data", (chunk) => (printed += chunk));
  const began = Date.now();
  while (!/TeaIDE: (http\S+)/.test(printed)) {
    if (Date.now() - began > 30000 || core.exitCode !== null) throw new Error("the core printed no address: " + printed.slice(0, 400));
    await new Promise((done) => setTimeout(done, 50));
  }
  return { core, address: printed.match(/TeaIDE: (http\S+)/)[1] };
};
const opened = (folder) => {
  const url = new URL(JSON.parse(execFileSync(program, ["open", folder, "--json"], { env, encoding: "utf8", timeout: 30000 })).project.url);
  url.searchParams.set("workspace", "home");
  return url.href;
};
const homeShown = async (page, step, width) => {
  const began = Date.now();
  while (Date.now() - began < 30000 && !((await page.locator(".hs-ask").count()) > 0 && (await page.locator(".hs-widget").count()) > 0)) await page.waitForTimeout(200);
  check(step, `at ${width} the launcher's Home renders: the prompt and the tiles`, (await page.locator(".hs-widget").count()) > 0);
  const said = await page.getByText("Nothing waits for you yet", { exact: false }).first().waitFor({ timeout: 30000 }).then(() => "said", () => "unsaid");
  const text = await page.locator("body").innerText();
  check(step, `at ${width} Waiting for you is empty and says so`, said === "said", text.slice(0, 200));
  check(step, `at ${width} no NaN, undefined or null on Home`, !/\bNaN\b|\bundefined\b|\bnull\b/.test(text));
  const blank = await page.evaluate(() =>
    [...document.querySelectorAll("button, a, [role=button]")].filter((element) => element.offsetParent !== null && !(element.innerText.trim() || element.getAttribute("aria-label")?.trim() || element.getAttribute("title")?.trim())).length,
  );
  check(step, `at ${width} every visible button has a label`, blank === 0, `${blank} without one`);
};

let browser;
const cores = [];
try {
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const launcher = await served(["core"], scratch);
  cores.push(launcher.core);
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(launcher.address);
  await attempt("1", "the launcher's Home", () => homeShown(page, "1", 1440));
  await shot(page, "person-home-1440.png");

  const say = page.locator("#ch-say");
  const thread = page.locator(".ch-thread");
  await attempt("2", "open project from a new chat", async () => {
    await page.locator('.hs-dock [data-dock="view:threads"]').click();
    await page.locator("[data-chat-new]").click();
    await say.fill(opening);
    await say.press("Enter");
    await thread.getByText("Moved to sqlgg", { exact: false }).first().waitFor({ timeout: 40000 });
    const header = await page.locator(".ch-title .ch-workspace").innerText();
    check("2", "the chat moves into sqlgg", /sqlgg/.test(header), header);
    const first = await thread.locator(".ch-you").first().innerText();
    check("2", "the first message stays first", first.includes(opening), first);
  });

  await attempt("3", "an edit to 3 files in the same chat", async () => {
    await say.fill(commenting);
    await say.press("Enter");
    const changed = thread.locator(".ch-changed");
    await changed.waitFor({ timeout: 60000 });
    check("3", "the turn ends with Changed 3 files", /^Changed 3 files/.test(await changed.innerText()), await changed.innerText());
    await thread.getByText(commentAnswer, { exact: true }).waitFor({ timeout: 30000 });
    await page.waitForTimeout(1500);
    check("3", "exactly one answer", (await thread.locator(".ch-agent").filter({ hasText: commentAnswer }).count()) === 1);
    check("3", "no Not answered", !(await thread.innerText()).includes("Not answered"));
    check("3", "no spinner after the final answer", (await page.locator(".ch-live, .ch-spin").count()) === 0);
    check("3", "the three files are in the clone", Object.entries(commented).every(([path, text]) => readFileSync(join(sqlgg, path), "utf8") === text));
    await changed.click();
    await page.locator('.ed-body[aria-label^="Diff of "]').waitFor({ timeout: 30000 });
    check("3", "Changed opens the diff", true);
    await shot(page, "person-changed-1440.png");
    const back = page.getByRole("button", { name: "Back to chat", exact: true });
    if ((await back.count()) > 0) await back.click();
  });

  await attempt("4", "a failing program", async () => {
    const own = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    await own.goto(opened(sqlgg));
    await own.locator('.hs-dock [data-dock="view:threads"]').click();
    await own.getByRole("button", { name: "New chat in sqlgg", exact: true }).click();
    await own.locator("#ch-say").fill(failing);
    await own.locator("#ch-say").press("Enter");
    const filed = own.locator(".ch-thread [data-filed]").filter({ hasText: "No changes kept: the program failed, so its edits to lib/tables.ml were undone." });
    await filed.waitFor({ timeout: 60000 });
    check("4", "it says No changes kept in one plain line", true);
    const output = await own.locator(".ch-thread details.ch-act").filter({ has: own.locator("summary", { hasText: "the program" }) }).locator("pre").textContent();
    check("4", "the failure opens to real lines", output === buildOutput, JSON.stringify(output));
    check("4", "no literal \\n anywhere in the thread", !(await own.locator(".ch-thread").textContent()).includes("\\n"));
    await own.close();
  });

  await attempt("6", "a model at its usage limit", async () => {
    const own = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    await own.goto(opened(limited));
    await own.locator('.hs-dock [data-dock="view:threads"]').click();
    await own.getByRole("button", { name: "New chat in limited", exact: true }).click();
    await own.locator("#ch-say").fill("What does the README say?");
    await own.locator("#ch-say").press("Enter");
    await own.getByText("Claude Code's usage limit is reached", { exact: false }).first().waitFor({ timeout: 40000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await own.locator(".ch-main").innerText()).slice(-400).replace(/\s+/g, " "));
    });
    check("6", "it says Claude Code's usage limit is reached", true);
    check("6", "with Choose another model", (await own.getByRole("button", { name: "Choose another model" }).count()) > 0);
    check("6", "and never the subtype success", !(await own.locator(".ch-thread").innerText()).includes("success"));
    await own.getByRole("button", { name: "Choose another model" }).first().click();
    await own.locator(".ms-option", { hasText: "Replay" }).first().click();
    await own.locator(".ch-thread").getByText(readmeSays, { exact: false }).first().waitFor({ timeout: 40000 });
    check("6", "the other model answers the same message, with nothing to send again", (await own.locator(".ch-thread").getByText("What does the README say?", { exact: true }).count()) === 1);
    await own.close();
  });

  await attempt("8", "an edit on the person's own Claude Code, with no API key", async () => {
    const own = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    await own.goto(opened(owned));
    await own.locator('.hs-dock [data-dock="view:threads"]').click();
    await own.getByRole("button", { name: "New chat in owned", exact: true }).click();
    await own.locator("#ch-say").fill("add comments to 2 files");
    await own.locator("#ch-say").press("Enter");
    const thread = own.locator(".ch-thread");
    const changed = thread.locator(".ch-changed");
    await changed.waitFor({ timeout: 90000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await own.locator(".ch-main").innerText()).slice(-500).replace(/\s+/g, " "));
    });
    check("8", "the turn ends with Changed 2 files", /^Changed 2 files/.test(await changed.innerText()), await changed.innerText());
    check("8", "both files are changed in the clone", Object.entries(ownComments).every(([path, text]) => readFileSync(join(owned, path), "utf8") === text));
    const madeCalls = readFileSync(ownCalls, "utf8").split("\n").filter(Boolean);
    check("8", "the chat's own session edited them itself, with no start_work", madeCalls.includes("session__write") && !madeCalls.includes("node__start_work"), madeCalls.join(" "));
    const said = await own.locator(".ch-main").innerText();
    check("8", "no code word and no talk of a key", !/model_not_configured|helpers_need_key|API key/.test(said), said.slice(-300));
    await changed.click();
    await own.locator('.ed-body[aria-label^="Diff of "]').waitFor({ timeout: 30000 });
    check("8", "Changed opens the diff", true);
    await shot(own, "person-own-agent-edit-1440.png");
    await own.locator("#ch-say").fill(ownWork[1].words);
    await own.locator("#ch-say").press("Enter");
    const further = thread.locator(".ch-changed").nth(1);
    await further.waitFor({ timeout: 90000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — after the follow-up the chat says: " + (await own.locator(".ch-main").innerText()).slice(-500).replace(/\s+/g, " "));
    });
    await further.filter({ hasText: /^Changed 3 files/ }).waitFor({ timeout: 10000 }).catch(() => undefined);
    check("8", "a follow-up in the same chat goes on with the work: Changed counts its 3 files", /^Changed 3 files/.test(await further.innerText()), await further.innerText());
    check("8", "and changes the third file", Object.entries(ownThird).every(([path, text]) => readFileSync(join(owned, path), "utf8") === text));
    await own.locator("#ch-say").fill("show me lib/main.ml");
    await own.locator("#ch-say").press("Enter");
    const shownAt = Date.now();
    const arranged = () =>
      readFileSync(join(owned, ".teaide", "log", "events.jsonl"), "utf8").split("\n").filter((line) => line.includes('"question.arranged"') && line.includes("teaide:file/lib/main.ml"));
    while (Date.now() - shownAt < 60000 && arranged().length === 0) await own.waitForTimeout(250);
    check("8", "asked to show a file, the chat's own session opens it on the person's screen", arranged().length === 1, (await own.locator(".ch-main").innerText()).slice(-200));
    await own.close();
  });

  await attempt("8", "a widget on the person's own Claude Code, with no API key", async () => {
    const own = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    await own.goto(opened(owned));
    await own.locator('.hs-dock [data-dock="view:threads"]').click();
    await own.getByRole("button", { name: "New chat in owned", exact: true }).click();
    await own.locator("#ch-say").fill("make a widget: a dictaphone with an equalizer");
    await own.locator("#ch-say").press("Enter");
    const widget = own.locator('.ch-thread .ch-made[data-made="Dictaphone"]');
    await widget.waitFor({ timeout: 120000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the widget chat says: " + (await own.locator(".ch-main").innerText()).slice(-500).replace(/\s+/g, " "));
    });
    check("8", "a widget asked for in a chat on the same Claude Code is made", /Dictaphone is ready/.test(await widget.innerText()));
    const widgetSaid = await own.locator(".ch-main").innerText();
    check("8", "and no code word or talk of a key there either", !/model_not_configured|helpers_need_key|helper_on_plan|API key/.test(widgetSaid), widgetSaid.slice(-300));
    await own.close();
  });

  await attempt("8", "a question on the person's own Claude Code is answered in words, with no Do it", async () => {
    const own = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    await own.goto(opened(owned));
    await own.locator('.hs-dock [data-dock="view:threads"]').click();
    await own.getByRole("button", { name: "New chat in owned", exact: true }).click();
    await own.locator("#ch-say").fill("And a short readme for the project?");
    await own.locator("#ch-say").press("Enter");
    const main = own.locator(".ch-main");
    await main.getByText("I can write one. Shall I?").waitFor({ timeout: 90000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await main.innerText()).slice(-500).replace(/\s+/g, " "));
    });
    const doIt = () => main.getByRole("button", { name: "Do it", exact: true }).count();
    check("8", "a question that may ask for work is answered in words, with no Do it button", (await doIt()) === 0);
    const goals = () => readFileSync(join(owned, ".teaide", "log", "events.jsonl"), "utf8").split("\n").filter((line) => line.includes('"goal.created"')).length;
    const goalsBefore = goals();
    const callsBefore = readFileSync(ownCalls, "utf8").split("\n").filter(Boolean).length;
    await own.locator("#ch-say").fill(ownWork[3].words);
    await own.locator("#ch-say").press("Enter");
    const changed = own.locator(".ch-thread .ch-changed");
    await changed.waitFor({ timeout: 90000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — after the yes the chat says: " + (await main.innerText()).slice(-500).replace(/\s+/g, " "));
    });
    check("8", "the person's yes in words runs a turn of the chat's own session: Changed 1 file", /^Changed 1 file/.test(await changed.innerText()), await changed.innerText());
    check("8", "and writes the readme in the clone", readFileSync(join(owned, "README.md"), "utf8") === ownReadme["README.md"]);
    const doneCalls = readFileSync(ownCalls, "utf8").split("\n").filter(Boolean).slice(callsBefore);
    check("8", "through the Session tools, with no start_work", doneCalls.includes("session__write") && !doneCalls.includes("node__start_work"), doneCalls.join(" "));
    check("8", "and no goal is created", goals() === goalsBefore, `${goals() - goalsBefore} new goals`);
    check("8", "and still no Do it button", (await doIt()) === 0);
    await own.locator("#ch-say").fill(ownWork[4].words);
    await own.locator("#ch-say").press("Enter");
    const run = main.getByRole("button", { name: "Run it", exact: true });
    await run.waitFor({ timeout: 90000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — asked to change the computer the chat says: " + (await main.innerText()).slice(-500).replace(/\s+/g, " "));
    });
    check("8", "a command that changes this computer asks the person first, showing the command", (await main.innerText()).includes(ownWork[4].runs) && !existsSync(join(owned, "lacks.txt")));
    check("8", "and the thread names the step in plain words, never by its tool's name", !/\b[a-z]+\.[a-z]+_[a-z_]+\b/.test(await main.innerText()), (await main.innerText()).match(/\b[a-z]+\.[a-z]+_[a-z_]+\b/)?.[0]);
    await run.click();
    await main.getByText(ownWork[4].done).waitFor({ timeout: 60000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — after Run it the chat says: " + (await main.innerText()).slice(-500).replace(/\s+/g, " "));
    });
    check("8", "and runs it once they say Run it", existsSync(join(owned, "lacks.txt")));
    check("8", "on the edits the turn made before it", existsSync(join(owned, "lacks.txt")) && readFileSync(join(owned, "lacks.txt"), "utf8") === ownSetUp["lib/sql.ml"]);
    const goalsSoFar = goals();
    const mainBefore = readFileSync(join(owned, "lib/main.ml"), "utf8");
    await own.locator("#ch-say").fill(ownWork[5].words);
    await own.locator("#ch-say").press("Enter");
    await main.getByText(ownWork[5].runs).first().waitFor({ timeout: 90000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — asked to work in a worktree the chat says: " + (await main.innerText()).slice(-500).replace(/\s+/g, " "));
    });
    await main.getByRole("button", { name: "Run it", exact: true }).click();
    await main.getByText(ownWork[5].done).waitFor({ timeout: 60000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — in the worktree the chat says: " + (await main.innerText()).slice(-500).replace(/\s+/g, " "));
    });
    const apart = execFileSync("git", ["-C", owned, "worktree", "list", "--porcelain"], { encoding: "utf8" }).split("\n").filter((line) => line.startsWith("worktree ")).map((line) => line.slice(9)).filter((path) => !path.includes("/.teaide/worktrees/"));
    check("8", "work asked for in a separate worktree makes one worktree", apart.length === 2, apart.join(" "));
    const tree = apart.find((path) => path.endsWith("apart")) ?? "";
    check("8", "and the same turn does the work there", existsSync(join(tree, "lib/main.ml")) && readFileSync(join(tree, "lib/main.ml"), "utf8") === ownApart["lib/main.ml"]);
    check("8", "its command runs there, on the edit", existsSync(join(tree, "apart.txt")) && readFileSync(join(tree, "apart.txt"), "utf8") === ownApart["lib/main.ml"] && !existsSync(join(owned, "apart.txt")));
    check("8", "the main folder keeps its files, and no goal starts", readFileSync(join(owned, "lib/main.ml"), "utf8") === mainBefore && goals() === goalsSoFar);
    check("8", "the project stays one section of the chat list", (await own.locator(".ch-list section h2 strong").filter({ hasText: /^owned$/ }).count()) === 1);
    await own.close();
  });

  await attempt("9", "an edit on the person's own Codex, with no API key", async () => {
    const own = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    await own.goto(opened(coded));
    await own.locator('.hs-dock [data-dock="view:threads"]').click();
    await own.getByRole("button", { name: "New chat in coded", exact: true }).click();
    await own.locator("#ch-say").fill(codedWork[0].words);
    await own.locator("#ch-say").press("Enter");
    const thread = own.locator(".ch-thread");
    const waiting = thread.locator(".ch-live").filter({ has: own.getByText("Waiting for the model to plan the request", { exact: true }) }).getByRole("timer").filter({ hasText: / s$/ }).first();
    await waiting.waitFor({ timeout: 60000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await own.locator(".ch-main").innerText()).slice(-500).replace(/\s+/g, " "));
    });
    const first = await waiting.innerText();
    await own.waitForTimeout(1200);
    const later = await waiting.innerText({ timeout: 2000 }).catch(() => first);
    const seconds = (line) => Number(line.match(/(\d+) s$/)[1]);
    check("9", "while Codex plans, the live line says so and counts the seconds", seconds(later) > seconds(first), `${first} → ${later}`);
    const changed = thread.locator(".ch-changed");
    await changed.waitFor({ timeout: 120000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await own.locator(".ch-main").innerText()).slice(-500).replace(/\s+/g, " "));
    });
    check("9", "the planner's turns end in Changed 2 files", /^Changed 2 files/.test(await changed.innerText()), await changed.innerText());
    check("9", "both files are changed in the clone", Object.entries(codedComments).every(([path, text]) => readFileSync(join(coded, path), "utf8") === text));
    const events = readFileSync(join(coded, ".teaide", "log", "events.jsonl"), "utf8").trim().split("\n").map((line) => JSON.parse(line));
    const planner = events.find((event) => event.kind === "agent.spawned" && event.payload.parent === null)?.payload.agent;
    const planned = events.filter((event) => event.kind === "agent.thought" && event.payload.agent === planner).length;
    check("9", "the planner took 2 turns or more on Codex", planned >= 2, `${planned} turns`);
    const said = await own.locator(".ch-main").innerText();
    check("9", "no code word and no talk of a key", !/model_not_configured|helpers_need_key|helper_on_plan|API key/.test(said), said.slice(-300));
    await changed.click();
    await own.locator('.ed-body[aria-label^="Diff of "]').waitFor({ timeout: 30000 });
    check("9", "Changed opens the diff", true);
    await shot(own, "person-own-codex-edit-1440.png");
    await own.close();
  });

  await attempt("9", "an edit on the person's own Codex in code mode, by its own session", async () => {
    const own = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    await own.goto(opened(codeMode));
    await own.locator('.hs-dock [data-dock="view:threads"]').click();
    await own.getByRole("button", { name: "New chat in codemode", exact: true }).click();
    await own.locator("#ch-say").fill(codedWork[0].words);
    await own.locator("#ch-say").press("Enter");
    const changed = own.locator(".ch-thread .ch-changed");
    await changed.waitFor({ timeout: 120000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await own.locator(".ch-main").innerText()).slice(-500).replace(/\s+/g, " "));
    });
    check("9", "code mode: the turn ends in Changed 2 files", /^Changed 2 files/.test(await changed.innerText()), await changed.innerText());
    check("9", "code mode: both files are changed in the clone", Object.entries(codedComments).every(([path, text]) => readFileSync(join(codeMode, path), "utf8") === text));
    const madeCalls = readFileSync(codeModeCalls, "utf8").split("\n").filter(Boolean);
    check("9", "code mode: its MCP calls did it, with no start_work", madeCalls.includes("session__write") && !madeCalls.includes("node__start_work"), madeCalls.join(" "));
    await own.locator("#ch-say").fill("read lib/lexer.ml 201 times");
    await own.locator("#ch-say").press("Enter");
    const main = own.locator(".ch-main");
    await main.getByText("Paused: used its 200 calls. Continue?").waitFor({ timeout: 120000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await main.innerText()).slice(-500).replace(/\s+/g, " "));
    });
    check("9", "code mode: the same read again and again runs, and at 200 calls the turn pauses and asks to go on", true);
    await main.getByRole("button", { name: "Continue", exact: true }).click();
    await main.getByText("Read it 201 times.").waitFor({ timeout: 60000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — after Continue the chat says: " + (await main.innerText()).slice(-500).replace(/\s+/g, " "));
    });
    check("9", "code mode: Continue lets the turn go on to its end", !(await main.innerText()).includes("Paused: used its"));
    await own.close();
  });

  await attempt("11", "an edit on a code-mode Codex whose first program goes to its own exec", async () => {
    const own = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    await own.goto(opened(execd));
    await own.locator('.hs-dock [data-dock="view:threads"]').click();
    await own.getByRole("button", { name: "New chat in execd", exact: true }).click();
    await own.locator("#ch-say").fill(codedWork[0].words);
    await own.locator("#ch-say").press("Enter");
    const thread = own.locator(".ch-thread");
    const changed = thread.locator(".ch-changed");
    await changed.waitFor({ timeout: 120000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await own.locator(".ch-main").innerText()).slice(-500).replace(/\s+/g, " "));
    });
    check("11", "the plan it guessed before its program failed still ends in Changed 2 files", /^Changed 2 files/.test(await changed.innerText()), await changed.innerText());
    check("11", "both files are changed in the clone", Object.entries(codedComments).every(([path, text]) => readFileSync(join(execd, path), "utf8") === text));
    const said = await own.locator(".ch-main").innerText();
    check("11", "no red line about a text reply without the action", !/without the action TeaIDE needed|could not read/.test(said), said.slice(-300));
    await own.close();
  });

  await attempt("10", "a second message sent while the first moves the chat", async () => {
    const hurry = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    await hurry.goto(launcher.address);
    await hurry.locator('.hs-dock [data-dock="view:threads"]').click();
    await hurry.locator("[data-chat-new]").click();
    await hurry.locator("#ch-say").fill(hurriedOpening);
    await hurry.locator("#ch-say").press("Enter");
    await hurry.locator(".ch-thread .ch-you").first().waitFor({ timeout: 20000 });
    await hurry.locator("#ch-say").fill(hurriedAsk);
    for (let tries = 0; tries < 50 && (await hurry.locator("#ch-say").inputValue()) === hurriedAsk; tries += 1) {
      await hurry.locator("#ch-say").press("Enter");
      await hurry.waitForTimeout(200);
    }
    const thread = hurry.locator(".ch-thread");
    await thread.locator(".ch-changed").waitFor({ timeout: 90000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await thread.innerText()).slice(-600).replace(/\s+/g, " "));
    });
    await thread.getByText(hurriedAnswer, { exact: true }).waitFor({ timeout: 30000 });
    await hurry.waitForTimeout(1500);
    const read = await thread.innerText();
    const order = [hurriedOpening, "Moved to hurried", hurriedAsk, "Changed 2 files"].map((words) => read.indexOf(words));
    check("10", "the thread reads: the first message, the move, the second message, its work", order.every((place, index) => place >= 0 && (index === 0 || place > order[index - 1])), JSON.stringify(order) + " " + read.slice(0, 400).replace(/\s+/g, " "));
    check("10", "each message is said once", read.split(hurriedOpening).length === 2 && read.split(hurriedAsk).length === 2, read.slice(0, 400).replace(/\s+/g, " "));
    check("10", "each message has one answer", read.split("This chat is in hurried now.").length === 2 && read.split(hurriedAnswer).length === 2, read.slice(0, 600).replace(/\s+/g, " "));
    check("10", "the work changed both files", Object.entries(hurriedComments).every(([path, text]) => readFileSync(join(hurried, path), "utf8") === text));
    const goals = readFileSync(join(hurried, ".teaide", "log", "events.jsonl"), "utf8").trim().split("\n").map((line) => JSON.parse(line)).filter((event) => event.kind === "goal.created").map((event) => event.payload.text);
    check("10", "the work carries the second message's words", goals.includes(hurriedAsk), JSON.stringify(goals));
    check("10", "no Not answered and no work box left waiting", !/Not answered|Waiting for the model/.test(read), read.slice(-300).replace(/\s+/g, " "));
    await hurry.close();
  });

  await attempt("7", "the phone", async () => {
    const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, reducedMotion: "reduce" });
    await phone.goto(launcher.address);
    await homeShown(phone, "7", 390);
    await shot(phone, "person-home-390.png");
    await phone.goto(opened(sqlgg));
    await phone.locator('.hs-tray [data-dock="view:threads"]').click({ timeout: 15000 }).catch(async (error) => {
      throw new Error(error.message.split("\n")[0] + " — the phone shows: " + (await phone.locator("body").innerText()).slice(0, 400).replace(/\s+/g, " "));
    });
    const row = phone.locator(".ch-row[data-chat]").filter({ hasText: "open project" }).first();
    await row.click({ timeout: 20000 });
    const changed = phone.locator(".ch-thread .ch-changed").first();
    await changed.waitFor({ timeout: 20000 });
    check("7", "at 390 the chat shows Changed 3 files", /^Changed 3 files/.test(await changed.innerText()));
    await changed.click();
    await phone.locator(".ed-cf-row").first().waitFor({ timeout: 20000 });
    check("7", "at 390 Changed opens Changes with the three files", (await phone.locator(".ed-cf-row").count()) === 3);
    await phone.locator(".ed-cf-row").first().click();
    await phone.locator('.ed-body[aria-label^="Diff of "]').waitFor({ timeout: 20000 }).catch(async (error) => {
      await phone.screenshot({ path: join(scratch, "phone-after-changed.png") });
      throw new Error(error.message.split("\n")[0] + " — after Changed the phone shows: " + (await phone.locator("body").innerText()).slice(0, 300).replace(/\s+/g, " "));
    });
    check("7", "at 390 a file in Changes opens its diff", true);
    await phone.close();
  });

  check("1", "no page errors on the launcher's page", errors.length === 0, errors.join(" | "));
} catch (error) {
  check("0", "the path ran", false, error.message);
} finally {
  await browser?.close();
  for (const core of cores) stop(core);
  try { execFileSync(program, ["daemon", "stop"], { env, stdio: "ignore", timeout: 30000 }); } catch {}
}

await attempt("5", "Share signed out and signed in, with a guest and no LAN route (guest-cloud.mjs, at 1440 and 390)", async () => {
  const said = execFileSync("node", [join(here, "guest-cloud.mjs"), build], { cwd: here, encoding: "utf8", timeout: 400000, stdio: ["ignore", "pipe", "pipe"] });
  const failures = said.split("\n").filter((line) => line.startsWith("FAIL"));
  check("5", "Share's suite passes", failures.length === 0, failures.join(" | "));
});

const failed = results.filter((result) => !result.ok && !result.waiting);
const waiting = results.filter((result) => !result.ok && result.waiting);
console.log(`person-path: ${results.length - failed.length - waiting.length} ok, ${waiting.length} pending on chat-move, ${failed.length} failed`);
process.exit(failed.length === 0 ? 0 : 1);
