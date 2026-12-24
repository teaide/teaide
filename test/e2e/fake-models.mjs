// Fakes of every kind of model TeaIDE runs, driven by one scenario so each transport decides the same way: a replay
// script (teagent), a Codex app server that calls TeaIDE's tools over MCP in a chat's turn, and an OpenAI-compatible
// endpoint (Qwen through Ollama, vLLM or OpenRouter). A scenario names turns by the person's words:
//   asks:  [{ words, calls: [call], say, wait }]   a chat's turn: the calls in order, then the answer; the fake Codex
//          holds it back for wait milliseconds, when given
//   plans: [{ words, turns: [{ call } | { say }] }]   a goal's planner, one reply per turn
// where a call is { elm: "Node.startWork { work = Just Node.New }", imports: ["Node"], mcp: ["node__start_work", { work: "new" }] }.
// No network: the endpoint listens on 127.0.0.1, the fake Codex is a local script. Like codex-cli 0.177.4, the fake
// Codex offers its own shell, images and web search unless the thread's config turns them off, and under approval
// policy never refuses an MCP call unless the server's tools are approved. It reads AGENTS.md as Codex does, from
// CODEX_HOME and from the project's root (the nearest folder with .git, else the thread's cwd) down to the cwd, and puts
// them before each turn's words in the prompt it records; config/read names the MCP servers in CODEX_HOME/config.toml.
import { createServer } from "node:http";
import { writeFileSync } from "node:fs";
import { join } from "node:path";

export const program = (call) => [
  "I'll use a TeaIDE tool.", "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", ...call.imports.map((name) => "import " + name), "", "",
  "main : Task String String", "main =", "    " + call.elm, '        |> mapErr (\\_ -> "the call failed")', '        |> map (\\_ -> "done")', "```",
].join("\n");

const hosted = (turn) => ("call" in turn ? program(turn.call) : turn.say);

export const replayScript = (scenario) => ({
  questions: scenario.asks.map((ask) => ({ question: ask.words, turns: [...ask.calls.map(program), ask.say, ask.say, ask.say].map((reply) => ({ reply })) })),
  goals: scenario.plans.map((plan) => ({ goal: plan.words, planner: plan.turns.map((turn) => ({ reply: hosted(turn) })) })),
});

const lower = (text) => text.toLowerCase();
const kind = (prompt) => (prompt.includes("Plan this goal for a team of coding agents") ? "plans" : "asks");
const pick = (scenario, prompt) => scenario[kind(prompt)].find((entry) => lower(prompt).includes(lower(entry.words)));
const reply = (scenario, prompt, told) => {
  const entry = pick(scenario, prompt);
  if (!entry) return "The fake has no turn for this request.";
  const turns = "turns" in entry ? entry.turns.map(hosted) : [...entry.calls.map(program), entry.say];
  return turns[Math.min(told, turns.length - 1)];
};

export const startOpenai = async (scenario, heard = () => {}, before = async () => {}) => {
  const server = createServer((request, response) => {
    let body = "";
    request.on("data", (chunk) => (body += chunk));
    request.on("end", async () => {
      const asked = JSON.parse(body);
      heard({ path: request.url, authorization: request.headers.authorization, body: asked });
      const prompt = asked.messages.map((message) => (typeof message.content === "string" ? message.content : message.content.map((part) => part.text ?? "").join(""))).join("\n\n");
      const told = asked.messages.filter((message) => message.role === "assistant").length;
      const refused = await before(prompt);
      if (refused) {
        response.writeHead(refused.status, { "content-type": "application/json" });
        return response.end(JSON.stringify({ error: { message: refused.message } }));
      }
      const text = reply(scenario, prompt, told);
      response.writeHead(200, { "content-type": "text/event-stream" });
      const chunk = (fields) => response.write("data: " + JSON.stringify({ id: "fake", object: "chat.completion.chunk", model: asked.model, ...fields }) + "\n\n");
      for (const piece of text.match(/[\s\S]{1,40}/g) ?? [""]) chunk({ choices: [{ index: 0, delta: { content: piece }, finish_reason: null }] });
      chunk({ choices: [{ index: 0, delta: {}, finish_reason: "stop" }] });
      chunk({ choices: [], usage: { prompt_tokens: Math.ceil(prompt.length / 4), completion_tokens: Math.ceil(text.length / 4), prompt_tokens_details: { cached_tokens: 0 } } });
      response.end("data: [DONE]\n\n");
    });
  });
  await new Promise((ready) => server.listen(0, "127.0.0.1", ready));
  return { url: `http://127.0.0.1:${server.address().port}/v1`, close: () => server.close() };
};

