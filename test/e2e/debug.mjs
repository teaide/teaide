import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop, widgetSource } from "./harness.mjs";
import { builtinOnly } from "./chrome.mjs";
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
writeFileSync(join(project, "widgets/Debugger.elm"), widgetSource(root, "29-Debugger.elm"));
const spawned = () =>
  execFileSync("ps", ["-axo", "pid=,command="])
    .toString()
    .split("\n")
    .filter((line) => line.includes(project) || line.includes("dapDebugServer"));
const before = new Set(spawned().map((line) => line.trim().split(" ")[0]));
const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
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
await page.goto(builtinOnly(url));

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
    return /paused on breakpoint at app\.js:3/.test(text) && /app\.js:3/.test(text) && /return total;/.test(text) && /Open in Code/.test(text) && /total = 1/.test(text) && /\badd\b/.test(text);
  }, 30000),
  (await screen()).slice(0, 1500),
);
await page.locator("#screen cds-text-input[placeholder='Add an expression to watch'] input").fill("total * 10");
await page.locator("#screen cds-text-input[placeholder='Add an expression to watch'] input").press("Enter");
check("a watch expression is evaluated at the pause", await until(async () => /total \* 10\s+10\b/.test(await screen()), 15000), (await screen()).slice(0, 1500));
if (shots) await page.screenshot({ path: join(shots, "debug-paused.png") });

const editor = '#code .code-editor[data-path="app.js"]';
const view = (selector) => `document.querySelector('${selector} .cm-content')?.cmTile.root.view`;
const gutterAt = (line) =>
  page.evaluate(
    ({ selector, line }) => {
      const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
      const box = view.coordsAtPos(view.state.doc.line(line).from);
      const gutter = document.querySelector(`${selector} .cm-teaide-breakpoints`).getBoundingClientRect();
      return { x: gutter.left + gutter.width / 2, y: (box.top + box.bottom) / 2 };
    },
    { selector: editor, line },
  );
const dots = () => page.evaluate((selector) => [...document.querySelectorAll(`${selector} .cm-teaide-breakpoint`)].map((dot) => Number(dot.dataset.line)).sort((a, b) => a - b), editor);
const stoppedLine = () =>
  page.evaluate((selector) => {
    const line = document.querySelector(`${selector} .cm-line.cm-teaide-stopped`);
    return line ? line.textContent : null;
  }, editor);
await page.locator("#screen cds-button", { hasText: "Open in Code" }).click();
check("Open in Code shows the paused file in the Code screen through editor.open", await settled(() => !document.querySelector("#code")?.hidden && document.querySelector("#code-tabs")?.getAttribute("value") === "app.js", null, 10000));
check("the editor highlights the paused line", await until(async () => (await stoppedLine())?.includes("return total;"), 10000), String(await stoppedLine()));
check("the gutter shows the breakpoint, bound", await until(async () => (await dots()).join() === "3" && (await page.evaluate((selector) => document.querySelector(`${selector} .cm-teaide-breakpoint-bound`) !== null, editor)), 10000), JSON.stringify(await dots()));
check("the Code screen's header offers the debugger's steps", await settled(() => !!document.querySelector("#code-step-over") && /Paused at app\.js:3/.test(document.querySelector("#code .cds--page-header")?.innerText ?? ""), null, 10000));
let hovered = "";
for (let attempt = 0; attempt < 10 && !/total = 1/.test(hovered); attempt++) {
  await page.mouse.move(5, 5);
  const at = await page.evaluate((selector) => {
    const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
    const line = view.state.doc.line(2);
    const box = view.coordsAtPos(line.from + line.text.indexOf("total") + 2);
    return { x: box.left + 1, y: (box.top + box.bottom) / 2 };
  }, editor);
  await page.mouse.move(at.x, at.y);
  await page.waitForSelector(".cm-teaide-value", { timeout: 3000 }).catch(() => {});
  hovered = await page.evaluate(() => document.querySelector(".cm-teaide-value")?.innerText ?? "");
}
check("hovering a name while paused shows its value from debug_evaluate", /total = 1/.test(hovered), JSON.stringify(hovered));
await page.mouse.move(5, 5);

const seven = await gutterAt(7);
await page.mouse.click(seven.x, seven.y);
check("a click in the gutter sets a breakpoint through debug_set_breakpoints", await until(async () => (await answer("debug_breakpoints")).breakpoints?.some((breakpoint) => breakpoint.path === "app.js" && breakpoint.line === 7), 10000));
check("the gutter shows the new breakpoint", await until(async () => (await dots()).join() === "3,7", 10000), JSON.stringify(await dots()));
await page.locator("cds-side-nav-link", { hasText: "Debug" }).click();
check("the Debugger widget lists the breakpoint set in the editor", await until(async () => /app\.js:7/.test(await screen()), 15000), (await screen()).slice(0, 800));
await page.locator("#screen .cds--structured-list-row", { hasText: "app.js:7" }).locator("cds-link", { hasText: "Remove" }).click();
check("removing it in the Debugger widget clears the editor's gutter", await until(async () => (await dots()).join() === "3", 15000), JSON.stringify(await dots()));
await page.locator("cds-side-nav-link", { hasText: "Code" }).click();
const two = await gutterAt(2);
await page.keyboard.down("Shift");
await page.mouse.click(two.x, two.y);
await page.keyboard.up("Shift");
await page.waitForSelector(".cm-teaide-condition cds-text-input", { timeout: 5000 }).catch(() => {});
await page.keyboard.type("a > 100");
await page.keyboard.press("Enter");
check(
  "Shift+click in the gutter sets a conditional breakpoint",
  await until(async () => (await answer("debug_breakpoints")).breakpoints?.some((breakpoint) => breakpoint.line === 2 && breakpoint.condition === "a > 100"), 10000),
  JSON.stringify(await answer("debug_breakpoints")),
);
check("a conditional breakpoint is drawn apart", await until(async () => page.evaluate((selector) => document.querySelector(`${selector} .cm-teaide-breakpoint-conditional`) !== null, editor), 10000));
await page.evaluate((selector) => document.querySelector(`${selector} .cm-content`).cmTile.root.view.focus(), editor);
await page.keyboard.press("F10");
const overed = await until(async () => {
  const state = await answer("debug_state");
  return state.state === "stopped" && state.reason === "step" ? state : null;
});
check("F10 in the editor steps over", !!overed && overed.line !== 3, JSON.stringify(overed));
check("the highlight follows the new line", await until(async () => (await stoppedLine()) !== null && !(await stoppedLine()).includes("return total;"), 10000), String(await stoppedLine()));
await answer("debug_set_breakpoints", { path: "app.js", lines: [3] });
await page.locator("cds-side-nav-link", { hasText: "Debug" }).click();

await header("Step over").click();
const stepped = await until(async () => {
  const state = await answer("debug_state");
  return state.state === "stopped" && state.reason === "step" && state.stop > overed.stop ? state : null;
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
stop(child);
await new Promise((r) => setTimeout(r, 4000));
const left = spawned().filter((line) => !before.has(line.trim().split(" ")[0]));
check("no adapter or debuggee outlives the core", left.length === 0, JSON.stringify(left));
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
