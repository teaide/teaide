// What a fake of the person's own Claude Code or Codex answers, whichever runtime's wire carries it. In the chat's own
// session (its instructions offer node__start_work) it calls node__start_work through TeaIDE's MCP server and ends its
// turn. FAKE_WORK lists the works it knows, latest last: the words in the chat that ask for each, whether they go on
// with the chat's work ("same") or start one ("new"), the task's brief, the files it writes and what it says when done.
// When the chat's own session offers TeaIDE's Session tools (session__write), a known edit is done by that session
// itself: it reads the first file and writes each file, then says it is done; [heard] hears each MCP tool it calls. A
// work with an answer is only answered in words. A work with a shell line runs it with session__shell and answers what it printed. A work that runs a command runs it on this computer with terminal__run_command, which asks the person.
// Asked "show me <path>", it opens that file on the person's screen with ui__open. Asked "read <path> <n> times", it
// reads that file n times over one MCP connection, as a code-mode program that printed too little reads it again. FAKE_CALLS, when set, names a file
// that gets the name of every MCP tool it calls, a line each. In the work's session it plans the task, then writes the files and says it is done; asked to make a widget, it
// answers with a small widget module named FAKE_WIDGET.
import { spawn } from "node:child_process";
import { appendFileSync } from "node:fs";
import { createInterface } from "node:readline";

const works = JSON.parse(process.env.FAKE_WORK ?? "[]");
const elm = (said, lines) => [said, "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task IoErr String", "main =", ...lines, "```"].join("\n");

export const called = (server, name, args, resource) =>
  new Promise((resolve) => {
    const child = spawn(server.command, server.args, { stdio: ["pipe", "pipe", "ignore"] });
    child.on("error", (error) => resolve({ failed: `TeaIDE's MCP server did not start: ${error.message}` }));
    child.on("exit", (code) => resolve({ failed: `TeaIDE's MCP server exited with ${code} before it answered.` }));
    const lines = createInterface({ input: child.stdout });
    const send = (message) => child.stdin.write(JSON.stringify({ jsonrpc: "2.0", ...message }) + "\n");
    lines.on("line", (line) => {
      const message = JSON.parse(line);
      if (message.id === 1) {
        send({ method: "notifications/initialized" });
        send(resource
          ? { id: 2, method: "resources/read", params: { uri: resource } }
          : { id: 2, method: "tools/call", params: { name, arguments: args } });
      } else if (message.id === 2) {
        child.kill();
        const content = message.result?.content ?? message.result?.contents ?? [];
        resolve(message.error
          ? { failed: JSON.stringify(message.error) }
          : { answered: content[0]?.text ?? "", refused: message.result?.isError, image: content.find((part) => part.type === "image") });
      }
    });
    send({ id: 1, method: "initialize", params: { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "fake-claude", version: "1" } } });
  });

const repeated = (server, name, args, times) =>
  new Promise((resolve) => {
    const child = spawn(server.command, server.args, { stdio: ["pipe", "pipe", "ignore"] });
    child.on("error", (error) => resolve({ failed: `TeaIDE's MCP server did not start: ${error.message}` }));
    child.on("exit", (code) => resolve({ failed: `TeaIDE's MCP server exited with ${code} before it answered.` }));
    const lines = createInterface({ input: child.stdout });
    const send = (message) => child.stdin.write(JSON.stringify({ jsonrpc: "2.0", ...message }) + "\n");
    let made = 0;
    const next = () => send({ id: 2 + made, method: "tools/call", params: { name, arguments: args } });
    lines.on("line", (line) => {
      const message = JSON.parse(line);
      if (message.id === 1) {
        send({ method: "notifications/initialized" });
        next();
      } else if (message.id === 2 + made) {
        made += 1;
        if (message.error || message.result?.isError) {
          child.kill();
          resolve({ failed: `Call ${made} was refused: ${message.error ? JSON.stringify(message.error) : message.result?.content?.[0]?.text}` });
        } else if (made === times) {
          child.kill();
          resolve({ answered: `Read it ${times} times.` });
        } else next();
      }
    });
    send({ id: 1, method: "initialize", params: { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "fake-claude", version: "1" } } });
  });

const widgetScenarios = JSON.parse(process.env.FAKE_NATIVE_WIDGETS ?? "[]");