// An MCP client over stdio, as Codex runs one: started from the thread's mcp_servers config, then initialize,
// tools/list and tools/call. Shared by the fake Codex here and the one in model-settings.mjs.
export const mcpClient = `
const mcpCall = async (server, calls) => {
  const child = require("node:child_process").spawn(server.command, server.args, { stdio: ["pipe", "pipe", "inherit"] });
  const pending = new Map();
  let next = 0;
  require("node:readline").createInterface({ input: child.stdout }).on("line", (line) => {
    const message = JSON.parse(line);
    const waiting = pending.get(message.id);
    if (waiting) { pending.delete(message.id); waiting(message); }
  });
  const request = (method, params) => new Promise((answered) => { next += 1; pending.set(next, answered); child.stdin.write(JSON.stringify({ jsonrpc: "2.0", id: next, method, params }) + "\\n"); });
  await request("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "fake-codex", version: "1" } });
  child.stdin.write(JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized" }) + "\\n");
  const listed = await request("tools/list", {});
  const names = listed.result.tools.map((tool) => tool.name);
  const results = [];
  for (const [name, args] of calls) {
    if (!names.includes(name)) { results.push({ missing: name }); continue; }
    results.push((await request("tools/call", { name, arguments: args })).result);
  }
  child.kill();
  return { names, results };
};
`;

