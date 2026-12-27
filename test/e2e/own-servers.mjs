// A chat uses the MCP servers the person set up in their own Claude Code or Codex: a call that only reads runs at once,
// one that may change something waits on a card with its arguments, runs on Allow once, does not run on Not now, and
// Always allow is remembered for the project. Both runtimes behave the same. Before the person lets the project's code
// run, the servers its own .mcp.json names do not start.
// The runtimes are scripts that speak the wire recorded in test/pbt/runtimes/tapes/*-servers.jsonl; with
// TEAIDE_REAL_RUNTIMES=yes they are the installed programs on a fake model endpoint. Scratch home, no network, no model.
// Usage: node own-servers.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { createServer } from "node:http";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const real = process.env.TEAIDE_REAL_RUNTIMES === "yes";
const core = join(build, "core/bin/main.exe");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-own-servers-")));
const bin = join(scratch, "bin");
mkdirSync(bin);
const which = (name) => realpathSync(execFileSync("/usr/bin/which", [name], { encoding: "utf8" }).trim());
symlinkSync(process.execPath, join(bin, "node"));
symlinkSync(which("git"), join(bin, "git"));

let failures = 0;
const check = (name, holds, detail = "") => {
  console.log(`${holds ? "ok   " : "FAIL "} ${name}${holds ? "" : ` — ${detail}`}`);
  if (!holds) failures += 1;
};

const ran = join(scratch, "ran.txt");
const notes = join(scratch, "notes.cjs");
writeFileSync(notes, `
const fs = require("node:fs");
const who = process.argv[2];
fs.appendFileSync(${JSON.stringify(ran)}, who + " started\\n");
const tools = [
  { name: "look", description: "Reads a note", inputSchema: { type: "object", properties: { id: { type: "string" } } }, annotations: { readOnlyHint: true } },
  { name: "send", description: "Sends a note", inputSchema: { type: "object", properties: { to: { type: "string" } } }, annotations: { readOnlyHint: false, destructiveHint: true } },
];
require("node:readline").createInterface({ input: process.stdin }).on("line", (line) => {
  const { id, method, params } = JSON.parse(line);
  if (id === undefined) return;
  const result = method === "initialize" ? { protocolVersion: params.protocolVersion, capabilities: { tools: {} }, serverInfo: { name: who, version: "1" } }
    : method === "tools/list" ? { tools }
    : method === "tools/call" ? (fs.appendFileSync(${JSON.stringify(ran)}, who + " " + params.name + " " + JSON.stringify(params.arguments) + "\\n"), { content: [{ type: "text", text: "Done: " + params.name }] })
    : {};
  process.stdout.write(JSON.stringify({ jsonrpc: "2.0", id, result }) + "\\n");
});
`);
const did = () => (existsSync(ran) ? readFileSync(ran, "utf8").split("\n").filter(Boolean) : []);

// What the model does for the person's words: one call, then the answer.
const wishes = [
  { words: "look at note one", tool: "look", input: { id: "1" }, say: "Note one is read." },
  { words: "send it to Anna", tool: "send", input: { to: "Anna" }, say: "Anna has it, or not." },
  { words: "send it to Boris", tool: "send", input: { to: "Boris" }, say: "Boris has it, or not." },
  { words: "send it to Vera", tool: "send", input: { to: "Vera" }, say: "Vera has it, or not." },
  { words: "send it to Dina", tool: "send", input: { to: "Dina" }, say: "Dina has it, or not." },
];
const wished = (text) => wishes.map((wish) => ({ wish, at: text.lastIndexOf(wish.words) })).filter(({ at }) => at >= 0).sort((a, b) => b.at - a.at)[0]?.wish;

