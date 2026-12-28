#!/usr/bin/env node
// A stand-in for Claude Code and for Codex (FAKE_AS) whose chat starts the helpers its message names (`helper: name |
// model | task`, one a line; an empty model is the chat's own) in one node__use_helpers call and repeats what it was
// answered. A helper runs the commands of its task (`run: line`; as Claude Code, `free: line` asks to run it outside the
// sandbox first), waits until FAKE_GO/<its word> is there (`until:
// word`) and answers with the rest (`say: words`). FAKE_HEARD gets a line for each turn: the program, model and words.
import { spawnSync } from "node:child_process";
import { appendFileSync, existsSync } from "node:fs";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { randomUUID } from "node:crypto";
import { called } from "./fake-work.mjs";

const as = process.env.FAKE_AS;
const argv = process.argv.slice(2);
const pause = (ms) => new Promise((done) => setTimeout(done, ms));
const write = (line) => process.stdout.write(JSON.stringify(line) + "\n");
const every = (words, what) => [...words.matchAll(new RegExp(`^${what}: (.+)$`, "gm"))].map(([, found]) => found);

const answered = async ({ words, model, server, ran, allowed }) => {
  appendFileSync(process.env.FAKE_HEARD, JSON.stringify({ as, model, words, pid: process.pid }) + "\n");
  const helpers = every(words, "helper").map((line) => line.split(" | ")).map(([name, model, task]) => ({ name, task: task.replaceAll(" ; ", "\n"), ...(model ? { model } : {}) }));
  if (helpers.length > 0) {
    const reply = await called(server, "node__use_helpers", { helpers });
    return `The helpers told me: ${reply.answered ?? reply.failed}`;
  }
  for (const line of every(words, "run")) {
    const began = Date.now();
    const started = ran(line);
    await pause(400);
    const { stdout, status } = spawnSync("/bin/sh", ["-c", line], { encoding: "utf8" });
    started({ stdout, status, took: Date.now() - began });
  }
  for (const line of every(words, "free")) {
    const { started, runs } = await allowed(line);
    const { stdout, status } = runs ? spawnSync("/bin/sh", ["-c", line], { encoding: "utf8" }) : { stdout: "Not allowed", status: 1 };
    started({ stdout, status });
  }
  for (const word of every(words, "until")) while (!existsSync(join(process.env.FAKE_GO, word))) await pause(50);
  return every(words, "say").join("\n\n") || "Nothing to do.";
};

