import { chromium } from "playwright-core";
import { spawn, execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, copyFileSync, writeFileSync, realpathSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  if (!ok) console.log(`FAIL  ${name}${detail ? " — " + detail : ""}`);
};

const project = realpathSync(mkdtempSync(join(tmpdir(), "teaide-debug-")));
mkdirSync(join(project, "widgets"));
writeFileSync(
  join(project, "app.js"),
  [
    "const add = (a, b) => {",
    "  const total = a + b;",
    "  return total;",
    "};",
    "let sum = 0;",
    "for (let i = 1; i <= 3; i++) {",
    "  sum = add(sum, i);",
    "}",
    'console.log("sum is", sum);',
    "",
  ].join("\n"),
);
writeFileSync(join(project, "package.json"), JSON.stringify({ name: "debug-fixture", private: true, scripts: { start: "node app.js" } }, null, 2));
copyFileSync(join(root, "demo/widgets/29-Debugger.elm"), join(project, "widgets/Debugger.elm"));
const spawned = () =>
  execFileSync("ps", ["-axo", "pid=,command="])
    .toString()
    .split("\n")
    .filter((line) => line.includes(project) || line.includes("dapDebugServer"));
const before = new Set(spawned().map((line) => line.trim().split(" ")[0]));
const child = spawn(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("exit", () => child.kill());
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 1100 } });
const errors = [];
const foreign = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
page.on("request", (r) => !r.url().startsWith(new URL(url).origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
await page.goto(url);

const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const until = async (probe, timeout = 15000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe();
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(300);
  }
};
const tool = (name, args) =>
  page.evaluate(
    async ({ name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `debug-${Math.random().toString(16).slice(2)}`;
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused") && frame.reply.payload.call === call)
            answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration: "debug", tool: name, arguments: args } }));
      const answer = await reply;
      socket.close();
      return answer;
    },
    { name, args },
  );
const answer = async (name, args = {}) => {
  const reply = await tool(name, args);
  return reply.kind === "tool.answered" ? reply.payload.result : { refused: reply.payload };
};
const refused = (reply, code) => JSON.stringify(reply?.refused ?? "").includes(code);
const value = (variables, name) => variables?.variables?.find((variable) => variable.name === name)?.value;
const screen = () =>
  page.evaluate(() => {
    const shown = document.querySelector("#screen");
    return shown ? [shown.innerText, ...[...shown.querySelectorAll("cds-tree-node")].map((node) => node.getAttribute("label"))].join("\n") : "";
  });
const widget = (name) => page.evaluate((id) => document.getElementById(id)?.innerText ?? "", `w-${name}`);
const header = (label) => page.locator("#screen .cds--page-header cds-button", { hasText: label });
const stoppedAt = async (line, timeout = 15000) =>
  until(async () => {
    const state = await answer("debug_state");
    return state.state === "stopped" && state.line === line ? state : null;
  }, timeout);

check("the Debug screen appears in the side navigation", await settled(() => [...document.querySelectorAll("cds-side-nav-link")].some((n) => /Debug/.test(n.innerText)), null, 60000));

const adapters = await answer("debug_adapters");
check(
  "debug_adapters reports js-debug for node, and every language",
  ["ready", "installable", "installing"].includes(adapters.adapters?.find((one) => one.language === "node")?.state) &&
    ["node", "python", "ocaml", "native"].every((language) => adapters.adapters.some((one) => one.language === language)),
  JSON.stringify(adapters),
);
check("debug_state is idle before any session", (await answer("debug_state")).state === "idle");
check("debug_continue without a session is refused with no_session", refused(await answer("debug_continue"), "no_session"));

await page.locator("cds-side-nav-link", { hasText: "Widgets" }).click();
await page.locator("#command-line input").fill("widget from debug.debug_state");
await page.locator("#command-line input").press("Enter");
check("the command line makes an auto widget from debug.debug_state", await until(async () => (await widget("DebugState")).includes("idle"), 45000), await widget("DebugState"));

const placed = await answer("debug_set_breakpoints", { path: "app.js", lines: [3] });
check("a breakpoint set before any session is pending", placed.breakpoints?.[0]?.state === "pending" && placed.breakpoints[0].line === 3, JSON.stringify(placed));