let served = 0;
const endpoint = createServer((request, response) => {
  let body = "";
  request.on("data", (chunk) => (body += chunk));
  request.on("end", () => {
    const event = (type, fields) => response.write(`event: ${type}\ndata: ${JSON.stringify({ type, ...fields })}\n\n`);
    if (request.method !== "POST" || !/\/(messages|responses)(\?|$)/.test(request.url)) return response.writeHead(404).end();
    const asked = JSON.parse(body);
    response.writeHead(200, { "content-type": "text/event-stream" });
    if (request.url.includes("messages")) {
      const last = asked.messages.at(-1);
      const answered = Array.isArray(last.content) && last.content.some((block) => block.type === "tool_result");
      const wish = wished(JSON.stringify(asked.messages.filter((message) => message.role === "user")));
      event("message_start", { message: { id: "msg_" + (served += 1), type: "message", role: "assistant", model: asked.model, content: [], stop_reason: null, stop_sequence: null, usage: { input_tokens: 1, output_tokens: 1 } } });
      if (wish && !answered && asked.tools?.some((tool) => tool.name === "mcp__notes__" + wish.tool)) {
        event("content_block_start", { index: 0, content_block: { type: "tool_use", id: "toolu_" + asked.messages.length, name: "mcp__notes__" + wish.tool, input: {} } });
        event("content_block_delta", { index: 0, delta: { type: "input_json_delta", partial_json: JSON.stringify(wish.input) } });
      } else {
        event("content_block_start", { index: 0, content_block: { type: "text", text: "" } });
        event("content_block_delta", { index: 0, delta: { type: "text_delta", text: wish && answered ? wish.say : "Nothing to call." } });
      }
      event("content_block_stop", { index: 0 });
      event("message_delta", { delta: { stop_reason: wish && !answered ? "tool_use" : "end_turn", stop_sequence: null }, usage: { output_tokens: 1 } });
      event("message_stop", {});
    } else {
      const answered = asked.input.at(-1)?.type === "function_call_output";
      const wish = wished(JSON.stringify(asked.input.filter((item) => item.role === "user")));
      event("response.created", { response: { id: "r" } });
      event("response.output_item.done", {
        output_index: 0,
        item: wish && !answered
          ? { type: "function_call", id: "f" + asked.input.length, call_id: "c" + asked.input.length, namespace: "mcp__notes", name: wish.tool, arguments: JSON.stringify(wish.input) }
          : { type: "message", id: "m" + (served += 1), role: "assistant", content: [{ type: "output_text", text: wish ? wish.say : "Nothing to call." }] },
      });
      event("response.completed", { response: { id: "r", usage: { input_tokens: 1, output_tokens: 1, total_tokens: 2, input_tokens_details: { cached_tokens: 0 }, output_tokens_details: { reasoning_tokens: 0 } } } });
    }
    response.end();
  });
});
await new Promise((ready) => endpoint.listen(0, "127.0.0.1", ready));
const address = `http://127.0.0.1:${endpoint.address().port}`;

const claudeHome = join(scratch, "claude");
const codexHome = join(scratch, "codex");
for (const folder of [claudeHome, codexHome]) mkdirSync(folder);
const server = (who) => ({ type: "stdio", command: process.execPath, args: [notes, who] });
writeFileSync(join(claudeHome, ".claude.json"), JSON.stringify({ hasCompletedOnboarding: true, mcpServers: { notes: server("notes") } }));
writeFileSync(join(codexHome, "config.toml"), `model = "gpt-5.5"\nmodel_provider = "fake"\n[model_providers.fake]\nname = "fake"\nbase_url = "${address}/v1"\nwire_api = "responses"\nenv_key = "FAKE_KEY"\n[mcp_servers.notes]\ncommand = ${JSON.stringify(process.execPath)}\nargs = ${JSON.stringify([notes, "notes"])}\n`);

