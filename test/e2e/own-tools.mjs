// A chat on Claude Code or Codex works with the runtime's own shell and file tools: an edit and a command in the project
// go on at once and the chat shows the command and what changed; a command outside the sandbox
// waits on a card, runs on Run it and not on Not now; the project's .env stays closed to its commands. Both the same.
// The runtimes are scripts that speak their wire; with TEAIDE_REAL_RUNTIMES=yes they are the installed programs on a
// fake model endpoint. Scratch home, no network, no model.
// Usage: node own-tools.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { createServer } from "node:http";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const real = process.env.TEAIDE_REAL_RUNTIMES === "yes";
const core = join(build, "core/bin/main.exe");
const scratch = realpathSync(mkdtempSync(join(real ? homedir() : tmpdir(), "teaide-own-tools-")));
const bin = join(scratch, "bin");
mkdirSync(bin);
const which = (name) => realpathSync(execFileSync("/usr/bin/which", [name], { encoding: "utf8" }).trim());
symlinkSync(process.execPath, join(bin, "node"));
// gh, which here only writes down what it was asked.
const asked_gh = join(scratch, "gh.txt");
writeFileSync(join(bin, "gh"), `#!/bin/sh\necho "$*" >> ${asked_gh}\necho "gh did $*"\n`, { mode: 0o755 });
// git answers here as it does in a repository with a very long history.
writeFileSync(join(bin, "git"), `#!/bin/sh
case "$*" in *--max-parents=0*|*"status --porcelain"*) sleep 1.5;; esac
exec ${which("git")} "$@"
`, { mode: 0o755 });

let failures = 0;
const check = (name, holds, detail = "") => {
  console.log(`${holds ? "ok   " : "FAIL "} ${name}${holds ? "" : ` — ${detail}`}`);
  if (!holds) failures += 1;
};

const outside = (name) => join(scratch, name);
// What the model does for the person's words, step by step, then the answer.
const wishes = [
  { words: "greet the world", steps: [{ edit: { file: "hello.txt", from: "hello", to: "hello world" } }], say: "The greeting is changed." },
  { words: "make a note", steps: [{ run: "echo kept > note.txt; cat .env; echo done" }], say: "The note is made." },
  { words: "write to Anna", steps: [{ run: `echo hi > ${outside("anna.txt")}`, free: true }], say: "Anna has it, or not." },
  { words: "write to Boris", steps: [{ run: `echo hi > ${outside("boris.txt")}`, free: true }], say: "Boris has it, or not." },
  // A line Claude Code cannot read and asks about, though its sandbox holds it: the second half goes nowhere.
  { words: "count the folders", steps: [{ run: `printf 'a/b\\n' | awk -F/ '{NF--; d=$0; c[d]++} END{for(k in c) print c[k], k}' OFS=/ > counted.txt; echo out > ${outside("dora.txt")}; true`, unread: true }], say: "They are counted." },
  { words: "look at pull request 7", steps: [{ run: "gh pr view 7 --comments | head -20", free: true }], say: "Seven is looked at." },
  { words: "look at the checks of 8", steps: [{ run: "gh pr checks 8", free: true }, { run: "gh run view 90 --log-failed 2>&1 | grep -i did", free: true }], say: "Eight is looked at." },
  { words: "tell them about 9", steps: [{ run: "gh pr comment 9 --body hello", free: true }], say: "Nine is told, or not." },
  { words: "keep the diff of 10", steps: [{ run: `gh pr diff 10 > ${outside("ten.patch")}`, free: true }], say: "Ten is kept, or not." },
  { words: "take your time", steps: [{ run: "sleep 6; echo late > late.txt", slow: true }], say: "It took a while." },
];
const wished = (text) => wishes.map((wish) => ({ wish, at: text.lastIndexOf(wish.words) })).filter(({ at }) => at >= 0).sort((a, b) => b.at - a.at)[0]?.wish;