const launched = await until(async () => {
  const reply = await answer("debug_launch", { program: "app.js" });
  return refused(reply, "adapter_installing") ? null : reply;
}, 240000);
check("debug_launch returns a session", Number.isInteger(launched?.session), JSON.stringify(launched));
const first = await stoppedAt(3);
check("the program stops at the breakpoint", first?.reason === "breakpoint" && first.path === "app.js" && first.code === "return total;", JSON.stringify(first));
check("the call stack starts in add, called from the loop", first?.frames?.[0]?.name === "add" && first.frames[1]?.path === "app.js" && first.frames[1].line === 7, JSON.stringify(first?.frames));
check("the breakpoint is bound", (await answer("debug_breakpoints")).breakpoints?.[0]?.state === "bound");
const scopes = await answer("debug_scopes", { frame: first.frames[0].id });
check("debug_scopes lists the local scope first", /Local/.test(scopes.scopes?.[0]?.name ?? ""), JSON.stringify(scopes));
const locals = await answer("debug_variables", { reference: scopes.scopes[0].reference });
check("debug_variables reads a, b and total", value(locals, "a") === "0" && value(locals, "b") === "1" && value(locals, "total") === "1", JSON.stringify(locals));
const evaluated = await answer("debug_evaluate", { expression: "total * 10" });
check("debug_evaluate computes in the paused frame", evaluated.result === "10", JSON.stringify(evaluated));
check("an unknown session is refused with unknown_session", refused(await answer("debug_state", { session: 99 }), "unknown_session"));
check("the auto widget shows the stop and its frames", await until(async () => /stopped/.test(await widget("DebugState")) && /add/.test(await widget("DebugState")), 20000), await widget("DebugState"));
if (shots) await page.locator("#w-DebugState").screenshot({ path: join(shots, "debug-auto.png") }).catch(() => {});

await page.locator("cds-side-nav-link", { hasText: "Debug" }).click();
check(
  "the Debugger screen shows the paused line, the call stack and the locals",
  await until(async () => {
    const text = await screen();
    return /paused on breakpoint at app\.js:3/.test(text) && /→\s+3\s+return total;/.test(text) && /total = 1/.test(text) && /\badd\b/.test(text);
  }, 30000),
  (await screen()).slice(0, 1500),
);
await page.locator("#screen cds-text-input[placeholder='Add an expression to watch'] input").fill("total * 10");
await page.locator("#screen cds-text-input[placeholder='Add an expression to watch'] input").press("Enter");
check("a watch expression is evaluated at the pause", await until(async () => /total \* 10\s+10\b/.test(await screen()), 15000), (await screen()).slice(0, 1500));
if (shots) await page.screenshot({ path: join(shots, "debug-paused.png") });

await header("Step over").click();
const stepped = await until(async () => {
  const state = await answer("debug_state");
  return state.state === "stopped" && state.reason === "step" ? state : null;
});
check("Step over in the toolbar moves to the next line", !!stepped && stepped.stop > first.stop && stepped.line !== 3, JSON.stringify(stepped));

await header("Continue").click();
const second = await until(async () => {
  const state = await answer("debug_state");
  return state.state === "stopped" && state.reason === "breakpoint" && state.stop > stepped.stop ? state : null;
});
check("Continue runs to the breakpoint again", second?.line === 3, JSON.stringify(second));
check("the next pause has the next values", (await answer("debug_evaluate", { expression: "a + b" })).result === "3");
check("the watch follows the new pause", await until(async () => /total \* 10\s+30\b/.test(await screen()), 15000), (await screen()).slice(0, 1500));

const restarted = await answer("debug_restart");
check("debug_restart starts the program again under the same session", restarted.session === launched.session, JSON.stringify(restarted));
const again = await stoppedAt(3);
check("the restarted program stops at the breakpoint from the start", (await answer("debug_evaluate", { expression: "a" })).result === "0", JSON.stringify(again));

check("clearing the breakpoints answers an empty list", (await answer("debug_set_breakpoints", { path: "app.js", lines: [] })).breakpoints?.length === 0);
const ended = await until(async () => {
  const state = await answer("debug_continue");
  return state.state === "ended" ? state : (await answer("debug_state")).state === "ended" ? state : null;
});
check("continue runs the program to its end", !!ended, JSON.stringify(ended));
const output = await answer("debug_output");
check("debug_output has what the program printed", output.lines?.some((line) => line.category === "stdout" && line.text === "sum is 6"), JSON.stringify(output));
check("continuing an ended program is refused with not_stopped", refused(await answer("debug_continue"), "not_stopped"));
check(
  "the Debugger screen shows the end and the console output",
  await until(async () => {
    const text = await screen();
    return /ended/.test(text) && /sum is 6/.test(text);
  }, 20000),
  (await screen()).slice(0, 1500),
);
if (shots) await page.screenshot({ path: join(shots, "debug-ended.png") });

check("no requests outside the core origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.length === 0, JSON.stringify(errors));
await browser.close();
child.kill();
await new Promise((r) => setTimeout(r, 4000));
const left = spawned().filter((line) => !before.has(line.trim().split(" ")[0]));
check("no adapter or debuggee outlives the core", left.length === 0, JSON.stringify(left));
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