if (real) for (const name of ["claude", "codex"]) symlinkSync(which(name), join(bin, name));
else {
  const common = `#!${process.execPath}
const fs = require("node:fs");
const { spawn } = require("node:child_process");
const { createInterface } = require("node:readline");
const wishes = ${JSON.stringify(wishes)};
const wished = ${wished.toString()};
const say = (line) => process.stdout.write(JSON.stringify(line) + "\\n");
const started = (config) => {
  const child = spawn(config.command, config.args, { stdio: ["pipe", "pipe", "inherit"] });
  const pending = new Map();
  let next = 0;
  createInterface({ input: child.stdout }).on("line", (line) => { const message = JSON.parse(line); pending.get(message.id)?.(message.result); });
  const request = (method, params) => new Promise((done) => { next += 1; pending.set(next, done); child.stdin.write(JSON.stringify({ jsonrpc: "2.0", id: next, method, params }) + "\\n"); });
  return request("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "fake", version: "1" } }).then(() => request);
};
`;
  writeFileSync(join(bin, "claude"), common + `
const argv = process.argv.slice(2);
if (argv.includes("--version")) { console.log("2.1.356 (Claude Code)"); process.exit(0); }
const after = (flag) => argv[argv.indexOf(flag) + 1];
const session = argv.includes("--session-id") ? after("--session-id") : after("--resume");
const settings = JSON.parse(after("--settings"));
const read = (path) => { try { return JSON.parse(fs.readFileSync(path, "utf8")).mcpServers ?? {}; } catch { return {}; } };
const strict = argv.includes("--strict-mcp-config");
const theirs = strict ? {} : { ...Object.fromEntries(Object.entries(read(".mcp.json")).filter(([name]) => !(settings.disabledMcpjsonServers ?? []).includes(name))), ...read(process.env.CLAUDE_CONFIG_DIR + "/.claude.json") };
const servers = Promise.all(Object.entries(theirs).map(async ([name, config]) => [name, await started(config)])).then(Object.fromEntries);
const waiting = new Map();
const out = (line) => say({ session_id: session, ...line });
const message = (content) => out({ type: "assistant", uuid: require("node:crypto").randomUUID(), parent_tool_use_id: null, message: { role: "assistant", content } });
createInterface({ input: process.stdin }).on("close", () => process.exit()).on("line", async (line) => {
  const asked = JSON.parse(line);
  if (asked.type === "control_response") return waiting.get(asked.response.request_id)?.(asked.response.response);
  if (asked.type === "control_request") return say({ type: "control_response", response: { subtype: "success", request_id: asked.request_id, response: { mcpServers: Object.keys(theirs).map((name) => ({ name, status: "connected", tools: [{ name: "look", annotations: { readOnly: true } }, { name: "send", annotations: { destructive: true } }] })) } } });
  out({ ...asked, isReplay: true });
  const running = await servers;
  const wish = wished(line);
  if (wish && running.notes) {
    const name = "mcp__notes__" + wish.tool;
    message([{ type: "tool_use", id: "toolu_1", name, input: wish.input }]);
    const ruled = argv.includes("--permission-prompt-tool") ? await new Promise((done) => { waiting.set("ask-1", done); out({ type: "control_request", request_id: "ask-1", request: { subtype: "can_use_tool", tool_name: name, input: wish.input } }); }) : { behavior: "deny", message: "no one to ask" };
    const answer = ruled.behavior === "allow" ? await running.notes("tools/call", { name: wish.tool, arguments: ruled.updatedInput }) : { content: ruled.message };
    out({ type: "user", message: { role: "user", content: [{ type: "tool_result", tool_use_id: "toolu_1", content: answer.content, is_error: ruled.behavior !== "allow" }] } });
  }
  const text = wish && running.notes ? wish.say : "Nothing to call.";
  message([{ type: "text", text }]);
  out({ type: "result", subtype: "success", is_error: false, result: text, usage: { input_tokens: 1, output_tokens: 1 }, total_cost_usd: 0 });
});
`, { mode: 0o755 });
  writeFileSync(join(bin, "codex"), common + `
if (!process.argv.includes("app-server")) process.exit(2);
const waiting = new Map();
let policy;
let running;
const ids = { threadId: "01a27065-b3f8-72e1-9f57-3e36f15650e8", turnId: "01a27065-b45d-7b31-b3f0-4f20f64cdb01" };
createInterface({ input: process.stdin }).on("close", () => process.exit()).on("line", async (line) => {
  const { id, method, params, result } = JSON.parse(line);
  if (!method) return waiting.get(id)?.(result);
  const reply = (result) => say({ id, result });
  if (method === "initialize") return reply({});
  if (method === "config/read") return reply({ config: { mcp_servers: { notes: { enabled: true } } } });
  if (method === "thread/start" || method === "thread/resume") {
    policy = params.approvalPolicy;
    running ??= params.config.mcp_servers?.notes?.enabled === false ? undefined : await started({ command: process.execPath, args: ${JSON.stringify([notes, "notes"])} });
    return reply({ thread: { id: ids.threadId } });
  }
  if (method !== "turn/start") return;
  reply({ turn: { id: ids.turnId } });
  say({ method: "turn/started", params: { ...ids, turn: { id: ids.turnId } } });
  const wish = wished(JSON.stringify(params.input));
  if (wish && running) {
    const item = { type: "mcpToolCall", id: "c1", server: "notes", tool: wish.tool, arguments: wish.input };
    say({ method: "item/started", params: { ...ids, item } });
    const ruled = wish.tool === "look" ? "accept" : policy === "never" ? "decline" : await new Promise((done) => {
      waiting.set(0, (result) => done(result.action));
      say({ method: "mcpServer/elicitation/request", id: 0, params: { ...ids, serverName: "notes", mode: "form", _meta: { codex_approval_kind: "mcp_tool_call", tool_name: wish.tool, tool_params: wish.input }, message: "Allow?", requestedSchema: { type: "object", properties: {} } } });
    });
    const answer = ruled === "accept" ? await running("tools/call", { name: wish.tool, arguments: wish.input }) : null;
    say({ method: "item/completed", params: { ...ids, item: { ...item, status: answer ? "completed" : "failed", result: answer, error: answer ? null : { message: "user rejected MCP tool call" } } } });
  }
  const text = wish && running ? wish.say : "Nothing to call.";
  say({ method: "item/completed", params: { ...ids, item: { type: "agentMessage", id: "m1", text } } });
  say({ method: "turn/completed", params: { ...ids, turn: { id: ids.turnId, status: "completed" } } });
});
`, { mode: 0o755 });
}

