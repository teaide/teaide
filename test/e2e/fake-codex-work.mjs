#!/usr/bin/env node
// A stand-in for Codex on the person's own login: `codex app-server`'s JSON-RPC around fake-work.mjs. A thread it
// resumes, or one whose prompt offers node__start_work, is the chat's own; any other is a goal's. A goal's turn waits
// FAKE_THINKING_MS before it answers, as a model thinks. With FAKE_CODE_MODE=1 it is Codex on a ChatGPT login in code
// mode: the chat's turn reads its whole prompt, its only native tool is exec, which shows no item, and the MCP tools it
// calls from exec show as mcpToolCall items. Any other command prints a version and ends.
import { createInterface } from "node:readline";
import { randomUUID } from "node:crypto";
import { answered } from "./fake-work.mjs";

if (process.argv[2] !== "app-server") {
  process.stdout.write("codex-cli 0.178.0\n");
  process.exit(0);
}
const thinking = Number(process.env.FAKE_THINKING_MS ?? "0");
const codeMode = process.env.FAKE_CODE_MODE === "1";
const say = (message) => process.stdout.write(JSON.stringify({ jsonrpc: "2.0", ...message }) + "\n");
const threads = new Map();
const opened = (params, chat) => {
  const id = params.threadId ?? randomUUID();
  threads.set(id, { server: params.config?.mcp_servers?.teaide, chat });
  return { thread: { id } };
};
const turned = async (params) => {
  const turn = randomUUID();
  const thread = threads.get(params.threadId) ?? { chat: false };
  const asked = params.input.map((part) => part.text ?? "").join("\n");
  const chat = thread.chat || asked.includes("node__start_work");
  setTimeout(async () => {
    const told = { threadId: params.threadId, turnId: turn };
    say({ method: "turn/started", params: { threadId: params.threadId, turn: { id: turn } } });
    if (!chat) await new Promise((done) => setTimeout(done, thinking));
    const heard = (tool) =>
      say({ method: "item/completed", params: { ...told, item: { type: "mcpToolCall", id: randomUUID(), server: "teaide", tool, status: "completed" } } });
    const text = await answered({ system: chat ? (codeMode ? asked : "node__start_work") : "", asked, server: thread.server, heard });
    say({ method: "item/completed", params: { ...told, item: { type: "agentMessage", id: randomUUID(), text } } });
    say({ method: "turn/completed", params: { threadId: params.threadId, turn: { id: turn, status: "completed" } } });
  }, 50);
  return { turn: { id: turn } };
};
const answers = {
  initialize: () => ({ userAgent: "codex-fake" }),
  "config/read": () => ({ config: {} }),
  "thread/start": (params) => opened(params, false),
  "thread/resume": (params) => opened(params, true),
  "turn/start": turned,
};
for await (const raw of createInterface({ input: process.stdin })) {
  if (!raw.trim()) continue;
  const message = JSON.parse(raw);
  if (message.id === undefined) continue;
  const answer = answers[message.method];
  say(answer ? { id: message.id, result: await answer(message.params ?? {}) } : { id: message.id, error: { code: -32601, message: `no ${message.method}` } });
}