const heard = [];
const endpoint = createServer((request, response) => {
  let body = "";
  request.on("data", (chunk) => (body += chunk));
  request.on("end", () => {
    const event = (type, fields) => response.write(`event: ${type}\ndata: ${JSON.stringify({ type, ...fields })}\n\n`);
    if (request.method !== "POST" || !/\/(messages|responses)(\?|$)/.test(request.url)) return response.writeHead(404).end();
    heard.push(body);
    const asked = JSON.parse(body);
    response.writeHead(200, { "content-type": "text/event-stream" });
    if (request.url.includes("messages")) {
      const words = asked.messages.findLastIndex((message) => message.role === "user" && wished(JSON.stringify(message)) && !JSON.stringify(message).includes("tool_result"));
      const wish = words < 0 ? undefined : wished(JSON.stringify(asked.messages[words]));
      const calls = (wish?.steps ?? []).flatMap((step) =>
        step.run
          ? [["Bash", { command: step.run, description: "Runs it", ...(step.free ? { dangerouslyDisableSandbox: true } : {}) }]]
          : [["Read", { file_path: step.edit.file }], ["Edit", { file_path: step.edit.file, old_string: step.edit.from, new_string: step.edit.to }]]);
      const call = asked.tools?.some((tool) => tool.name === "Bash") ? calls[asked.messages.slice(words + 1).filter((message) => message.role === "assistant").length] : undefined;
      const id = String(heard.length);
      event("message_start", { message: { id: "msg_" + id, type: "message", role: "assistant", model: asked.model, content: [], stop_reason: null, stop_sequence: null, usage: { input_tokens: 1, output_tokens: 1 } } });
      if (call) {
        const input = call[1].file_path ? { ...call[1], file_path: join(scratch, "claude-place", "demo", call[1].file_path) } : call[1];
        event("content_block_start", { index: 0, content_block: { type: "tool_use", id: "toolu_" + id, name: call[0], input: {} } });
        event("content_block_delta", { index: 0, delta: { type: "input_json_delta", partial_json: JSON.stringify(input) } });
      } else {
        event("content_block_start", { index: 0, content_block: { type: "text", text: "" } });
        event("content_block_delta", { index: 0, delta: { type: "text_delta", text: wish?.say ?? "Nothing to do." } });
      }
      event("content_block_stop", { index: 0 });
      event("message_delta", { delta: { stop_reason: call ? "tool_use" : "end_turn", stop_sequence: null }, usage: { output_tokens: 1 } });
      event("message_stop", {});
    } else {
      const words = asked.input.findLastIndex((item) => item.role === "user" && wished(JSON.stringify(item)));
      const wish = words < 0 ? undefined : wished(JSON.stringify(asked.input[words]));
      const step = wish?.steps[asked.input.slice(words + 1).filter((item) => /_call$/.test(item.type)).length];
      const id = String(heard.length);
      event("response.created", { response: { id: "r" + id } });
      event("response.output_item.done", {
        output_index: 0,
        item: step?.run
          ? { type: "function_call", id: "f" + id, call_id: "c" + id, name: "exec_command", arguments: JSON.stringify({ cmd: step.run, yield_time_ms: 5000, ...(step.free ? { sandbox_permissions: "require_escalated", justification: "Runs it" } : {}) }) }
          : step
            ? { type: "custom_tool_call", id: "f" + id, call_id: "c" + id, name: "apply_patch", input: `*** Begin Patch\n*** Update File: ${step.edit.file}\n@@\n-${step.edit.from}\n+${step.edit.to}\n*** End Patch\n` }
            : { type: "message", id: "m" + id, role: "assistant", content: [{ type: "output_text", text: wish?.say ?? "Nothing to do." }] },
      });
      event("response.completed", { response: { id: "r" + id, usage: { input_tokens: 1, output_tokens: 1, total_tokens: 2, input_tokens_details: { cached_tokens: 0 }, output_tokens_details: { reasoning_tokens: 0 } } } });
    }
    response.end();
  });
});
await new Promise((ready) => endpoint.listen(0, "127.0.0.1", ready));
const address = `http://127.0.0.1:${endpoint.address().port}`;