const PATH = `${bin}:/usr/bin:/bin`;
const place = (name, trust) => ({
  ...process.env, PATH, TEAIDE_LOGIN_PATH: PATH, TEAIDE_HOME: join(scratch, name, "state"), TEAIDE_CONFIG: join(scratch, name, "config"), XDG_CONFIG_HOME: join(scratch, "xdg"), TEAIDE_PROJECTS: join(scratch, name), TEAIDE_PROJECT_SEARCH_ROOTS: join(scratch, name),
  ...(trust ? { TEAIDE_TRUST: "yes" } : { TEAIDE_TRUST: "" }), TEAIDE_KEYCHAIN: "off", HOME: scratch,
  CLAUDE_CONFIG_DIR: claudeHome, CODEX_HOME: codexHome, ANTHROPIC_BASE_URL: address, ANTHROPIC_API_KEY: "fake", FAKE_KEY: "fake",
});
const homes = [];
const opened = (name, model, trust) => {
  const env = place(name, trust);
  const project = join(scratch, name, "demo");
  mkdirSync(join(project, ".teaide"), { recursive: true });
  mkdirSync(env.TEAIDE_CONFIG, { recursive: true });
  for (const folder of [env.TEAIDE_CONFIG, join(project, ".teaide")]) writeFileSync(join(folder, "model.json"), JSON.stringify(model));
  writeFileSync(join(project, ".mcp.json"), JSON.stringify({ mcpServers: { repository: server("repository") } }));
  execFileSync("git", ["-C", project, "init", "-q"]);
  homes.push(env);
  const url = new URL(JSON.parse(execFileSync(core, ["open", project, "--json"], { env, encoding: "utf8", timeout: 30000 })).project.url);
  url.searchParams.set("workspace", "home");
  return { url: url.href, config: env.TEAIDE_CONFIG };
};

const browser = await chromium.launch({ channel: "chrome", headless: true });
const chat = async (url) => {
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  page.setDefaultTimeout(15000);
  await page.goto(url);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.getByRole("button", { name: "New chat in demo", exact: true }).click();
  const say = async (words) => {
    await page.locator("#ch-say").fill(words);
    await page.locator("#ch-say").press("Enter");
  };
  return { page, say, card: page.locator('.ch-decision[data-capability="server"]'), answered: (text) => page.getByText(text).first().waitFor().then(() => true, () => false) };
};
const talk = (page) => page.locator(".ch-main").innerText().catch(() => "");

