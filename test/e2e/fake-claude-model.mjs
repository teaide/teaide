#!/usr/bin/env node
// A stand-in for Claude Code on several models: it lists them, puts its chat on the one a message names (`by: name`)
// with node__use_model when it is not that one yet, and answers with the model it runs on and what the tool said.
import { appendFileSync } from "node:fs";
import { createInterface } from "node:readline";
import { randomUUID } from "node:crypto";
import { called } from "./fake-work.mjs";

const argv = process.argv.slice(2);
const after = (flag) => argv[argv.indexOf(flag) + 1];
const session_id = argv.includes("--session-id") ? after("--session-id") : argv.includes("--resume") ? after("--resume") : randomUUID();
const model = after("--model");
const server = argv.includes("--mcp-config") ? JSON.parse(after("--mcp-config")).mcpServers.teaide : undefined;
const say = (line) => process.stdout.write(JSON.stringify({ session_id, uuid: randomUUID(), parent_tool_use_id: null, ...line }) + "\n");
const models = [["claude-fable-5-2", "Fable 5.2"], ["claude-opus-5-6", "Opus 5.6"], ["claude-opus-5-5", "Opus 5.5"]].map(([value, displayName]) => ({ value, resolvedModel: value, displayName }));

for await (const raw of createInterface({ input: process.stdin })) {
  if (!raw.trim()) continue;
  const asked = JSON.parse(raw);
  if (asked.type === "control_request") {
    process.stdout.write(JSON.stringify({ type: "control_response", response: { subtype: "success", request_id: asked.request_id, response: { models } } }) + "\n");
    continue;
  }
  if (asked.type !== "user") continue;
  say({ type: "system", subtype: "init", cwd: ".", tools: [], mcp_servers: [], model });
  say({ ...asked, isReplay: true });
  const words = typeof asked.message.content === "string" ? asked.message.content : asked.message.content.map((piece) => piece.text ?? "").join("\n");
  appendFileSync(process.env.FAKE_HEARD, JSON.stringify({ model, session_id, words }) + "\n");
  const wanted = words.match(/by: (.+)$/m)?.[1];
  const moved = wanted && !words.includes("you are it") ? await called(server, "node__use_model", { model: wanted }) : undefined;
  const result = moved ? `Asked for ${wanted}: ${moved.answered ?? moved.failed}` : `Done by ${model}.`;
  say({ type: "assistant", message: { id: "msg_" + randomUUID(), type: "message", role: "assistant", model, content: [{ type: "text", text: result }] } });
  say({ type: "result", subtype: "success", is_error: false, duration_ms: 10, duration_api_ms: 0, num_turns: 1, result, stop_reason: "end_turn", total_cost_usd: 0, usage: { input_tokens: 0, output_tokens: 0, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 } });
}
