// Where a chat runs, decided by the model in the turn itself. New chat at the top starts in General and its first
// message runs at once on General's core: with no model anywhere it ends in words (the Model setup message), and once
// the window's project has one, General takes it and answers a general question there, with no filing step. Words
// about a project's files make the model call move_chat in the same turn: the chat moves into that project, the thread
// says so with one Moved line, and the request goes on in that project's core, with the chat's model, while the
// composer offers Stop. The replay is one recording for both cores: General's turn moves, sqlgg's finds the chat there
// already and works. Asked for a new worktree from fresh main, the chat turn calls chat_worktree: origin/main is
// fetched, the worktree is made from it, the thread shows one Made worktree line and the header names the worktree.
// Replay only, a scratch home.
// Usage: node chat-moves.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdtempSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-moves-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "state");
const work = join(scratch, "Work");
const env = {
  ...process.env,
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_PROJECTS: work,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
const repository = (path) => {
  mkdirSync(path, { recursive: true });
  const git = (...args) => execFileSync("git", ["-C", path, ...args], { stdio: "ignore" });
  git("init", "-b", "main");
  git("config", "user.name", "Fixture");
  git("config", "user.email", "fixture@example.invalid");
  writeFileSync(join(path, "README.md"), "sqlgg: a SQL code generatr\n");
  git("add", "README.md");
  git("commit", "-m", "Fixture");
  mkdirSync(join(path, ".teaide"), { recursive: true });
  return path;
};
const program = (said, lines) => [said, "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "import Node", "", "", "main : Task String String", "main =", ...lines, "```"];
const done = (said) => ["```json", JSON.stringify({ target: "project", no_work: said }), "```"];

const alpha = repository(join(scratch, "alpha"));
const sqlgg = repository(join(work, "sqlgg"));
const remote = join(scratch, "remotes", "sqlgg.git");
mkdirSync(join(scratch, "remotes"), { recursive: true });
const run = (...args) => execFileSync("git", args, { stdio: "ignore" });
run("init", "-q", "--bare", "-b", "main", remote);
run("-C", sqlgg, "remote", "add", "origin", remote);
run("-C", sqlgg, "push", "-q", "origin", "main");
run("-C", sqlgg, "fetch", "-q", "origin");
const upstream = join(scratch, "upstream");
run("clone", "-q", remote, upstream);
run("-C", upstream, "config", "user.name", "Fixture");
run("-C", upstream, "config", "user.email", "fixture@example.invalid");
writeFileSync(join(upstream, "CHANGES.md"), "Fresh on main\n");
run("-C", upstream, "add", "CHANGES.md");
run("-C", upstream, "commit", "-q", "-m", "Fresh on main");
run("-C", upstream, "push", "-q", "origin", "main");
const fresh = execFileSync("git", ["-C", upstream, "rev-parse", "HEAD"], { encoding: "utf8" }).trim();
const eggs = "How long should I boil eggs for a soft yolk?";
const eggsAnswer = "Six and a half minutes from boiling water gives a soft yolk.";
const paragraphs = "Напиши три абзаца о том, как варить яйца";
const written = ["Положите яйца в кастрюлю и залейте холодной водой.", "Доведите воду до кипения и варите шесть минут для мягкого желтка.", "Переложите яйца в холодную воду, чтобы они легко чистились."];
const fix = "Fix the typo in the sqlgg README";
const fixed = "Fixed the typo in README.md.";
const worktreeAsk = "Open sqlgg in a new worktree from fresh main";
const worktreeSaid = "The chat is now in the new worktree sqlgg-fresh, made from a fresh origin/main.";
const windowScript = join(scratch, "window.json");
writeFileSync(windowScript, JSON.stringify({
  questions: [
    { question: eggs, turns: [{ reply: eggsAnswer }, { reply: eggsAnswer }, { reply: eggsAnswer }] },
    { question: paragraphs, turns: [{ reply: written.join("\n\n") }, { reply: written.join("\n\n") }, { reply: written.join("\n\n") }] },
    {
      question: worktreeAsk,
      turns: [
        { reply: program("", ['    Node.chatWorktree { base = Just "origin/main", name = Just "sqlgg-fresh" }', '        |> mapErr (\\_ -> "no worktree")', '        |> map (\\_ -> "made")']).join("\n") },
        { reply: worktreeSaid },
      ],
    },
  ],
  goals: [{
    goal: fix,
    planner: [
      { reply: program("This is about sqlgg's files, so the chat goes there.", ['    Node.moveChat { project = "sqlgg" }', '        |> mapErr (\\_ -> "it did not move")']) },
      { wait: 4, reply: program("Reading the README.", ['    grep { pattern = "generatr", glob = "README.md" } |> map (\\_ -> "Found")']) },
      { reply: done(fixed) },
    ],
  }],
}));

let browser;
let page;
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
const logged = (folder) => existsSync(join(folder, ".teaide/log/events.jsonl")) ? readFileSync(join(folder, ".teaide/log/events.jsonl"), "utf8").trim().split("\n").map((line) => JSON.parse(line)) : [];
try {
  invoke(["open", sqlgg, "--json"]);
  const address = new URL(JSON.parse(invoke(["open", alpha, "--json"])).project.url);
  address.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  const say = page.locator("#ch-say");
  const thread = page.locator(".ch-thread");
  const header = page.locator(".ch-title .ch-workspace");
  const folder = (name) => page.locator(".ch-list section").filter({ has: page.locator("h2 strong", { hasText: new RegExp("^" + name + "$") }) });
  const general = join(home, "launcher");
  const ask = async (words) => {
    await page.locator("[data-chat-new]").click();
    await say.fill(words);
    await say.press("Enter");
  };

  await ask(eggs);
  const started = Date.now();
  await page.getByRole("alert", { name: "No model yet" }).waitFor({ timeout: 20000 });
  check("with no model anywhere, New chat ends in the Model setup message, in words", Date.now() - started < 20000);
  check("and nothing says it is finding where the chat belongs", !/Finding where|could not ask the model/.test(await page.locator(".ch-main").innerText()));

  mkdirSync(join(alpha, ".teaide"), { recursive: true });
  writeFileSync(join(alpha, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: windowScript }));
  await ask(eggs);
  await thread.getByText(eggsAnswer, { exact: true }).waitFor({ timeout: 30000 });
  check("a general question from New chat is answered at once, with no filing step", !/Finding where|This is about|Moved to/.test(await thread.innerText()));
  check("it stays without a workspace", /^Without a workspace/.test(await header.innerText()), await header.innerText());
  await folder("Without a workspace").locator("[data-chat]").filter({ hasText: eggs }).waitFor({ timeout: 20000 });
  check("General took the window's model, and its own core kept the answer",
    existsSync(join(general, ".teaide", "model.json")) && readFileSync(join(general, ".teaide/chat/journal.jsonl"), "utf8").includes(eggsAnswer) && !(existsSync(join(alpha, ".teaide/chat/journal.jsonl")) && readFileSync(join(alpha, ".teaide/chat/journal.jsonl"), "utf8").includes(eggsAnswer)));
  if (screenshots) await page.screenshot({ path: join(screenshots, "moves-general-1440.png") });

  await ask(paragraphs);
  await thread.getByText(written[2], { exact: true }).waitFor({ timeout: 30000 });
  const writing = await thread.innerText();
  check("words asking for text are one model turn: the answer, with no action lines and no planner narration",
    (await thread.locator(".ch-act-verb").count()) === 0 && !/задачи для агентов|Рабочая область|Searched|Waiting for the model to plan/.test(writing), writing);
  check("and no work was started for them", !logged(general).some((event) => event.kind === "goal.created" && event.payload.text === paragraphs));
  if (screenshots) await page.screenshot({ path: join(screenshots, "moves-paragraphs-1440.png") });

  await ask(fix);
  await thread.locator(".ch-act").filter({ hasText: /^Moved to sqlgg/ }).first().waitFor({ state: "attached", timeout: 30000 });
  await header.filter({ hasText: /^sqlgg/ }).waitFor({ timeout: 30000 });
  check("work on sqlgg's files moves the chat into sqlgg in the same turn, with one Moved line", (await thread.locator(".ch-act").filter({ hasText: /^Moved to sqlgg/ }).count()) === 1, await thread.innerText());
  await page.locator(".ch-composer").getByRole("button", { name: "Stop", exact: true }).waitFor({ timeout: 30000 });
  check("while the request runs in sqlgg the composer offers Stop", true);
  if (screenshots) await page.screenshot({ path: join(screenshots, "moves-sqlgg-working-1440.png") });
  await thread.getByText(fixed, { exact: true }).waitFor({ timeout: 60000 });
  const sqlggGoals = logged(sqlgg).filter((event) => event.kind === "goal.created" && event.payload.text === fix);
  check("the request went on in sqlgg's own core", sqlggGoals.length === 1);
  check("and it worked on sqlgg's files", logged(sqlgg).some((event) => event.kind === "agent.acted" && JSON.stringify(event.payload.action).includes("generatr")));
  await folder("sqlgg").locator("[data-chat]").filter({ hasText: fix }).waitFor({ timeout: 20000 });
  check("the chat is listed once, under sqlgg", (await page.locator(".ch-list [data-chat]").filter({ hasText: fix }).count()) === 1);

  const unfolded = () => thread.locator(".ch-steps").evaluateAll((folds) => folds.forEach((fold) => (fold.open = true)));
  await unfolded();
  const order = await thread.innerText();
  check("the words come first, then the move, then sqlgg's answer", order.indexOf(fix) >= 0 && order.indexOf(fix) < order.indexOf("Moved to sqlgg") && order.indexOf("Moved to sqlgg") < order.indexOf(fixed), order);
  const places = readFileSync(join(home, "chats/places.jsonl"), "utf8");
  check("the places journal says the chat left General for sqlgg", places.includes('"left"'));
  if (screenshots) await page.screenshot({ path: join(screenshots, "moves-sqlgg-1440.png") });

  const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, colorScheme: "dark", reducedMotion: "reduce", isMobile: true, hasTouch: true });
  await phone.goto(address.href);
  await phone.locator('.hs-tray [data-dock="view:threads"]').click();
  await phone.locator(".ch-row[data-chat]").filter({ hasText: fix }).click();
  await phone.locator(".ch-thread .ch-act").filter({ hasText: /^Moved to sqlgg/ }).first().waitFor({ state: "attached", timeout: 20000 });
  check("on a phone the moved chat opens with its Moved line", true);
  if (screenshots) await phone.screenshot({ path: join(screenshots, "moves-sqlgg-390.png") });
  await phone.close();

  await say.fill(worktreeAsk);
  await say.press("Enter");
  await thread.getByText(worktreeSaid, { exact: true }).waitFor({ timeout: 60000 });
  await header.filter({ hasText: /^sqlgg · sqlgg-fresh/ }).waitFor({ timeout: 30000 });
  await unfolded();
  const made = thread.locator(".ch-act").filter({ hasText: /^Made worktree sqlgg-fresh/ });
  check("asked for a new worktree from fresh main, the thread shows one Made worktree line from origin/main",
    (await made.count()) === 1 && /from origin\/main/.test(await made.innerText()), await thread.innerText());
  check("and the header names the worktree", /^sqlgg · sqlgg-fresh$/.test(await header.innerText()), await header.innerText());
  check("origin/main was fetched first: the new branch starts at the commit pushed after sqlgg last fetched",
    execFileSync("git", ["-C", sqlgg, "rev-parse", "sqlgg-fresh"], { encoding: "utf8" }).trim() === fresh);
  check("the thread never narrates its tooling", !/[Ss]hell .*(unavailable|недоступ)|which calls|какие вызовы/.test(await thread.innerText()));
  if (screenshots) await page.screenshot({ path: join(screenshots, "moves-worktree-1440.png") });

  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
  if (page) console.log("thread: " + (await page.locator(".ch-main").innerText().catch(() => "")).slice(0, 1500));
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failed === 0 ? "chat-moves: all passed" : `chat-moves: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