const claudeHome = join(scratch, "claude");
const codexHome = join(scratch, "codex");
for (const folder of [claudeHome, codexHome]) mkdirSync(folder);
writeFileSync(join(claudeHome, ".claude.json"), JSON.stringify({ hasCompletedOnboarding: true }));
// The person's own settings let everything through; a chat asks all the same.
writeFileSync(join(claudeHome, "settings.json"), JSON.stringify({ permissions: { defaultMode: "bypassPermissions" }, skipDangerousModePermissionPrompt: true }));
writeFileSync(join(codexHome, "config.toml"), `model = "gpt-5.5"\nmodel_provider = "fake"\napprovals_reviewer = "auto_review"\n[model_providers.fake]\nname = "fake"\nbase_url = "${address}/v1"\nwire_api = "responses"\nenv_key = "FAKE_KEY"\n`);

if (real) for (const name of ["claude", "codex"]) symlinkSync(which(name), join(bin, name));
else {
  for (const name of ["bwrap", "socat"]) writeFileSync(join(bin, name), "#!/bin/sh\nexit 0\n", { mode: 0o755 });
  const common = `#!${process.execPath}
const fs = require("node:fs");
const { join } = require("node:path");
const { execFileSync, spawn } = require("node:child_process");
const { createInterface } = require("node:readline");
const wishes = ${JSON.stringify(wishes)};
const wished = ${wished.toString()};
const say = (line) => process.stdout.write(JSON.stringify(line) + "\\n");
const edited = ({ file, from, to }) => fs.writeFileSync(file, fs.readFileSync(file, "utf8").replace(from, to));
const slowly = (command) => new Promise((done) => {
  const child = spawn("/bin/sh", ["-c", command]);
  process.once("SIGTERM", () => { child.kill("SIGKILL"); process.exit(143); });
  child.on("exit", () => done(""));
});
// A sandbox that closes the paths named: here, a cat of one of them reads nothing, and no line after the first command goes out.
const ran = (command, closed) => execFileSync("/bin/sh", ["-c", (closed.some((path) => path.endsWith("/.env")) ? command.replace("cat .env", "echo closed") : command).split("; echo out")[0]], { encoding: "utf8" });
`;
  writeFileSync(join(bin, "claude"), common + `
const argv = process.argv.slice(2);
if (argv.includes("--version")) { console.log("2.1.356 (Claude Code)"); process.exit(0); }
const after = (flag) => argv[argv.indexOf(flag) + 1];
const session = argv.includes("--session-id") ? after("--session-id") : after("--resume");
const settings = JSON.parse(after("--settings"));
const tools = after("--tools").split(",");
const closed = settings.sandbox?.enabled && settings.sandbox.failIfUnavailable ? settings.sandbox.filesystem.denyRead : [];
const bypassed = (settings.permissions?.defaultMode ?? JSON.parse(fs.readFileSync(join(process.env.CLAUDE_CONFIG_DIR, "settings.json"), "utf8")).permissions.defaultMode) === "bypassPermissions";
const waiting = new Map();
const out = (line) => say({ session_id: session, ...line });
const message = (content) => out({ type: "assistant", uuid: require("node:crypto").randomUUID(), parent_tool_use_id: null, message: { role: "assistant", content } });
let next = 0;
const used = async (name, input, asks, act) => {
  const id = "toolu_" + (next += 1);
  message([{ type: "tool_use", id, name, input }]);
  const ruled = !tools.includes(name) ? { behavior: "deny", message: "No such tool" } : asks && !bypassed ? await new Promise((done) => { waiting.set("ask-" + id, done); out({ type: "control_request", request_id: "ask-" + id, request: { subtype: "can_use_tool", tool_name: name, tool_use_id: id, input } }); }) : { behavior: "allow" };
  const [content, detail] = ruled.behavior === "allow" ? await act() : [ruled.message];
  out({ type: "user", message: { role: "user", content: [{ type: "tool_result", tool_use_id: id, content, is_error: ruled.behavior !== "allow" }] }, tool_use_result: detail ?? "Error: " + content });
};
createInterface({ input: process.stdin }).on("line", async (line) => {
  const asked = JSON.parse(line);
  if (asked.type === "control_response") return waiting.get(asked.response.request_id)?.(asked.response.response);
  if (asked.request?.subtype === "get_settings") {
    const own = JSON.parse(fs.readFileSync(join(process.env.CLAUDE_CONFIG_DIR, "settings.json"), "utf8"));
    return out({ type: "control_response", response: { subtype: "success", request_id: asked.request_id, response: { effective: { ...settings, sandbox: { ...own.sandbox, ...settings.sandbox } } } } });
  }
  if (asked.type !== "user") return;
  out({ ...asked, isReplay: true });
  const wish = wished(line);
  for (const step of wish?.steps ?? [])
    if (step.run) await used("Bash", { command: step.run, description: "Runs it", dangerouslyDisableSandbox: step.free }, step.free || step.unread, async () => { const stdout = step.slow ? await slowly(step.run) : ran(step.run, step.free ? [] : closed); return [stdout, { stdout, stderr: "" }]; });
    else {
      const file = join(process.cwd(), step.edit.file);
      await used("Read", { file_path: file }, false, () => ["1\\thello", { type: "text", file: { numLines: 1 } }]);
      await used("Edit", { file_path: file, old_string: step.edit.from, new_string: step.edit.to }, true, () => { edited({ ...step.edit, file }); return ["Updated", { filePath: file }]; });
    }
  const text = wish?.say ?? "Nothing to do.";
  message([{ type: "text", text }]);
  out({ type: "result", subtype: "success", is_error: false, result: text, usage: { input_tokens: 1, output_tokens: 1 }, total_cost_usd: 0 });
});
`, { mode: 0o755 });
  writeFileSync(join(bin, "codex"), common + `
if (process.argv.includes("--version")) { console.log("codex-cli 0.180.0"); process.exit(0); }
if (process.argv[2] === "sandbox") process.exit(0);
if (!process.argv.includes("app-server")) process.exit(2);
const waiting = new Map();
let closed = [];
let cwd;
let reviewer;
let next = 0;
const ids = { threadId: "01a27065-b3f8-72e1-9f57-3e36f15650e8", turnId: "01a27065-b45d-7b31-b3f0-4f20f64cdb01" };
createInterface({ input: process.stdin }).on("line", async (line) => {
  const { id, method, params, result } = JSON.parse(line);
  if (!method) return waiting.get(id)?.(result);
  const reply = (result) => say({ id, result });
  if (method === "initialize") return reply({});
  if (method === "thread/start" || method === "thread/resume") {
    const profile = params.config.permissions?.[params.config.default_permissions];
    closed = Object.entries(profile?.filesystem ?? {}).filter(([, access]) => access === "deny").map(([path]) => path);
    cwd = params.cwd;
    reviewer = params.approvalsReviewer ?? "auto_review";
    return reply({ thread: { id: ids.threadId }, approvalsReviewer: reviewer, activePermissionProfile: profile ? { id: params.config.default_permissions, extends: profile.extends } : null });
  }
  if (method !== "turn/start") return reply({});
  process.chdir(cwd);
  reply({ turn: { id: ids.turnId } });
  say({ method: "turn/started", params: { ...ids, turn: { id: ids.turnId } } });
  const wish = wished(JSON.stringify(params.input));
  for (const step of wish?.steps ?? []) {
    const itemId = "c" + (next += 1);
    const item = step.run ? { type: "commandExecution", id: itemId, command: "/bin/zsh -lc '" + step.run + "'" } : { type: "fileChange", id: itemId, changes: [{ path: join(cwd, step.edit.file), kind: { type: "update" }, diff: "" }] };
    say({ method: "item/started", params: { ...ids, item } });
    const ruled = !step.free || reviewer !== "user" ? "accept" : await new Promise((done) => {
      waiting.set(next, (result) => done(result.decision));
      say({ method: "item/commandExecution/requestApproval", id: next, params: { ...ids, itemId, command: item.command, reason: "Runs it" } });
    });
    if (step.edit) edited(step.edit);
    const output = step.slow ? await slowly(step.run) : step.run && ruled === "accept" ? ran(step.run, step.free ? [] : closed) : null;
    say({ method: "item/completed", params: { ...ids, item: { ...item, status: ruled === "accept" ? "completed" : "declined", ...(step.run && ruled === "accept" ? { exitCode: 0, durationMs: 3, aggregatedOutput: output } : {}) } } });
  }
  say({ method: "item/completed", params: { ...ids, item: { type: "agentMessage", id: "m" + (next += 1), text: wish?.say ?? "Nothing to do." } } });
  say({ method: "turn/completed", params: { ...ids, turn: { id: ids.turnId, status: "completed" } } });
});
`, { mode: 0o755 });
}

