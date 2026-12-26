#!/usr/bin/env node
// A stand-in for Codex on the person's own login: `codex app-server`'s JSON-RPC around fake-work.mjs. A thread it
// resumes, or one whose prompt once offered node__start_work, is the chat's own; any other is a goal's. A goal's turn waits
// FAKE_THINKING_MS before it answers, as a model thinks. In a folder named FAKE_CODE_MODE_IN it acts as Codex's
// code-mode models do: a goal's planner first answers with a plan it has not looked for, and the first program the
// planner writes goes to Codex's own JavaScript `exec`, fails there with a SyntaxError no app-server item shows, and the turn
// ends in words alone. With FAKE_CODE_MODE=1 the chat's own turn reads every prompt its thread was given (kept in a temporary file by thread, since a
// resumed thread starts a new app-server), as a code-mode chat session
// does whose only native tool is exec: the MCP tools it calls show as mcpToolCall items. Any other command prints a
// version and ends.
import { createInterface } from "node:readline";
import { randomUUID } from "node:crypto";
import { appendFileSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { answered } from "./fake-work.mjs";

if (process.argv[2] !== "app-server") {
  process.stdout.write("codex-cli 0.178.0\n");
  process.exit(0);
}
const thinking = Number(process.env.FAKE_THINKING_MS ?? "0");
const nativeCodeMode = process.env.FAKE_CODE_MODE === "1";
const say = (message) => process.stdout.write(JSON.stringify({ jsonrpc: "2.0", ...message }) + "\n");
const threads = new Map();
const codeMode = process.env.FAKE_CODE_MODE_IN !== undefined && process.cwd().split("/").includes(process.env.FAKE_CODE_MODE_IN);
let execed = false;
const coded = async (reply, asked, server) => {
  if (!codeMode || execed || !asked.includes("Plan this goal")) return reply();
  if (!asked.includes("You have not looked at the workspace yet")) return answered({ system: "", asked: asked + "\nmain finished with", server });
  const text = await reply();
  if (!text.includes("```elm")) return text;
  execed = true;
  return "The program to view the repository did not start, so I cannot choose the files with confidence.";
};
const opened = (params, chat) => {
  const id = params.threadId ?? randomUUID();
  threads.set(id, { server: params.config?.mcp_servers?.teaide, chat });
  return { thread: { id }, activePermissionProfile: params.config?.default_permissions ? { id: params.config.default_permissions } : null };
};
const turned = async (params) => {
  const turn = randomUUID();
  const thread = threads.get(params.threadId) ?? { chat: false };
  const asked = params.input.map((part) => part.text ?? "").join("\n");
  const chat = thread.chat || asked.includes("node__start_work");
  thread.chat = chat;
  setTimeout(async () => {
    const told = { threadId: params.threadId, turnId: turn };
    say({ method: "turn/started", params: { threadId: params.threadId, turn: { id: turn } } });
    if (!chat) await new Promise((done) => setTimeout(done, thinking));
    const heard = (tool, response) => {
      const item = { type: "mcpToolCall", id: randomUUID(), server: "teaide", tool };
      say({ method: "item/started", params: { ...told, item: { ...item, status: "inProgress" } } });
      return response.finally(() =>
        say({ method: "item/completed", params: { ...told, item: { ...item, status: "completed" } } }));
    };
    const remembered = () => {
      const kept = join(tmpdir(), `fake-codex-${params.threadId}`);
      appendFileSync(kept, asked + "\n");
      return readFileSync(kept, "utf8");
    };
    const reply = () => answered({ system: chat ? (nativeCodeMode ? remembered() : "node__start_work") : "", asked, server: thread.server, heard });
    const text = chat ? await reply() : await coded(reply, asked, thread.server);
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