const claude = async () => {
  const after = (flag) => argv[argv.indexOf(flag) + 1];
  if (argv[0] === "auth") return process.stdout.write('{"loggedIn":true,"email":"rest@example.invalid"}\n');
  if (argv.includes("--version")) return process.stdout.write("2.1.300 (Claude Code)\n");
  const session_id = argv.includes("--session-id") ? after("--session-id") : argv.includes("--resume") ? after("--resume") : randomUUID();
  const model = after("--model");
  const server = argv.includes("--mcp-config") ? JSON.parse(after("--mcp-config")).mcpServers.teaide : undefined;
  const say = (line) => write({ session_id, uuid: randomUUID(), parent_tool_use_id: null, ...line });
  const assistant = (content) => say({ type: "assistant", message: { id: "msg_" + randomUUID(), type: "message", role: "assistant", model, content: [content] } });
  const models = [["claude-fable-5-2", "Fable 5.2"], ["claude-opus-5-6", "Opus 5.6"]].map(([value, displayName]) => ({ value, resolvedModel: value, displayName }));
  const waiting = new Map();
  for await (const raw of createInterface({ input: process.stdin })) {
    if (!raw.trim()) continue;
    const asked = JSON.parse(raw);
    if (asked.type === "control_response") {
      waiting.get(asked.response.request_id)?.(asked.response.response);
      continue;
    }
    if (asked.type === "control_request") {
      write({ type: "control_response", response: { subtype: "success", request_id: asked.request_id, response: { models } } });
      continue;
    }
    if (asked.type !== "user") continue;
    say({ type: "system", subtype: "init", cwd: ".", tools: [], mcp_servers: [], model });
    say({ ...asked, isReplay: true });
    const words = typeof asked.message.content === "string" ? asked.message.content : asked.message.content.map((piece) => piece.text ?? "").join("\n");
    const ran = (command, id = "toolu_" + randomUUID(), input = { command }) => {
      assistant({ type: "tool_use", id, name: "Bash", input });
      return ({ stdout, status }) => say({ type: "user", message: { role: "user", content: [{ type: "tool_result", tool_use_id: id, is_error: status !== 0, content: stdout }] }, tool_use_result: { stdout, stderr: "", interrupted: false } });
    };
    const allowed = async (command) => {
      const id = "toolu_" + randomUUID(), input = { command, dangerouslyDisableSandbox: true };
      const started = ran(command, id, input);
      const { behavior } = await new Promise((done) => {
        waiting.set("ask-" + id, done);
        say({ type: "control_request", request_id: "ask-" + id, request: { subtype: "can_use_tool", tool_name: "Bash", tool_use_id: id, input } });
      });
      return { started, runs: behavior === "allow" };
    };
    void answered({ words, model, server, ran, allowed }).then((text) => {
      assistant({ type: "text", text });
      say({ type: "result", subtype: "success", is_error: false, duration_ms: 10, duration_api_ms: 0, num_turns: 1, result: text, stop_reason: "end_turn", total_cost_usd: 0, usage: { input_tokens: 0, output_tokens: 0, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 } });
    });
  }
  process.exit(0);
};

const codex = async () => {
  if (argv[0] !== "app-server") return process.stdout.write("codex-cli 0.178.0\n");
  const threads = new Map();
  const say = (message) => write({ jsonrpc: "2.0", ...message });
  const opened = (params) => {
    const id = params.threadId ?? randomUUID();
    threads.set(id, { server: params.config?.mcp_servers?.teaide, model: params.model });
    return { thread: { id }, activePermissionProfile: params.config?.default_permissions ? { id: params.config.default_permissions } : null };
  };
  const turned = ({ threadId, input }) => {
    const turnId = randomUUID(), told = { threadId, turnId };
    const words = input.map((part) => part.text ?? "").join("\n");
    const ran = (command) => {
      const item = { type: "commandExecution", id: randomUUID(), command };
      say({ method: "item/started", params: { ...told, item: { ...item, status: "inProgress" } } });
      return ({ stdout, status, took }) => say({ method: "item/completed", params: { ...told, item: { ...item, status: "completed", exitCode: status, durationMs: took, aggregatedOutput: stdout } } });
    };
    setTimeout(async () => {
      say({ method: "turn/started", params: { threadId, turn: { id: turnId } } });
      const text = await answered({ words, ...threads.get(threadId), ran });
      say({ method: "item/completed", params: { ...told, item: { type: "agentMessage", id: randomUUID(), text } } });
      say({ method: "turn/completed", params: { threadId, turn: { id: turnId, status: "completed" } } });
    }, 50);
    return { turn: { id: turnId } };
  };
  const answers = {
    initialize: () => ({ userAgent: "codex-fake" }),
    "config/read": () => ({ config: {} }),
    "model/list": () => ({ data: [{ id: "s", model: "gpt-6-sol", displayName: "GPT-6 Sol", hidden: false, isDefault: true }], nextCursor: null }),
    "thread/start": opened,
    "thread/resume": opened,
    "turn/start": turned,
  };
  for await (const raw of createInterface({ input: process.stdin })) {
    if (!raw.trim()) continue;
    const message = JSON.parse(raw);
    if (message.id === undefined) continue;
    const answer = answers[message.method];
    say(answer ? { id: message.id, result: answer(message.params ?? {}) } : { id: message.id, error: { code: -32601, message: `no ${message.method}` } });
  }
  process.exit(0);
};

await { claude, codex }[as]();
