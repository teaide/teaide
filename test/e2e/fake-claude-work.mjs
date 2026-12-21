#!/usr/bin/env node
// A stand-in for Claude Code on the person's own login: Claude Code's stream-json wire around fake-work.mjs.
import { readFileSync } from "node:fs";
import { createInterface } from "node:readline";
import { randomUUID } from "node:crypto";
import { answered } from "./fake-work.mjs";

const argv = process.argv.slice(2);
const after = (flag) => argv[argv.indexOf(flag) + 1];
const session = argv.includes("--session-id") ? after("--session-id") : argv.includes("--resume") ? after("--resume") : randomUUID();
const system = argv.includes("--system-prompt-file") ? readFileSync(after("--system-prompt-file"), "utf8") : "";
const server = argv.includes("--mcp-config") ? JSON.parse(after("--mcp-config")).mcpServers.teaide : undefined;
const say = (line) => process.stdout.write(JSON.stringify(line) + "\n");

for await (const raw of createInterface({ input: process.stdin })) {
  if (!raw.trim()) continue;
  const asked = JSON.parse(raw);
  say({ type: "system", subtype: "init", cwd: ".", session_id: session, tools: [], mcp_servers: [], model: "claude-sonnet-5-5" });
  say({ ...asked, session_id: session, parent_tool_use_id: null, uuid: randomUUID(), isReplay: true });
  const answers = (text) => say({ type: "assistant", message: { id: "msg_" + randomUUID(), type: "message", role: "assistant", model: "claude-sonnet-5-5", content: [{ type: "text", text }] }, parent_tool_use_id: null, session_id: session, uuid: randomUUID() });
  if (process.env.FAKE_INTERIM) answers(process.env.FAKE_INTERIM);
  const text = await answered({ system, asked: raw, server });
  answers(text);
  say({ type: "result", subtype: "success", is_error: false, duration_ms: 10, duration_api_ms: 0, num_turns: 1, result: text, stop_reason: "end_turn", session_id: session, total_cost_usd: 0, usage: { input_tokens: 0, output_tokens: 0, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 } });
}
