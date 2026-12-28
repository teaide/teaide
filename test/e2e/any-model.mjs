// Every model is first-class: the same five chats run on each transport, from one scenario (fake-models.mjs), and
// must end the same way. "Hello, how does this work?" on Home is answered in its chat (its planner told that General
// holds no project, to answer a greeting rather than say there is no work, in the language of the latest message), and
// a follow-up in Russian goes on in that chat with a reply, in no new chat. A general question is answered in General with no action lines; "Fix the typo in the sqlgg
// README" starts work (start_work), whose planner moves the chat (move_chat) and works in sqlgg; "открой sqlgg" in a
// fresh chat moves it into sqlgg; a web question asks for the web (Capabilities.request), Allow once, then one search
// and one page read, stubbed. Transports: replay (teagent), a fake Codex app server that calls TeaIDE's tools over
// MCP, and a fake OpenAI-compatible endpoint (Qwen). Scratch homes, TEAIDE_TRUST=yes, no network.
// Usage: node any-model.mjs [build dir] [screenshots dir] [transport…].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";
import { replayScript, startOpenai, writeCodex } from "./fake-models.mjs";

const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const chosen = process.argv.slice(4);
const core = join(build, "core/bin/main.exe");

const call = (elm, imports, name, args) => ({ elm, imports, mcp: [name, args] });
const words = {
  general: "What is the capital of France?",
  fix: "Fix the typo in the sqlgg README",
  open: "открой sqlgg",
  web: "How long should I boil eggs for a soft yolk?",
  hello: "Hello, how does this work?",
  why: "А почему ты отвечаешь мне на русском?",
  plan: "Is the README any good?",
};
const said = {
  general: "Paris is the capital of France.",
  started: "On it.",
  fixed: "Fixed the typo in README.md.",
  opened: "sqlgg is open in this chat.",
  web: "For a soft yolk, cook the eggs 6 to 7 minutes in water that already boils.",
  hello: "Hello! I'm the agent inside TeaIDE: ask me anything, or tell me what to build, and I answer or do it here.",
  plan: "It is one line, with a typo.",
  why: "Я отвечаю на языке вашего последнего сообщения.",
};
const noWork = (text) => ["```json", JSON.stringify({ target: "project", no_work: text }), "```"].join("\n");
const soft = "how long to boil eggs soft yolk";
const planning = (first, second) =>
  call(`Node.plan { steps = [ Node.${first} "Read it", Node.${second} "Judge it" ] }`, ["Node"], "node__plan", { steps: [[first.toLowerCase(), "Read it"], [second.toLowerCase(), "Judge it"]] });
const scenario = {
  asks: [
    { words: words.plan, calls: [planning("Doing", "Todo"), planning("Done", "Doing"), planning("Done", "Done")], say: said.plan },
    { words: words.general, calls: [], say: said.general },
    { words: words.fix, calls: [call('Node.startWork { work = Just Node.New }', ["Node"], "node__start_work", { work: "new" })], say: said.started },
    { words: words.open, calls: [call('Node.moveChat { project = "sqlgg" }', ["Node"], "node__move_chat", { project: "sqlgg" })], say: said.opened },
    {
      words: words.web,
      calls: [
        call(`Capabilities.request { capability = Capabilities.Web, why = "${soft}" }`, ["Capabilities"], "capabilities__request", { capability: "web", why: soft }),
        call(`Web.search { query = "${soft}" }`, ["Web"], "web__search", { query: soft }),
        call('Web.fetch { url = "https://example.com/eggs" }', ["Web"], "web__fetch", { url: "https://example.com/eggs" }),
      ],
      say: said.web,
    },
  ],
  plans: [
    { words: words.why, turns: [{ say: noWork(said.why) }] },
    { words: words.hello, turns: [{ say: noWork(said.hello) }] },
    {
      words: words.fix,
      turns: [
        { call: call('Node.moveChat { project = "sqlgg" }', ["Node"], "node__move_chat", { project: "sqlgg" }) },
        { say: ["Reading the README.", "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task String String", "main =", '    grep { pattern = "generatr", glob = "README.md" } |> map (\\_ -> "Found")', "```"].join("\n") },
        { say: ["```json", JSON.stringify({ target: "project", no_work: said.fixed }), "```"].join("\n") },
      ],
    },
  ],
};