export const writeCodex = (folder, scenarioFile) => {
  const path = join(folder, "codex");
  writeFileSync(path, `#!/usr/bin/env node
const { createInterface } = require("node:readline");
const fs = require("node:fs");
if (!process.argv.includes("app-server")) process.exit(2);
const scenario = JSON.parse(fs.readFileSync(${JSON.stringify(scenarioFile)}, "utf8"));
const record = (entry) => fs.appendFileSync(${JSON.stringify(scenarioFile + ".heard.jsonl")}, JSON.stringify(entry) + "\\n");
${mcpClient}
const threadId = "fake-thread";
const turnId = "fake-turn";
let config = {};
let policy = "never";
let instructions = "";
const { dirname } = require("node:path");
const codexHome = process.env.CODEX_HOME ?? "";
const read = (path) => { try { return fs.readFileSync(path, "utf8"); } catch { return null; } };
const theirs = () => Object.fromEntries([...(read(codexHome + "/config.toml") ?? "").matchAll(/^\\[mcp_servers\\.([^\\].]+)\\]/gm)].map((found) => [found[1], { enabled: true }]));
const agents = (cwd) => {
  const up = (folder) => (fs.existsSync(folder + "/.git") ? folder : dirname(folder) === folder ? null : up(dirname(folder)));
  const root = up(cwd) ?? cwd;
  const chain = [];
  for (let folder = cwd; ; folder = dirname(folder)) {
    chain.unshift(folder);
    if (folder === root || dirname(folder) === folder) break;
  }
  const found = [read(codexHome + "/AGENTS.md"), ...chain.map((folder) => read(folder + "/AGENTS.md"))].filter((text) => text !== null);
  return found.length === 0 ? "" : "# AGENTS.md instructions for " + cwd + "\\n\\n<INSTRUCTIONS>\\n" + found.join("\\n") + "\\n</INSTRUCTIONS>\\n\\n";
};
const offered = () => [
  ...(config.features?.shell_tool === false ? [] : ["exec_command", "write_stdin"]),
  ...(config.features?.view_image === false ? [] : ["view_image"]),
  ...(config.web_search === "disabled" ? [] : ["web_search"]),
  "apply_patch",
];
const send = (event) => process.stdout.write(JSON.stringify(event) + "\\n");
const notify = (method, params) => send({ method, params: { threadId, turnId, ...params } });
const answer = (text) => {
  notify("item/agentMessage/delta", { itemId: "final", delta: text });
  notify("item/completed", { item: { type: "agentMessage", id: "final", text } });
  notify("turn/completed", { turn: { id: turnId, status: "completed" } });
};
const lower = (text) => text.toLowerCase();
const programOf = ${program.toString()};
const hosted = (turn) => ("call" in turn ? programOf(turn.call) : turn.say);
createInterface({ input: process.stdin }).on("line", async (line) => {
  const { id, method, params } = JSON.parse(line);
  const reply = (result) => send({ id, result });
  switch (method) {
    case "initialize":
      reply({});
      break;
    case "config/read":
      reply({ config: { mcp_servers: theirs() }, origins: {} });
      break;
    case "thread/start":
      config = params.config ?? {};
      policy = params.approvalPolicy ?? policy;
      instructions = agents(params.cwd ?? process.cwd());
      record({ thread: { sandbox: params.sandbox, approvalPolicy: params.approvalPolicy, config, offered: offered(), args: process.argv.slice(2) } });
      reply({ thread: { id: threadId } });
      break;
    case "thread/resume":
      config = params.config ?? config;
      policy = params.approvalPolicy ?? policy;
      instructions = agents(params.cwd ?? process.cwd());
      record({ resumed: params.threadId });
      reply({ thread: { id: params.threadId } });
      break;
    case "thread/fork":
      config = params.config ?? config;
      policy = params.approvalPolicy ?? policy;
      instructions = agents(params.cwd ?? process.cwd());
      record({ forked: params.threadId, through: params.lastTurnId });
      reply({ thread: { id: params.threadId + "-fork", forkedFromId: params.threadId } });
      break;
    case "turn/interrupt":
      reply({});
      break;
    case "turn/start": {
      const said = params.input.map((part) => part.text ?? "").join("");
      const prompt = instructions + said;
      reply({ turn: { id: turnId } });
      notify("turn/started", { turn: { id: turnId } });
      const planning = said.includes("Plan this goal for a team of coding agents");
      const entry = (planning ? scenario.plans : scenario.asks).find((known) => lower(said).includes(lower(known.words)));
      if (!entry) return answer("The fake has no turn for this request.");
      if (planning) {
        record({ plan: entry.words, said: prompt });
        const told = Math.max(0, said.split("## You").length - 2);
        return answer(hosted(entry.turns[Math.min(told, entry.turns.length - 1)]));
      }
      const server = config.mcp_servers?.teaide;
      if (!server) return answer("TeaIDE gave this turn no tools.");
      for (const call of entry.calls) notify("item/started", { item: { type: "mcpToolCall", server: "teaide", tool: call.mcp[0] } });
      const refusal = policy === "never" && server.default_tools_approval_mode !== "approve" ? "MCP tool call requires approval, but approval policy is never" : null;
      const { names, results } = refusal
        ? { names: [], results: entry.calls.map(() => ({ content: [{ type: "text", text: refusal }], isError: true })) }
        : await mcpCall(server, entry.calls.map((call) => call.mcp));
      record({ ask: entry.words, prompt, names, results, offered: offered() });
      if (entry.wait) await new Promise((done) => setTimeout(done, entry.wait));
      answer(entry.say);
      break;
    }
    default:
      if (id !== undefined) send({ id, error: { code: -32601, message: "The fake Codex does not know " + method } });
  }
});
`, { mode: 0o755 });
  return path;
};