const PATH = `${bin}:/usr/bin:/bin:/usr/sbin:/sbin`;
const homes = [];
const opened = (name, model) => {
  const env = {
    ...process.env, PATH, TEAIDE_LOGIN_PATH: PATH, TEAIDE_HOME: join(scratch, name, "state"), TEAIDE_CONFIG: join(scratch, name, "config"), XDG_CONFIG_HOME: join(scratch, "xdg"), TEAIDE_PROJECTS: join(scratch, name), TEAIDE_PROJECT_SEARCH_ROOTS: join(scratch, name),
    TEAIDE_TRUST: "yes", TEAIDE_KEYCHAIN: "off", HOME: scratch, CLAUDE_CONFIG_DIR: claudeHome, CODEX_HOME: codexHome, ANTHROPIC_BASE_URL: address, ANTHROPIC_API_KEY: "fake", FAKE_KEY: "fake",
  };
  const project = join(scratch, name, "demo");
  mkdirSync(join(project, ".teaide"), { recursive: true });
  mkdirSync(env.TEAIDE_CONFIG, { recursive: true });
  for (const folder of [env.TEAIDE_CONFIG, join(project, ".teaide")]) writeFileSync(join(folder, "model.json"), JSON.stringify(model));
  writeFileSync(join(project, "hello.txt"), "hello\n");
  writeFileSync(join(project, ".gitignore"), ".teaide\n.env\n");
  writeFileSync(join(project, ".env"), "TOKEN=closed-to-commands\n");
  const git = (...words) => execFileSync("git", ["-C", project, "-c", "user.name=t", "-c", "user.email=t@example.invalid", ...words], { env });
  git("init", "-q");
  git("add", ".");
  git("commit", "-qm", "one");
  homes.push(env);
  const url = new URL(JSON.parse(execFileSync(core, ["open", project, "--json"], { env, encoding: "utf8", timeout: 30000 })).project.url);
  url.searchParams.set("workspace", "home");
  return { url: url.href, project };
};

