#!/usr/bin/env node
// A stand-in for Claude Code that runs the commands its message names (`run: line as: its words`, one a line) at once
// with its own Bash tool, as Claude Code does: each in a group of its own, its output in a file. What it was told while the command ran, it repeats in its answer.
import { spawn } from "node:child_process";
import { mkdtempSync, openSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { randomUUID } from "node:crypto";

const argv = process.argv.slice(2);
const after = (flag) => argv[argv.indexOf(flag) + 1];
const session_id = argv.includes("--session-id") ? after("--session-id") : argv.includes("--resume") ? after("--resume") : randomUUID();
const say = (line) => process.stdout.write(JSON.stringify({ session_id, uuid: randomUUID(), parent_tool_use_id: null, ...line }) + "\n");
const assistant = (content) => say({ type: "assistant", message: { id: "msg_" + randomUUID(), type: "message", role: "assistant", model: "claude-sonnet-5-5", content: [content] } });
let busy = false;
const told = [];
const worded = (message) => (typeof message.content === "string" ? message.content : message.content.map((piece) => piece.text ?? "").join("\n"));

for await (const raw of createInterface({ input: process.stdin })) {
  if (!raw.trim()) continue;
  const asked = JSON.parse(raw);
  if (asked.type !== "user") continue;
  say({ ...asked, isReplay: true });
  const words = worded(asked.message);
  if (busy) { told.push(words); continue; }
  const commands = [...words.matchAll(/run: (.+?)(?: as: (.+))?$/gm)].map(([, command, description]) => ({ command, description }));
  const finish = (text) => {
    busy = false;
    assistant({ type: "text", text });
    say({ type: "result", subtype: "success", is_error: false, duration_ms: 10, duration_api_ms: 0, num_turns: 1, result: text, stop_reason: "end_turn", total_cost_usd: 0, usage: { input_tokens: 0, output_tokens: 0, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 } });
  };
  say({ type: "system", subtype: "init", cwd: ".", tools: [], mcp_servers: [], model: "claude-sonnet-5-5" });
  if (commands.length === 0) { finish("Nothing to run."); continue; }
  busy = true;
  let left = commands.length;
  for (const { command, description } of commands) {
  const id = "toolu_" + randomUUID(), file = join(mkdtempSync(join(tmpdir(), "teaide-command-")), "output");
  const out = openSync(file, "w");
  assistant({ type: "tool_use", id, name: "Bash", input: { command, description } });
  spawn("/bin/sh", ["-c", `eval '${command.replaceAll("'", "'\\''")}'`], { detached: true, stdio: ["ignore", out, out] }).on("exit", (code, signal) => {
    const said = readFileSync(file, "utf8"), status = signal ? 143 : code;
    say({ type: "user", message: { role: "user", content: [{ type: "tool_result", tool_use_id: id, is_error: status !== 0, content: status === 0 ? said : `Exit code ${status}\n${said}` }] }, tool_use_result: { stdout: said, stderr: "", interrupted: false } });
    left -= 1;
    if (left === 0) setTimeout(() => finish(told.length > 0 ? "I was told: " + told.splice(0).join(" ") : "It ended by itself."), 300);
  });
  }
}