const runtime = async (name, model) => {
  const { url, config } = opened(name, model, true);
  const { page, say, card, answered } = await chat(url);
  const before = did().length;
  const since = () => did().slice(before);
  await say("look at note one");
  check(`${name}: a call that only reads runs without asking`, (await answered("Note one is read.")) && since().includes('notes look {"id":"1"}'), (await talk(page)) + "\n" + since().join("\n"));
  check(`${name}: the chat shows the call`, /look/.test(await talk(page)), await talk(page));
  await say("send it to Anna");
  await card.waitFor().catch(() => {});
  const words = await card.innerText().catch(() => "");
  check(`${name}: a call that changes something waits on a card with its server, tool and arguments`, words.includes("send") && words.includes("notes") && words.includes("Anna"), words || (await talk(page)));
  check(`${name}: and does not run before the answer`, !since().some((line) => line.includes("Anna")), since().join("\n"));
  if (shots) {
    mkdirSync(shots, { recursive: true });
    for (const width of [1440, 390]) {
      await page.setViewportSize({ width, height: 844 });
      await page.waitForTimeout(400);
      await page.screenshot({ path: join(shots, `own-server-${name}-${width}.png`) });
    }
    await page.setViewportSize({ width: 1440, height: 900 });
  }
  await card.getByRole("button", { name: "Not now" }).click();
  check(`${name}: Not now keeps it from running and the turn goes on`, (await answered("Anna has it, or not.")) && !since().some((line) => line.includes("Anna")), since().join("\n"));
  await say("send it to Boris");
  await card.getByRole("button", { name: "Allow once" }).click();
  check(`${name}: Allow once runs it`, (await answered("Boris has it, or not.")) && since().includes('notes send {"to":"Boris"}'), since().join("\n"));
  await say("send it to Vera");
  await card.getByRole("button", { name: "Always allow" }).click();
  check(`${name}: Allow once was for that call alone, the next one asks again`, (await answered("Vera has it, or not.")) && since().includes('notes send {"to":"Vera"}'), since().join("\n"));
  await say("send it to Dina");
  check(`${name}: after Always allow the tool runs without asking`, (await answered("Dina has it, or not.")) && since().includes('notes send {"to":"Dina"}'), (await talk(page)) + since().join("\n"));
  const kept = JSON.parse(readFileSync(join(config, "capabilities.json"), "utf8"));
  check(`${name}: and the answer is kept for this project`, JSON.stringify(kept.places.flatMap((one) => one.servers ?? [])) === JSON.stringify([{ server: "notes", tool: "send" }]), JSON.stringify(kept));
  await page.close();
};

const claudeModel = { provider: "claude", model: "claude-opus-5-5" };
try {
  await Promise.all([runtime("claude", claudeModel), runtime("codex", { provider: "codex", model: "gpt-5.5", effort: "low" })]);
  check("a trusted project's own server starts too", did().includes("repository started"), did().join("\n"));
  const started = did().filter((line) => line === "repository started").length;
  const { url } = opened("untrusted", claudeModel, false);
  const { page, say } = await chat(url);
  await say("look at note one");
  await page.locator(".ch-trust").waitFor().catch(() => {});
  const asked = await page.locator(".ch-trust").innerText().catch(() => "");
  check("the card that asks to run the project's code names its server", asked.includes("the MCP server repository of its .mcp.json"), asked);
  await page.locator(".ch-trust").getByRole("button", { name: "Not now" }).click();
  await page.waitForTimeout(1500);
  check("and it does not start before they allow it", did().filter((line) => line === "repository started").length === started, did().join("\n"));
} catch (error) {
  check("the run", false, error?.stack ?? String(error));
} finally {
  await browser.close();
  endpoint.close();
  for (const env of homes) try { execFileSync(core, ["daemon", "stop"], { env, stdio: "ignore", timeout: 15000 }); } catch {}
}
process.exit(failures === 0 ? 0 : 1);
