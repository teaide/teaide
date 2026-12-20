#!/usr/bin/env node
// A stand-in for Claude Code on the person's own login, for a chat that asks for an edit. In the chat's own session
// (its system prompt offers node__start_work) it calls node__start_work through TeaIDE's MCP server and ends its turn.
// FAKE_CLAUDE_WORK lists the works it knows, latest last: the words in the chat that ask for each, whether they go on
// with the chat's work ("same") or start one ("new"), the task's brief, the files it writes and what it says when done.
// In the work's session it plans the task, then writes the files and says it is done; asked to make a widget, it
// answers with a small widget module named FAKE_CLAUDE_WIDGET.
import { spawn } from "node:child_process";
import { readFileSync } from "node:fs";
import { createInterface } from "node:readline";
import { randomUUID } from "node:crypto";

const argv = process.argv.slice(2);
const after = (flag) => argv[argv.indexOf(flag) + 1];
const session = argv.includes("--session-id") ? after("--session-id") : argv.includes("--resume") ? after("--resume") : randomUUID();
const system = argv.includes("--system-prompt-file") ? readFileSync(after("--system-prompt-file"), "utf8") : "";
const works = JSON.parse(process.env.FAKE_CLAUDE_WORK ?? "[]");
const say = (line) => process.stdout.write(JSON.stringify(line) + "\n");
const elm = (said, lines) => [said, "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task IoErr String", "main =", ...lines, "```"].join("\n");

const called = (name, args) =>
  new Promise((resolve) => {
    const server = JSON.parse(after("--mcp-config")).mcpServers.teaide;
    const child = spawn(server.command, server.args, { stdio: ["pipe", "pipe", "ignore"] });
    child.on("error", (error) => resolve({ failed: `TeaIDE's MCP server did not start: ${error.message}` }));
    child.on("exit", (code) => resolve({ failed: `TeaIDE's MCP server exited with ${code} before it answered.` }));
    const lines = createInterface({ input: child.stdout });
    const send = (message) => child.stdin.write(JSON.stringify({ jsonrpc: "2.0", ...message }) + "\n");
    lines.on("line", (line) => {
      const message = JSON.parse(line);
      if (message.id === 1) {
        send({ method: "notifications/initialized" });
        send({ id: 2, method: "tools/call", params: { name, arguments: args } });
      } else if (message.id === 2) {
        child.kill();
        resolve(message.error ? { failed: JSON.stringify(message.error) } : { answered: message.result?.content?.[0]?.text ?? "" });
      }
    });
    send({ id: 1, method: "initialize", params: { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "fake-claude", version: "1" } } });
  });

const widget = process.env.FAKE_CLAUDE_WIDGET ?? "Dictaphone";
const made = [
  "```elm", `module ${widget} exposing (main)`, "", "import Live", "import Widget", "", "",
  "main : Live.Program () () (Widget.Widget ())", "main =", "    Live.program",
  "        { init = ( (), Cmd.none )", "        , update = \\_ model -> ( model, Cmd.none )",
  `        , view = \\_ -> Widget.emptyState Widget.NoData "Ready to record" "Press record to start." []`,
  "        , subscriptions = \\_ -> Sub.none", "        }", "```",
].join("\n");

const answered = (asked) => {
  if (!system.includes("node__start_work") && (system + asked).includes("Live.Program")) return Promise.resolve(made);
  const { words, work, brief, files, done } = works.findLast((known) => asked.includes(known.words) || asked.includes(known.brief)) ?? works[0];
  if (system.includes("node__start_work")) return called("node__start_work", { work }).then((outcome) => outcome.failed ?? "Started the work on it.");
  const ran = (from) => asked.slice(asked.lastIndexOf(from)).includes("main finished with");
  if (asked.includes(brief)) {
    if (ran(brief)) return Promise.resolve(done);
    const writes = Object.entries(files).map(([path, text], at) => `    ${at === 0 ? "" : "|> andThen (\\_ -> "}write ${JSON.stringify(path)} ${JSON.stringify(text)}${at === 0 ? "" : ")"}`);
    return Promise.resolve(elm("Writing the comments.", [...writes, '        |> map (\\_ -> "written")']));
  }
  if (ran(words)) return Promise.resolve(["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: brief, brief }] }), "```"].join("\n"));
  const first = Object.keys(files)[0] ?? "README.md";
  return Promise.resolve(elm("Reading the files.", [`    read ${JSON.stringify(first)}`, '        |> map (\\_ -> "read")']));
};

for await (const raw of createInterface({ input: process.stdin })) {
  if (!raw.trim()) continue;
  const asked = JSON.parse(raw);
  say({ type: "system", subtype: "init", cwd: ".", session_id: session, tools: [], mcp_servers: [], model: "claude-sonnet-5-5" });
  say({ ...asked, session_id: session, parent_tool_use_id: null, uuid: randomUUID(), isReplay: true });
  const text = await answered(raw);
  say({ type: "assistant", message: { id: "msg_" + randomUUID(), type: "message", role: "assistant", model: "claude-sonnet-5-5", content: [{ type: "text", text }] }, parent_tool_use_id: null, session_id: session, uuid: randomUUID() });
  say({ type: "result", subtype: "success", is_error: false, duration_ms: 10, duration_api_ms: 0, num_turns: 1, result: text, stop_reason: "end_turn", session_id: session, total_cost_usd: 0, usage: { input_tokens: 0, output_tokens: 0, cache_read_input_tokens: 0, cache_creation_input_tokens: 0 } });
}