const press = (tree, path = []) => {
  if (tree === null || typeof tree !== "object") return null;
  if (Object.hasOwn(tree, "onPress")) return [...path, "onPress"];
  for (const [key, child] of Object.entries(tree)) {
    const found = press(child, [...path, Array.isArray(tree) ? Number(key) : key]);
    if (found) return found;
  }
  return null;
};

const widget = process.env.FAKE_WIDGET ?? "Dictaphone";
const made = [
  "```elm", `module ${widget} exposing (main)`, "", "import Live", "import Widget", "", "",
  "main : Live.Program Int () (Widget.Widget ())", "main =", "    Live.program",
  "        { init = ( 0, Cmd.none )", "        , update = \\_ count -> ( count + 1, Cmd.none )",
  `        , view = \\count -> Widget.column [ Widget.emptyState Widget.NoData "Ready to record" ("Recorded " ++ String.fromInt count) [], Widget.button "Record" () ]`,
  "        , subscriptions = \\_ -> Sub.none", "        }", "```",
].join("\n");

const noted = (name) => process.env.FAKE_CALLS && appendFileSync(process.env.FAKE_CALLS, name + "\n");

export const answered = async ({ system, asked, server, heard = (_tool, response) => response }) => {
  const call = (server, name, args) => {
    noted(name);
    return heard(name, called(server, name, args));
  };
  const widgetScenario = widgetScenarios.find((scenario) => asked.includes(scenario.words));
  if (widgetScenario && server) {
    let frame;
    for (const step of widgetScenario.steps) {
      const path = step.press ? press(frame) : null;
      if (step.press && !path) return "Fixture could not find a widget button.";
      const argument = path ? { name: step.args.name, event: { path } } : step.args;
      const answer = step.uri ? await called(server, null, null, step.uri) : await call(server, step.tool, argument);
      if (answer.failed || Boolean(answer.refused) !== (step.refused ?? false) || !step.expect.every((part) => answer.answered.includes(part))) {
        return "Fixture expected " + step.expect.join(", ") + " from " + (step.tool ?? step.uri) + ": " + (answer.failed ?? answer.answered);
      }
      if (step.image && (answer.image?.mimeType !== "image/png" || !answer.image?.data)) {
        return "Fixture did not receive the widget PNG.";
      }
      if (step.frame) {
        const response = JSON.parse(answer.answered);
        frame = response[1]?.tree;
        if (!frame) return "Fixture did not receive a frame: " + answer.answered;
      }
    }
    return widgetScenario.done;
  }
  if (!system.includes("node__start_work") && (system + asked).includes("Live.Program")) return made;
  const { words, work, brief, files, done, answer, runs, shell, worktree } = works.findLast((known) => asked.includes(known.words) || asked.includes(known.brief)) ?? works[0];
  if (answer && asked.includes(words)) return answer;
  if (shell && asked.includes(words)) {
    const ran = await call(server, "session__shell", { command: shell });
    return ran.failed ?? `${done} ${ran.answered}`;
  }
  if (runs && asked.includes(words)) {
    if (worktree) {
      const made = await call(server, "node__chat_worktree", { name: worktree });
      if (made.failed) return made.failed;
    }
    for (const [path, content] of Object.entries(files)) {
      const wrote = await call(server, "session__write", { path, content });
      if (wrote.failed) return wrote.failed;
    }
    const ran = await call(server, "terminal__run_command", { command: runs });
    return ran.failed ?? done;
  }
  const showing = asked.match(/show me ([\w./-]+)/);
  if (system.includes("ui__open") && showing) {
    const shown = await call(server, "ui__open", { ref: `teaide:file/${showing[1]}` });
    return shown.failed ?? shown.answered;
  }
  const rereading = asked.match(/read ([\w./-]+) (\d+) times/);
  if (system.includes("session__read") && rereading) {
    noted("session__read");
    const read = await heard("session__read", repeated(server, "session__read", { path: rereading[1] }, Number(rereading[2])));
    return read.failed ?? read.answered;
  }
  if (system.includes("session__write") && works.some((known) => asked.includes(known.words))) {
    const read = await call(server, "session__read", { path: Object.keys(files)[0] });
    if (read.failed) return read.failed;
    for (const [path, content] of Object.entries(files)) {
      const wrote = await call(server, "session__write", { path, content });
      if (wrote.failed) return wrote.failed;
    }
    return done;
  }
  if (system.includes("node__start_work")) return call(server, "node__start_work", { work }).then((outcome) => outcome.failed ?? "Started the work on it.");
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