let failed = 0;
const check = (transport, name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  [${transport}] ${name}${ok || !detail ? "" : " — " + detail.slice(0, 600)}`);
};

const run = async (transport) => {
  const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-any-")));
  const home = join(scratch, "state");
  const work = join(scratch, "Work");
  const fakes = join(scratch, "bin");
  mkdirSync(fakes);
  const stub = join(scratch, "web.json");
  writeFileSync(stub, JSON.stringify({
    searches: [{ query: soft, results: [{ title: "Soft-boiled eggs: the exact timing", url: "https://example.com/eggs", snippet: "6 minutes for runny, 7 for soft." }] }],
    pages: [{ url: "https://example.com/eggs", html: "<html><body><h1>Soft-boiled eggs</h1><p>6 minutes gives a runny yolk, 7 a soft one.</p></body></html>" }],
  }));
  const scenarioFile = join(scratch, "scenario.json");
  writeFileSync(scenarioFile, JSON.stringify(scenario));
  const heardOpenai = [];
  const openai = transport === "qwen" ? await startOpenai(scenario, (request) => heardOpenai.push(request)) : undefined;
  if (transport === "codex") writeCodex(fakes, scenarioFile);
  const model =
    transport === "replay"
      ? { provider: "replay", script: join(scratch, "replay.json") }
      : transport === "codex"
        ? { provider: "codex", model: "gpt-6-luna", effort: "medium" }
        : { provider: "openai", base_url: openai.url, model: "qwen3-coder" };
  if (transport === "replay") writeFileSync(model.script, JSON.stringify(replayScript(scenario)));
  const env = {
    ...process.env,
    PATH: fakes + ":" + process.env.PATH,
    TEAIDE_HOME: home,
    TEAIDE_CONFIG: join(scratch, "config"),
    XDG_CONFIG_HOME: join(scratch, "xdg"),
    TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
    TEAIDE_PROJECTS: work,
    TEAIDE_WEB_STUB: "file://" + stub,
    TEAIDE_TRUST: "yes",
    TEAIDE_KEYCHAIN: "off",
    OPENAI_API_KEY: "fake-key",
    NO_PROXY: "127.0.0.1,localhost",
    no_proxy: "127.0.0.1,localhost",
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
    mkdirSync(join(path, ".teaide"), { recursive: true, mode: 0o700 });
    return path;
  };
  const alpha = repository(join(scratch, "alpha"));
  const sqlgg = repository(join(work, "sqlgg"));
  for (const folder of [alpha, join(home, "launcher")]) {
    mkdirSync(join(folder, ".teaide"), { recursive: true, mode: 0o700 });
    writeFileSync(join(folder, ".teaide", "model.json"), JSON.stringify(model));
  }
  const logged = (folder) => (existsSync(join(folder, ".teaide/log/events.jsonl")) ? readFileSync(join(folder, ".teaide/log/events.jsonl"), "utf8").trim().split("\n").map((line) => JSON.parse(line)) : []);
  const general = join(home, "launcher");
  let browser;
  let page;
  try {
    invoke(["open", sqlgg, "--json"]);
    const address = new URL(JSON.parse(invoke(["open", alpha, "--json"])).project.url);
    address.searchParams.set("workspace", "home");
    browser = await chromium.launch({ channel: "chrome", headless: true });
    page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
    const errors = [];
    page.on("pageerror", (error) => errors.push(String(error)));
    const launcher = new URL(JSON.parse(invoke(["open", general, "--json"])).project.url);
    launcher.searchParams.set("workspace", "home");
    await page.goto(launcher.href);
    const home = page.locator("#hs-ask-top");
    await home.waitFor({ timeout: 30000 });
    await home.fill(words.hello);
    await home.press("Enter");
    await page.locator('.hs-dock [data-dock="view:threads"]').click();
    const say = page.locator("#ch-say");
    const thread = page.locator(".ch-thread");
    const header = page.locator(".ch-title .ch-workspace");
    const rows = page.locator(".ch-row[data-chat]");
    const shot = async (name) => screenshots && page.screenshot({ path: join(screenshots, `any-${transport}-${name}-1440.png`) });

    await rows.filter({ hasText: words.hello }).first().click({ timeout: 30000 });
    await thread.getByText(said.hello, { exact: true }).waitFor({ timeout: 60000 });
    check(transport, "a greeting on Home gets a direct answer in its chat, with no Searched step and no word of no work",
      (await thread.locator(".ch-act-verb").count()) === 0 && !/no work|nothing to (do|change)/i.test(await thread.innerText()), await thread.innerText());
    const planned = () =>
      transport === "replay"
        ? (existsSync(join(general, ".teaide/replay/received.jsonl")) ? readFileSync(join(general, ".teaide/replay/received.jsonl"), "utf8").trim().split("\n").map((line) => JSON.parse(line)) : [])
            .filter((turn) => /^planner: /.test(turn.cue)).map((turn) => turn.system + "\n\n" + turn.prompt + "\n\n" + turn.last)
        : transport === "codex"
          ? readFileSync(scenarioFile + ".heard.jsonl", "utf8").trim().split("\n").map((line) => JSON.parse(line)).filter((entry) => entry.plan).map((entry) => entry.said)
          : heardOpenai.map((request) => request.body.messages.map((message) => (typeof message.content === "string" ? message.content : message.content.map((part) => part.text ?? "").join(""))).join("\n\n")).filter((prompt) => prompt.includes("Plan this goal"));
    const greeted = planned().filter((prompt) => prompt.includes(words.hello));
    check(transport, "its planner is told that General holds no project, to answer a greeting or a question, and to write in the language of the latest message",
      greeted.length > 0 && greeted.every((prompt) => /This chat is in General, which is no project/.test(prompt) && /is answered, not planned/.test(prompt) && /language of their latest message/.test(prompt) && !/say there is no work/.test(prompt)),
      greeted.join("\n----\n").slice(0, 600));
    const chats = await rows.count();
    const answers = await thread.locator(".ch-agent").count();
    await say.fill(words.why);
    await say.press("Enter");
    await thread.getByText(words.why, { exact: true }).waitFor({ timeout: 30000 });
    const replied = await page.waitForFunction((before) => document.querySelectorAll(".ch-thread .ch-agent").length > before && !/Sending/.test(document.querySelector(".ch-thread")?.innerText ?? ""), answers, { timeout: 60000 }).then(() => true, () => false);
    check(transport, "a follow-up in another language goes on in the same chat and gets a reply there, never a stuck Sending",
      replied && (await rows.count()) === chats && (await thread.getByText(words.hello, { exact: true }).count()) > 0 && (transport === "replay" || (await thread.getByText(said.why, { exact: true }).count()) === 1),
      `${chats} → ${await rows.count()} chats; ` + (await thread.innerText()));
    check(transport, "and it is a turn of the same goal, with no new chat asked",
      logged(general).some((event) => event.kind === "goal.followed" && event.payload.text === words.why) && !logged(general).some((event) => event.kind === "question.asked" && event.payload.text === words.why));
    await shot("greeting");
    await page.goto(address.href);
    await page.locator('.hs-dock [data-dock="view:threads"]').click();
    const ask = async (text) => {
      await page.locator("[data-chat-new]").click();
      await say.fill(text);
      await say.press("Enter");
      await thread.getByText(text, { exact: true }).waitFor({ timeout: 30000 });
    };

    await ask(words.general);
    await thread.getByText(said.general, { exact: true }).waitFor({ timeout: 60000 });
    check(transport, "a general question is answered in General with no action lines",
      /^Without a workspace/.test(await header.innerText()) && (await thread.locator(".ch-act-verb").count()) === 0 && !/Moved to/.test(await thread.innerText()), await thread.innerText());
    check(transport, "and no work started for it", !logged(general).some((event) => event.kind === "goal.created" && event.payload.text === words.general));
    await shot("general");

    await ask(words.plan);
    await thread.getByText(said.plan, { exact: true }).waitFor({ timeout: 60000 });
    check(transport, "a plan is one list whose steps end as the model left them, each call in the log",
      (await thread.getByRole("list", { name: "Plan" }).count()) === 1 && (await thread.locator('.ra-plan [data-stage="finished"]').count()) === 2 && logged(general).filter((event) => event.kind === "question.planned").length === 3,
      await thread.innerText());
    await shot("plan");
    if (transport === "replay") {
      const heard = readFileSync(join(general, ".teaide/replay/received.jsonl"), "utf8").trim().split("\n").map((line) => JSON.parse(line)).filter((turn) => turn.cue === "question: " + words.plan).map((turn) => turn.last)[0] ?? "";
      check(transport, "a chat's turn is told of the plan before how to write its answer", heard.includes("Node.plan") && heard.indexOf("Node.plan") < heard.indexOf("final reply in Markdown"), heard.slice(0, 400));
    }

    await ask(words.fix);
    await header.filter({ hasText: /^sqlgg/ }).waitFor({ timeout: 60000 });
    await thread.getByText(said.fixed, { exact: true }).waitFor({ timeout: 90000 });
    check(transport, "fixing sqlgg starts work in General and its planner moves the chat, with one Moved line",
      logged(general).some((event) => event.kind === "goal.created" && event.payload.text === words.fix) && (await thread.getByText(/^Moved to sqlgg/).count()) === 1, await thread.innerText());
    check(transport, "and the work runs in sqlgg's core, on sqlgg's files",
      logged(sqlgg).some((event) => event.kind === "goal.created" && event.payload.text === words.fix) &&
        logged(sqlgg).some((event) => event.kind === "agent.acted" && JSON.stringify(event.payload.action).includes("generatr")));
    await shot("fix");

    await ask(words.open);
    await header.filter({ hasText: /^sqlgg/ }).waitFor({ timeout: 60000 });
    await thread.getByText(said.opened, { exact: true }).last().waitFor({ timeout: 60000 });
    check(transport, "\"открой sqlgg\" in a fresh chat moves the chat into sqlgg", (await thread.getByText(/^Moved to sqlgg/).count()) === 1, await thread.innerText());
    check(transport, "and no project path was asked for", !/Workspace not found|could not ask the model/.test(await thread.innerText()));
    await shot("open");

    await ask(words.web);
    const card = page.locator('.ch-trust[aria-label="Search the web"]');
    await card.waitFor({ timeout: 60000 });
    check(transport, "a web question asks for the web in the thread, naming the query", (await card.innerText()).includes(soft), await card.innerText());
    await shot("web-asked");
    await card.getByRole("button", { name: "Allow once", exact: true }).click();
    await thread.getByText(said.web, { exact: true }).waitFor({ timeout: 60000 });
    const folded = thread.locator(".ch-steps");
    check(transport, "after Allow once the same turn searches and reads, folded into one line",
      (await folded.count()) === 1 && /^(Searched the web 1 time, read 1 page|Worked for (?:\d+ min )?\d+ s, 2 steps)$/i.test(await folded.locator(":scope > summary").innerText()), await thread.innerText());
    check(transport, "the web was asked once, in General", logged(general).filter((event) => event.kind === "capability.asked").length === 1);
    await shot("web");

    if (transport === "codex") {
      const heard = readFileSync(scenarioFile + ".heard.jsonl", "utf8").trim().split("\n").map((line) => JSON.parse(line));
      const threads = heard.filter((entry) => entry.thread).map((entry) => entry.thread);
      check(transport, "every Codex thread has Codex's own web search off", threads.length > 0 && threads.every((started) => started.config.web_search === "disabled"));
      check(transport, "a chat's turn gets TeaIDE's MCP server, and any other thread none of a chat's",
        threads.some((started) => started.config.mcp_servers?.teaide?.args?.[0] === "chat") && threads.every((started) => !started.config.mcp_servers?.teaide || started.config.mcp_servers.teaide.args?.[0] === "chat"));
      const asked = heard.filter((entry) => entry.ask);
      check(transport, "the MCP server lists the same tools a teagent program calls",
        asked.length > 0 && asked.every((entry) => ["node__start_work", "node__move_chat", "capabilities__request", "web__search", "web__fetch"].every((name) => entry.names.includes(name))), JSON.stringify(asked.map((entry) => entry.names)));
      check(transport, "and every call was answered without error", asked.every((entry) => entry.results.every((result) => result && result.isError === false)), JSON.stringify(asked));
    }
    if (transport === "qwen") {
      check(transport, "the endpoint got chat completions with the key, streamed",
        heardOpenai.length > 0 && heardOpenai.every((request) => request.path === "/v1/chat/completions" && request.authorization === "Bearer fake-key" && request.body.stream === true && request.body.model === "qwen3-coder"),
        JSON.stringify(heardOpenai.map((request) => [request.path, request.authorization, request.body.stream, request.body.model])));
    }
    check(transport, "no page errors", errors.length === 0, errors.join(" | "));
  } catch (error) {
    failed += 1;
    console.log(`FAIL  [${transport}] ` + (error?.stack ?? error));
    if (page) console.log("thread: " + (await page.locator(".ch-main").innerText().catch(() => "")).slice(0, 1500));
  } finally {
    if (browser) await browser.close();
    try { invoke(["daemon", "stop"]); } catch {}
    openai?.close();
  }
};

for (const transport of chosen.length > 0 ? chosen : ["replay", "codex", "qwen"]) await run(transport);
console.log(failed === 0 ? "any-model: all passed" : `any-model: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
