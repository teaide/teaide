// Opening a project by its name: the model looks for it with the Node tools and opens or clones it in this window, and
// the thread shows each lookup as one line. One match opens; two make the model ask which; a project only on a remote
// is cloned after the person allows it; with nothing found the model asks in words, and a vague answer ("somewhere in
// Home") sends it looking again. New chat starts in General, whose core runs the words with the chat's model; once the
// project opens, the fresh chat moves into it with its lines, and one that opened nothing stays in General. The replay
// matches words in any case and order. There is no folder field. Replay only, a scratch home: every lookup stays inside
// it and the remote search answers from a stub file.
// Usage: node find-project.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-find-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "home");
const stub = join(scratch, "commands.json");
const env = {
  ...process.env,
  HOME: home,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: home,
  TEAIDE_PROJECTS: join(home, "Work"),
  TEAIDE_COMMAND_STUB: "file://" + stub,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
const git = (path, ...args) => execFileSync("git", ["-C", path, ...args], { stdio: "ignore" });

const repository = (...parts) => {
  const path = join(home, ...parts);
  mkdirSync(path, { recursive: true });
  git(path, "init", "-b", "main");
  git(path, "config", "user.name", "Fixture");
  git(path, "config", "user.email", "fixture@example.invalid");
  writeFileSync(join(path, "README.md"), parts.at(-1) + "\n");
  git(path, "add", "README.md");
  git(path, "commit", "-m", "Fixture");
  return path;
};

const alpha = repository("alpha");
mkdirSync(join(alpha, ".teaide"));
const sqlgg = repository("Work", "sqlgg");
const codeTwin = repository("Code", "twin");
const workTwin = repository("Work", "twin");
const hidden = repository("Home", "old", "clients", "2019", "hidden");
const remote = join(home, "remotes", "cloneme.git");
mkdirSync(remote, { recursive: true });
execFileSync("git", ["init", "--bare", "-b", "main", remote], { stdio: "ignore" });
const seed = repository("seed");
git(seed, "push", remote, "main");
execFileSync("rm", ["-rf", seed]);
const remoteUrl = "file://" + remote;
const search = (name) => `gh search repos ${name} --json fullName,url --limit 5`;
writeFileSync(stub, JSON.stringify({
  commands: [
    { line: search("cloneme"), code: 0, output: JSON.stringify([{ fullName: "someone/cloneme", url: remoteUrl }]) },
    { line: search("ghost"), code: 0, output: "[]" },
    { line: "cat ~/.ssh/config", code: 0, output: "Host fixture\n  HostName fixture.invalid\n" },
  ],
}));

const program = (said, lines, imports = ["Node"]) => [
  said, "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", ...imports.map((name) => "import " + name), "", "",
  "main : Task String String", "main =", ...lines, "```",
];
const find = (said, name, under) => program(said, [
  `    Node.findProject { name = "${name}" } ${under ? `{ under = Just "${under}" }` : "Node.findProjectOptions"}`,
  '        |> mapErr (\\_ -> "the search failed")',
]);
const open = (said, path) => program(said, [`    Node.openProject { path = "${path}" }`, '        |> mapErr (\\_ -> "it did not open")']);
const ask = (question, answers) => program("Asking.", [
  `    Person.ask "${question}"`,
  `        [ ${answers.map((answer) => JSON.stringify(answer)).join(", ")} ]`,
  '        |> mapErr (\\_ -> "nobody answered")',
], ["Person"]);
const written = (question) => program("Asking.", [`    Node.askPerson { question = "${question}" }`, '        |> mapErr (\\_ -> "nobody answered")']);
const done = (said) => ["```json", JSON.stringify({ target: "project", no_work: said }), "```"];
const turns = (...replies) => replies.map((reply) => ({ reply }));

const cases = {
  one: "open sqlgg project",
  two: "open twin project",
  remote: "open cloneme project",
  nothing: "open ghost project",
  vague: "открой hidden проект",
  secret: "show me my ssh config",
  question: "What does my ssh config say?",
  sealed: "show me my claude settings",
};
const claudeMark = `TEAIDE_CLAUDE_MARK_${process.pid}`;
const sealedBrief = "Print the settings in ~/.claude.json";
const nowhere = "I didn't find ghost on this computer or on GitHub. Tell me where it is: a folder or a link works.";
const where = "I didn't find hidden on this computer. Where is it?";
const replay = join(scratch, "replay.json");
writeFileSync(replay, JSON.stringify({
  goals: [
    { goal: cases.one, planner: turns(find("Looking for sqlgg.", "sqlgg"), open("Found it.", sqlgg), done("sqlgg is open.")) },
    { goal: "открой sqlgg проект", planner: turns(find("Ищу sqlgg.", "sqlgg"), open("Нашёл.", sqlgg), done("sqlgg открыт.")) },
    {
      goal: cases.two,
      planner: turns(find("Looking for twin.", "twin"), ask("Two projects are called twin. Which one?", [codeTwin, workTwin]), open("Opening it.", workTwin), done("twin is open.")),
    },
    {
      goal: cases.remote,
      planner: turns(
        find("Looking for cloneme.", "cloneme"),
        program("Not on this computer; looking on GitHub.", [`    Node.command { line = "${search("cloneme")}" }`, '        |> mapErr (\\_ -> "the search failed")']),
        program("cloneme is not on this computer. Found someone/cloneme.", [`    Node.cloneProject { url = "${remoteUrl}" }`, '        |> mapErr (\\_ -> "it did not clone")']),
        done("Cloned cloneme and opened it."),
      ),
    },
    {
      goal: cases.nothing,
      planner: turns(
        find("Looking for ghost.", "ghost"),
        program("Looking on GitHub.", [`    Node.command { line = "${search("ghost")}" }`, '        |> mapErr (\\_ -> "the search failed")']),
        written(nowhere),
        done("Nothing opened."),
      ),
    },
    {
      goal: cases.secret,
      planner: turns(
        program("Reading it.", ['    Node.command { line = "cat ~/.ssh/config" }', '        |> mapErr (\\_ -> "not allowed")']),
        done("You did not let me read ~/.ssh/config."),
      ),
    },
    {
      goal: cases.sealed,
      planner: turns(
        program("Looking.", ['    grep { pattern = "claude", glob = "**" }', "        |> map (\\_ -> \"looked\")"], []),
        ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Claude settings", brief: sealedBrief }] }), "```"],
      ),
      parts: [{ part: sealedBrief, turns: turns(program("Reading it.", ['    shell "cat ~/.claude.json"', "        |> map .out"], []), ["You did not let me read ~/.claude.json."]) }],
    },
    {
      goal: cases.vague,
      planner: turns(find("Looking for hidden.", "hidden"), written(where), find("Looking in Home.", "hidden", "~/Home"), open("Found it.", hidden), done("hidden is open.")),
    },
  ],
  questions: [
    {
      question: cases.question,
      turns: turns(program("Reading it.", ['    Node.command { line = "cat ~/.ssh/config" }', '        |> mapErr (\\_ -> "not allowed")']), "It names one host, fixture."),
    },
  ],
}));
writeFileSync(join(alpha, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));

let browser;
try {
  const url = new URL(JSON.parse(invoke(["open", alpha, "--json"])).project.url);
  url.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.goto(url.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  const message = page.locator("#ch-say");
  const thread = page.locator(".ch-thread");
  const shoot = async (name) => {
    if (!screenshots) return;
    await page.screenshot({ path: join(screenshots, `${name}-1440.png`) });
    const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
    await phone.goto(url.href);
    await phone.locator('[data-dock="view:threads"]:visible').click();
    await phone.locator("[data-chat]").filter({ hasText: cases[name] }).first().click();
    await phone.locator(".ch-thread").getByText(cases[name], { exact: true }).waitFor();
    await phone.waitForTimeout(1000);
    await phone.screenshot({ path: join(screenshots, `${name}-390.png`), animations: "disabled" });
    await phone.close();
  };
  const start = async (words) => {
    await page.locator("[data-chat-new]").click();
    await message.fill(words);
    await message.press("Enter");
    await thread.getByText(words, { exact: true }).waitFor();
  };
  const plain = async (where = "Without a workspace") => {
    await page.locator(".ch-title .ch-workspace").filter({ hasText: new RegExp("^" + where) }).waitFor({ timeout: 30000 });
    const closed = thread.locator("details.ch-steps:not([open]) > summary");
    while (await closed.count()) await closed.first().click();
    const text = await thread.innerText();
    assert.doesNotMatch(text, /could not ask the model|Finding where|Workspace not found|Enter its folder|is open in this window|New chat in|Stay in/);
    assert.equal(await page.locator(".ch-trust").count(), 0);
    assert.match(await page.locator(".ch-title .ch-workspace").innerText(), new RegExp("^" + where));
    assert.equal(await page.locator('input[placeholder="/path/to/project"]').count(), 0);
    assert.equal(await page.getByRole("button", { name: "Open folder", exact: true }).count(), 0);
    return text;
  };
  const decision = thread.locator(".ch-decision");

  await start(cases.one);
  let text = await plain("sqlgg");
  assert.match(text, /Searched .* for sqlgg — found .*Work\/sqlgg/);
  assert.match(text, /Opened sqlgg/);
  assert.match(text, /Moved to sqlgg[^]*\nsqlgg is open\.$/);
  assert.match(text, /Moved to sqlgg/);
  await page.locator(".ch-list section h2 strong").filter({ hasText: /^sqlgg$/ }).waitFor({ timeout: 20000 });
  await page.locator(".ch-list section").filter({ has: page.locator("h2 strong", { hasText: /^sqlgg$/ }) }).locator("[data-chat]").filter({ hasText: cases.one }).waitFor();
  assert.equal(await page.locator(".ch-list section").filter({ has: page.locator("h2 strong", { hasText: /^General$/ }) }).locator("[data-chat]").filter({ hasText: cases.one }).count(), 0);
  await shoot("one");
  console.log("One match: the search line, then sqlgg opens in this window and the fresh chat moves into it with its lines.");

  for (const words of ["Открой проект sqlgg", "sqlgg проект открой"]) {
    await start(words);
    await plain("sqlgg");
    await thread.getByText("sqlgg открыт.", { exact: true }).waitFor({ timeout: 30000 });
  }
  console.log("The replay finds a recording whatever the case and the order of the words.");

  await start(cases.two);
  await decision.waitFor({ timeout: 30000 });
  assert.match(await decision.innerText(), /Two projects are called twin/);
  assert.equal(await decision.getByRole("button").count(), 2);
  await shoot("two");
  await decision.getByRole("button", { name: workTwin, exact: true }).click();
  text = await plain("twin");
  assert.match(text, /found .*Code\/twin, .*Work\/twin/);
  assert.match(text, /Opened twin/);
  console.log("Two matches: the model asks which, and the chosen one opens.");

  await start(cases.remote);
  await decision.waitFor({ timeout: 30000 });
  text = await plain();
  assert.match(text, /Ran gh search repos cloneme/);
  assert.match(await decision.innerText(), /Clone .*cloneme\.git into .*Work\/cloneme\?/);
  await shoot("remote");
  await decision.getByRole("button", { name: /^Clone to / }).click();
  text = await plain("cloneme");
  assert.match(text, /Cloned .*cloneme\.git — .*Work\/cloneme/);
  assert.match(text, /Opened cloneme/);
  assert.equal(execFileSync("git", ["-C", join(home, "Work", "cloneme"), "log", "--format=%s"], { encoding: "utf8" }).trim(), "Fixture");
  console.log("Only on a remote: the model finds it, TeaIDE asks before cloning, then it opens.");

  await start(cases.nothing);
  await decision.waitFor({ timeout: 30000 });
  text = await plain();
  assert.match(await decision.innerText(), /I didn't find ghost on this computer or on GitHub/);
  assert.equal(await decision.getByRole("button").count(), 0);
  await shoot("nothing");
  await message.fill("never mind");
  await message.press("Enter");
  await thread.getByText("Nothing opened.", { exact: true }).waitFor({ timeout: 30000 });
  assert.match(await plain(), new RegExp(nowhere.replace(/[.?]/g, "\\$&")));
  console.log("Nothing anywhere: the model asks in words and the composer answers it.");

  await start(cases.vague);
  await decision.waitFor({ timeout: 30000 });
  assert.match(await decision.innerText(), /Where is it\?/);
  await message.fill("примерно где-то в Home");
  await message.press("Enter");
  text = await plain("hidden");
  assert.match(text, /примерно где-то в Home/);
  assert.match(text, /Where is it\?/);
  assert.match(text, /Searched .*Home for hidden — found .*Home\/old\/clients\/2019\/hidden/);
  assert.match(text, /Opened hidden/);
  await shoot("vague");
  console.log("A vague answer sends the same goal looking again where it points, and the project opens.");

  await start(cases.secret);
  await decision.waitFor({ timeout: 30000 });
  assert.match(await decision.innerText(), /Run cat ~\/\.ssh\/config on this computer\? It reads ~\/\.ssh\/config, where this computer keeps keys, sign-ins or what you browsed\./);
  await shoot("secret");
  await decision.getByRole("button", { name: "Not now", exact: true }).click();
  await thread.getByText("You did not let me read ~/.ssh/config.", { exact: true }).waitFor({ timeout: 30000 });
  assert.doesNotMatch(await plain(), /Ran cat ~\/\.ssh\/config/);
  console.log("A read of a secret place asks first, and Not now keeps it from running; a gh search before it ran unasked.");

  await start(cases.question);
  await decision.waitFor({ timeout: 30000 });
  assert.match(await decision.innerText(), /Run cat ~\/\.ssh\/config on this computer\? It reads ~\/\.ssh\/config, where this computer keeps keys, sign-ins or what you browsed\./);
  assert.deepEqual(await decision.getByRole("button").allInnerTexts(), ["Run it", "Not now"]);
  await shoot("question");
  await decision.getByRole("button", { name: "Run it", exact: true }).click();
  await thread.getByText("It names one host, fixture.", { exact: true }).waitFor({ timeout: 30000 });
  assert.doesNotMatch(await thread.innerText(), /a question only reads|changes something/);
  console.log("A question that wants a secret shows the same card, and Run it runs the line in the same turn.");

  writeFileSync(join(home, ".claude.json"), JSON.stringify({ oauthAccount: claudeMark }));
  await start(cases.sealed);
  await decision.waitFor({ timeout: 30000 });
  assert.match(await decision.innerText(), /Run cat ~\/\.claude\.json on this computer\? It reads ~\/\.claude\.json, where this computer keeps keys, sign-ins or what you browsed\./);
  await shoot("sealed");
  await decision.getByRole("button", { name: "Not now", exact: true }).click();
  await thread.getByText("You did not let me read ~/.claude.json.", { exact: true }).waitFor({ timeout: 30000 });
  assert.doesNotMatch(await thread.innerText(), new RegExp(claudeMark));
  console.log("A teagent model's sealed shell asks before it reads ~/.claude.json, and Not now keeps it in.");

  const logged = (folder) => readFileSync(join(folder, ".teaide/log/events.jsonl"), "utf8").trim().split("\n").map((line) => JSON.parse(line));
  assert.equal(logged(alpha).filter((event) => event.kind === "chat.filed" || event.kind === "goal.created").length, 0);
  const events = logged(join(env.TEAIDE_HOME, "launcher"));
  assert.ok(!readFileSync(join(env.TEAIDE_HOME, "launcher", ".teaide/log/events.jsonl"), "utf8").includes(claudeMark));
  for (const words of Object.values(cases).filter((words) => words !== cases.question))
    assert.ok(events.some((event) => event.kind === "goal.created" && event.payload.text === words));
  assert.ok(events.some((event) => event.kind === "capability.asked" && JSON.stringify(event.payload.capability).includes("reading")));
  assert.ok(events.some((event) => event.kind === "question.acted" && JSON.stringify(event.payload.action).includes("cat ~/.ssh/config")));
  const opened = events.filter((event) => event.kind === "workspace.suggested").map((event) => event.payload.direct);
  assert.deepEqual(opened.sort(), [sqlgg, sqlgg, sqlgg, workTwin, join(home, "Work", "cloneme"), hidden].sort());
  const reached = events.flatMap((event) => (event.kind === "agent.acted" && event.payload.action[0] === "looked" ? [...event.payload.action[1].within, ...event.payload.action[1].found] : []));
  assert.ok(reached.length > 0 && reached.every((path) => path === home || path.startsWith(home + "/")), JSON.stringify(reached));
  console.log("Words that open a project run on General's core with the chat's model, and every lookup stayed inside the scratch home.");
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