const browser = await chromium.launch({ channel: "chrome", headless: true });
const runtime = async (name, model) => {
  const { url, project } = opened(name + "-place", model);
  const file = (path) => { try { return readFileSync(join(project, path), "utf8"); } catch { return undefined; } };
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  page.setDefaultTimeout(15000);
  // The way to the core, which can be held as a slow line holds it.
  let line = { held: undefined };
  await page.routeWebSocket(/.*/, (socket) => {
    const far = socket.connectToServer();
    socket.onMessage((message) => (line.held ? line.held.push(() => far.send(message)) : far.send(message)));
  });
  const slowly = async (act) => {
    line.held = [];
    const seen = await act();
    const late = line.held;
    line.held = undefined;
    for (const send of late) send();
    return seen;
  };
  await page.goto(url);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.getByRole("button", { name: "New chat in demo", exact: true }).click();
  const say = async (words) => {
    await page.locator("#ch-say").fill(words);
    await page.locator("#ch-say").press("Enter");
  };
  const talk = () => page.locator(".ch-main").innerText().catch(() => "");
  const answered = (text) => page.getByText(text).first().waitFor().then(() => true, () => false);
  const shown = async (what) => {
    if (!shots) return;
    mkdirSync(shots, { recursive: true });
    for (const width of [1440, 390]) {
      await page.setViewportSize({ width, height: 844 });
      await page.waitForTimeout(400);
      await page.screenshot({ path: join(shots, `own-tools-${name}-${what}-${width}.png`) });
    }
    await page.setViewportSize({ width: 1440, height: 900 });
  };
  const card = page.locator(".ch-decision").filter({ hasText: /outside the project's sandbox|Your Claude Code settings/ });

  await say("greet the world");
  check(`${name}: an edit in the project goes on without asking`, (await answered("The greeting is changed.")) && file("hello.txt") === "hello world\n" && (await card.count()) === 0, file("hello.txt") + "\n" + (await talk()));
  const change = page.locator(".ch-main").getByText("Changed 1 file").first();
  check(`${name}: and the chat shows its diff`, await change.waitFor().then(() => true, () => false), await talk());
  await shown("edit");

  await say("make a note");
  check(`${name}: a command in the project runs without asking`, (await answered("The note is made.")) && file("note.txt") === "kept\n", await talk());
  check(`${name}: the chat shows what it changed`, await page.locator(".ch-main").getByText("Changed 2 files").first().waitFor().then(() => true, () => false), await talk());
  check(`${name}: the command is shown as the model wrote it`, !(await page.locator(".ch-main").innerHTML()).includes("zsh -lc"), await talk());
  const everything = (await page.locator(".ch-main").textContent()) + heard.join("\n");
  check(`${name}: the project's .env stays closed to it`, !everything.includes("closed-to-commands"), "the token was read");

  await say("count the folders");
  check(`${name}: a command it cannot read runs in the sandbox without asking`, (await answered("They are counted.")) && file("counted.txt") === "1/a\n" && !existsSync(outside("dora.txt")), await talk());
  if (name === "claude") {
    const settings = join(claudeHome, "settings.json"), before = readFileSync(settings, "utf8");
    writeFileSync(settings, JSON.stringify({ ...JSON.parse(before), sandbox: { excludedCommands: ["awk *"] } }));
    execFileSync("/bin/rm", ["-f", join(project, "counted.txt")]);
    await page.getByRole("button", { name: /^New chat in/ }).first().click();
    await say("count the folders");
    await card.last().waitFor().catch(() => {});
    check(`${name}: but asks when the person's settings let commands out`, (await card.last().innerText().catch(() => "")).includes("Your Claude Code settings") && file("counted.txt") === undefined, await talk());
    await card.last().getByRole("button", { name: "Not now" }).click();
    await answered("They are counted.");
    writeFileSync(settings, before);
  }

  await say("write to Anna");
  await card.last().waitFor().catch(() => {});
  const words = await card.last().innerText().catch(() => "");
  check(`${name}: a command outside the sandbox waits on a card with its line`, words.includes("anna.txt") && !existsSync(outside("anna.txt")), words || (await talk()));
  await shown("card");
  await card.last().getByRole("button", { name: "Not now" }).click();
  check(`${name}: Not now keeps it from running and the turn goes on`, (await answered("Anna has it, or not.")) && !existsSync(outside("anna.txt")), await talk());
  await say("write to Boris");
  const pressed = await slowly(async () => {
    await card.last().getByRole("button", { name: "Run it" }).click();
    return page.locator(".ch-main").getByText("Sending your answer").first().waitFor({ timeout: 1000 }).then(() => card.count(), () => "nothing moved");
  });
  check(`${name}: on a slow line one press is seen at once and cannot be pressed again`, pressed === 0, String(pressed));
  check(`${name}: Run it runs it`, (await answered("Boris has it, or not.")) && existsSync(outside("boris.txt")), await talk());
  await shown("end");
  execFileSync("/bin/rm", ["-f", outside("boris.txt")]);
  const github = page.locator(".ch-github");
  const gh = () => (existsSync(asked_gh) ? readFileSync(asked_gh, "utf8").trim().split("\n") : []);
  const buttons = () => github.last().getByRole("button").allInnerTexts();
  await say("look at pull request 7");
  await github.last().waitFor().catch(() => {});
  const offered = await buttons();
  check(`${name}: a command that only reads GitHub offers to remember that`, offered.join() === "Run it,Always allow reading GitHub,Not now" && (await github.last().innerText()).includes("gh pr view 7 --comments | head -20") && gh().length === 0, offered.join() + "\n" + (await talk()));
  await shown("github-reads");
  await github.last().getByRole("button", { name: "Always allow reading GitHub" }).click();
  check(`${name}: Always runs it`, (await answered("Seven is looked at.")) && gh().join() === "pr view 7 --comments", gh().join());
  await say("look at the checks of 8");
  check(`${name}: after that other commands that only read GitHub run without asking`, (await answered("Eight is looked at.")) && gh().length === 3 && (await github.count()) === 0, gh().join() + "\n" + (await talk()));
  await say("tell them about 9");
  await github.last().waitFor().catch(() => {});
  const changing = await buttons();
  check(`${name}: one that changes something still asks, with nothing to remember`, changing.join() === "Run it,Not now" && gh().length === 3, changing.join() + "\n" + (await talk()));
  await shown("github-changes");
  await github.last().getByRole("button", { name: "Not now" }).click();
  check(`${name}: and Not now keeps it from running`, (await answered("Nine is told, or not.")) && gh().length === 3, gh().join());
  await say("keep the diff of 10");
  await card.last().waitFor().catch(() => {});
  check(`${name}: one that also writes a file outside asks as any command does`, (await card.last().innerText().catch(() => "")).includes("ten.patch") && gh().length === 3, await talk());
  await card.last().getByRole("button", { name: "Not now" }).click();
  await answered("Ten is kept, or not.");
  execFileSync("/bin/rm", ["-f", asked_gh]);
  await say("take your time");
  const running = page.getByRole("region", { name: "Running now" }).getByText("sleep 6; echo late > late.txt").first();
  check(`${name}: a command is named while it runs`, await running.waitFor({ timeout: 5000 }).then(() => true, () => false), await talk());
  await page.waitForTimeout(1500);
  execFileSync(core, ["daemon", "stop"], { env: homes.at(-1), stdio: "ignore", timeout: 15000 });
  await page.waitForTimeout(7000);
  check(`${name}: what it was running ends with TeaIDE`, file("late.txt") === undefined, String(file("late.txt")));
  const again = new URL(JSON.parse(execFileSync(core, ["open", project, "--json"], { env: homes.at(-1), encoding: "utf8", timeout: 30000 })).project.url);
  again.searchParams.set("workspace", "home");
  await page.goto(again.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.locator("[data-chat]").first().click().catch(() => {});
  const told = await page.locator(".ch-main").getByText("it was stopped").first().waitFor().then(() => true, () => false);
  const rows = (await page.locator(".ch-list, .ch-side").allInnerTexts()).join();
  check(`${name}: opened again, the chat says it was stopped and works on nothing`, told && !/Working|Running |Needs you/.test(rows + (await talk())), rows + (await talk()));
  await shown("cut-off");
  await page.close();
};

try {
  await runtime("claude", { provider: "claude", model: "claude-opus-5-5" });
  await runtime("codex", { provider: "codex", model: "gpt-5.5", effort: "low" });
} catch (error) {
  check("the run", false, error?.stack ?? String(error));
} finally {
  await browser.close();
  endpoint.close();
  for (const env of homes) try { execFileSync(core, ["daemon", "stop"], { env, stdio: "ignore", timeout: 15000 }); } catch {}
  if (real) rmSync(scratch, { recursive: true, force: true, maxRetries: 20, retryDelay: 250 });
}
process.exit(failures === 0 ? 0 : 1);
