import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, copyFileSync, readFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start, widgetSource } from "./harness.mjs";
import * as chrome from "./chrome.mjs";

// Items 1–4 of the gaps' top list on the replay provider: project rules reach agents and are shown, OS notifications
// (permission, firing while hidden, a click opening the queue, the panel and its unread count), context from
// @-mentions, ⌘K and the terminal reaching the planner and questions, and Ask mode answering with sources and no goal.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  if (!ok) console.log(`FAIL  ${name}${detail ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-assist-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
const put = (path, text) => {
  mkdirSync(dirname(join(project, path)), { recursive: true });
  writeFileSync(join(project, path), text);
};
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
mkdirSync(join(project, "app/api/posts"), { recursive: true });
mkdirSync(join(project, "prisma"), { recursive: true });
copyFileSync(join(root, "demo/projects/taxonomy/app/api/posts/route.ts"), join(project, "app/api/posts/route.ts"));
copyFileSync(join(root, "demo/projects/taxonomy/prisma/schema.prisma"), join(project, "prisma/schema.prisma"));
copyFileSync(join(root, "demo/projects/taxonomy-mocks/files/AGENTS.md"), join(project, "AGENTS.md"));
copyFileSync(join(root, "demo/projects/taxonomy-mocks/files/app/api/AGENTS.md"), join(project, "app/api/AGENTS.md"));
put(".gitignore", "widgets/\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
put(".teaide/rules/prisma.md", readFileSync(join(root, "demo/projects/taxonomy-mocks/files/.teaide/rules/prisma.md"), "utf8"));
put(".teaide/rules/ui.md", readFileSync(join(root, "demo/projects/taxonomy-mocks/files/.teaide/rules/ui.md"), "utf8"));
put(".teaide/model.json", JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
put(".teaide/agents.json", JSON.stringify({ budget: 400000 }));
mkdirSync(join(project, "widgets"));
copyFileSync(join(root, "demo/widgets/74-Rules.elm"), join(project, "widgets/Rules.elm"));
writeFileSync(join(project, "widgets/Terminals.elm"), widgetSource(root, "72-Terminals.elm"));
const received = () =>
  existsSync(join(project, ".teaide/replay/received.jsonl"))
    ? readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").trim().split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy" },
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const context = await browser.newContext({ viewport: { width: 1600, height: 1000 } });
await context.addInitScript(() => {
  const shown = [];
  window.teaideNotified = shown;
  const state = { permission: localStorage.getItem("teaide-test-permission") ?? "default" };
  class Stub {
    constructor(title, options) {
      this.title = title;
      this.body = options?.body ?? "";
      this.tag = options?.tag ?? "";
      this.onclick = null;
      shown.push(this);
    }
    close() {}
    static get permission() {
      return state.permission;
    }
    static async requestPermission() {
      state.permission = "granted";
      localStorage.setItem("teaide-test-permission", "granted");
      return "granted";
    }
  }
  window.Notification = Stub;
  window.teaideHide = (hidden) => {
    Object.defineProperty(document, "visibilityState", { configurable: true, get: () => (hidden ? "hidden" : "visible") });
    document.hasFocus = () => !hidden;
    document.dispatchEvent(new Event("visibilitychange"));
  };
});
const page = await context.newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
await page.goto(chrome.address(url));
await chrome.drawn(page);
console.log(`workspace: ${chrome.mode}`);
await chrome.go(page, "Agents");

const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe().catch(() => null);
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(150);
  }
};
const tool = (integration, name, args) =>
  page.evaluate(
    async ({ integration, name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `assist-${Math.random().toString(16).slice(2)}`;
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused") && frame.reply.payload.call === call) answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration, tool: name, arguments: args } }));
      const answer = await reply;
      socket.close();
      return answer;
    },
    { integration, name, args },
  );
const answer = async (name, args) => {
  const reply = await tool("agents", name, args);
  return reply.kind === "tool.answered" ? reply.payload.result : { refused: reply.payload };
};
const events = () =>
  readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8")
    .trim()
    .split("\n")
    .map((line) => JSON.parse(line));
const kinds = (kind) => events().filter((event) => event.kind === kind);
const goals = () => page.evaluate(() => [...document.querySelectorAll(".node.goal")].map((n) => n.id.replace(/^g-/, "")));
const badge = (selector) => page.evaluate((s) => Number(document.querySelector(`${s} cds-badge-indicator`)?.getAttribute("count") ?? "0"), selector);
const unread = () => (chrome.packed ? page.evaluate(() => Number(document.querySelector('[data-status="bell"] .wb-status-unread')?.textContent ?? "0")) : badge("#notifications-action"));
const line = page.locator(chrome.composerSelector);
const viewer = await page.evaluate(() => localStorage.getItem("teaide-viewer"));

// 1. Rules: the tools, the widget.
const all = await answer("rules", {});
const listed = (all.rules ?? []).map((rule) => `${rule.path}:${rule.scope?.tag}`);
check(
  "agents.rules lists the root AGENTS.md, the nested one, a glob rule and an on-request rule",
  ["AGENTS.md:always", "app/api/AGENTS.md:within", ".teaide/rules/prisma.md:globs", ".teaide/rules/ui.md:on_request"].every((wanted) => listed.includes(wanted)),
  JSON.stringify(listed),
);
const route = await answer("rules", { path: "app/api/posts/route.ts" });
const why = Object.fromEntries((route.rules ?? []).map((rule) => [rule.path, rule.reason?.tag]));
check(
  "for app/api/posts/route.ts: AGENTS.md always, app/api/AGENTS.md because the file is inside, ui.md listed, the Prisma rule not",
  why["AGENTS.md"] === "always" && why["app/api/AGENTS.md"] === "inside" && why[".teaide/rules/ui.md"] === "listed" && !why[".teaide/rules/prisma.md"],
  JSON.stringify(route),
);
const order = (route.rules ?? []).map((rule) => rule.path);
check("the nested AGENTS.md comes after the root one, so it takes precedence", order.indexOf("app/api/AGENTS.md") > order.indexOf("AGENTS.md"), JSON.stringify(order));
const schema = await answer("rules", { path: "prisma/schema.prisma" });
check(
  "for prisma/schema.prisma the Prisma rule applies because its glob matches",
  (schema.rules ?? []).some((rule) => rule.path === ".teaide/rules/prisma.md" && rule.reason?.tag === "touches" && rule.reason.glob === "prisma/**"),
  JSON.stringify(schema),
);
await chrome.go(page, "Widgets");
check(
  "the Rules widget lists the project's rules",
  !!(await until(async () => /app\/api\/AGENTS\.md/.test(await page.evaluate(() => document.querySelector("#w-Rules")?.innerText ?? "")), 60000)),
  await page.evaluate(() => document.querySelector("#w-Rules")?.innerText ?? "no Rules card"),
);
await page.locator("#w-Rules cds-button", { hasText: "Check" }).click();
check(
  "the Rules widget says why each rule applies to a file",
  !!(await until(async () => /is under app\/api\//.test(await page.evaluate(() => document.querySelector("#w-Rules")?.innerText ?? "")), 20000)),
  await page.evaluate(() => document.querySelector("#w-Rules")?.innerText ?? ""),
);
await chrome.go(page, "Agents");

// 2. Notifications: permission from the header panel, never on load.
const asked = await page.evaluate(() => Notification.permission);
check("the page does not ask for notification permission on load", asked === "default", asked);
await page.click("#notifications-action");
check("the header's notification panel opens", !!(await until(() => page.evaluate(() => !!document.querySelector("#notifications-panel[expanded]")), 5000)));
await page.click("#notifications-allow");
check(
  "Turn on OS notifications asks the browser and the panel says they are on",
  !!(await until(() => page.evaluate(() => /OS notifications are on/.test(document.querySelector("#notifications-panel")?.innerText ?? "")), 5000)),
  await page.evaluate(() => document.querySelector("#notifications-panel")?.innerText ?? ""),
);
await page.click("#notifications-action");

// 3. Ask mode: a read-only answer with sources, no goal, the mode remembered per viewer.
await (await chrome.composer(page)).click();
await line.fill("Why");
await page.waitForSelector("#command-panel #command-mode");
await page.locator("#command-mode cds-content-switcher-item[value=ask]").click();
check(
  "the content switcher chooses Ask and the viewer's choice is stored",
  !!(await until(async () => (await answer("viewer", { viewer })).mode === "ask", 10000)),
  JSON.stringify(await answer("viewer", { viewer })),
);
const goalsBefore = kinds("goal.created").length;
const diffsBefore = kinds("diff.staged").length;
await line.fill("Why does GET /api/posts fail after the migration?");
await line.press("Enter");
check("the Ask panel opens", !!(await until(() => page.evaluate(() => !!document.querySelector("#ask")), 5000)));
check(
  "the answer streams in with its steps and explains the Prisma client",
  !!(await until(() => page.evaluate(() => /Prisma client/.test(document.querySelector("#ask .ask-answer")?.innerText ?? "") && document.querySelectorAll("#ask .ask-steps .ask-step").length > 0), 30000)),
  await page.evaluate(() => document.querySelector("#ask")?.innerText ?? ""),
);
const sources = await page.evaluate(() => [...document.querySelectorAll("#ask .ask-sources cds-link")].map((link) => link.innerText.trim()));
check("the answer lists file:line sources", sources.includes("app/api/posts/route.ts:23") && sources.includes("prisma/schema.prisma:82"), JSON.stringify(sources));
check("a question creates no goal and no diff", kinds("goal.created").length === goalsBefore && kinds("diff.staged").length === diffsBefore, `${kinds("goal.created").length} goals, ${kinds("diff.staged").length} diffs`);
check(
  "a question leaves the checkout and branches alone",
  repo("status", "--porcelain", "--untracked-files=no") === "" && repo("branch", "--list", "teaide/*") === "",
  repo("status", "--porcelain"),
);
check(
  "agents.questions has the answer with its sources",
  ((await answer("questions", {})).questions ?? []).some((q) => q.state === "answered" && q.sources.some((s) => s.path === "app/api/posts/route.ts" && s.line === 23)),
);
await page.locator("#ask .ask-sources cds-link", { hasText: "app/api/posts/route.ts:23" }).click();
check(
  "a source opens the file in Code",
  !!(await until(() => page.evaluate(() => !document.querySelector("#code").hidden && /export async function GET/.test(document.querySelector("#code x-editor .cm-content")?.textContent ?? "")), 20000)),
);
if (shots) await page.screenshot({ path: join(shots, "assist-code.png") });
await page.reload();
await chrome.drawn(page);
await (await chrome.composer(page)).click();
await line.fill("x");
check(
  "after a reload the command line remembers Ask for this viewer",
  !!(await until(() => page.evaluate(() => document.querySelector("#command-mode cds-content-switcher-item[value=ask]")?.hasAttribute("selected")), 10000)),
);
await page.locator("#command-mode cds-content-switcher-item[value=goal]").click();
await until(async () => (await answer("viewer", { viewer })).mode === "goal", 10000);

// 4. A goal with @-mentioned context, rules on the board, notifications while hidden.
if (chrome.packed) await chrome.go(page, "Agents");
await line.fill("Fix the posts API crash after the Prisma migration @route");
check(
  "@ offers the matching file in a Carbon list box",
  !!(await until(() => page.evaluate(() => [...document.querySelectorAll("#command-mentions [role=option]")].some((o) => /app\/api\/posts\/route\.ts/.test(o.innerText))), 10000)),
  await page.evaluate(() => document.querySelector("#command-mentions")?.innerText ?? "no list"),
);
await line.press("Enter");
check(
  "picking the file adds a context tag and takes the mention out of the text",
  !!(await until(() => page.evaluate(() => [...document.querySelectorAll("#command-panel cds-dismissible-tag")].some((t) => t.getAttribute("text") === "app/api/posts/route.ts")), 5000)) &&
    (await line.inputValue()).trim() === "Fix the posts API crash after the Prisma migration",
  await line.inputValue(),
);
await line.press("End");
await page.keyboard.type(" @Start");
check(
  "@ offers recent commits too",
  !!(await until(() => page.evaluate(() => [...document.querySelectorAll("#command-mentions [role=option][data-kind=commit]")].some((o) => /Start/.test(o.innerText))), 10000)),
  await page.evaluate(() => document.querySelector("#command-mentions")?.innerText ?? "no list"),
);
await page.evaluate(() => [...document.querySelectorAll("#command-mentions [role=option][data-kind=commit]")][0]?.dispatchEvent(new MouseEvent("mousedown", { bubbles: true, cancelable: true })));
check("the commit becomes a second tag", !!(await until(() => page.evaluate(() => document.querySelectorAll("#command-panel cds-dismissible-tag").length === 2), 5000)));
await page.evaluate(() => {
  const tag = [...document.querySelectorAll("#command-panel cds-dismissible-tag")].find((t) => /Start/.test(t.getAttribute("text")));
  tag?.shadowRoot?.querySelector("button")?.click();
});
check("a context item can be removed before submitting", !!(await until(() => page.evaluate(() => document.querySelectorAll("#command-panel cds-dismissible-tag").length === 1), 5000)));
await page.evaluate(() => window.teaideHide(true));
const before = await goals();
await line.press("Enter");
const goal = await until(async () => (await goals()).find((id) => !before.includes(id)), 15000);
check("the goal starts with its context", !!goal && kinds("goal.contexted").some((event) => event.payload.goal === goal && event.payload.items[0].source.path === "app/api/posts/route.ts"), String(goal));
check(
  "the goal tile shows its context",
  !!(await until(() => page.evaluate((id) => /app\/api\/posts\/route\.ts/.test(document.querySelector(`#g-${id} .node-context`)?.innerText ?? ""), goal), 10000)),
);
check(
  "the planner's prompt carries the context item with its provenance",
  !!(await until(async () => received().some((turn) => /^planner:/.test(turn.cue) && /<item kind="file" path="app\/api\/posts\/route\.ts"/.test(turn.system) && /export async function GET/.test(turn.system)), 20000)),
  JSON.stringify(received().map((turn) => turn.cue)),
);
check(
  "the planner's prompt carries the rules, the root AGENTS.md first",
  received().some((turn) => /^planner:/.test(turn.cue) && /<rules>/.test(turn.system) && turn.system.indexOf('<rule path="AGENTS.md">') < turn.system.indexOf('<rule path="app/api/AGENTS.md">')),
);
check(
  "the route agent's prompt carries the nested AGENTS.md, the Prisma rule not",
  !!(await until(async () => received().some((turn) => /^part: Make GET/.test(turn.cue) && /never a bare 500/.test(turn.system) && !/prisma db push/.test(turn.system)), 30000)),
  JSON.stringify(received().filter((turn) => /^part:/.test(turn.cue)).map((turn) => turn.cue)),
);
check(
  "the board shows which rules an agent was given",
  !!(await until(() => page.evaluate(() => [...document.querySelectorAll(".node.agent .node-rules")].some((n) => /app\/api\/AGENTS\.md/.test(n.innerText))), 30000)),
  JSON.stringify(await page.evaluate(() => [...document.querySelectorAll(".node.agent .node-rules")].map((n) => n.innerText))),
);
const ruled = await answer("rules", { goal });
check("agents.rules for the goal says which rules each agent got", (ruled.rules ?? []).some((rule) => rule.path === "app/api/AGENTS.md" && rule.agent), JSON.stringify(ruled).slice(0, 300));
check(
  "notifications fire while the page is hidden",
  !!(await until(() => page.evaluate(() => window.teaideNotified.length > 0), 30000)),
  JSON.stringify(await page.evaluate(() => window.teaideNotified.map((n) => n.title))),
);
const titles = () => page.evaluate(() => window.teaideNotified.map((n) => `${n.title}: ${n.body}`));
check(
  "a question becomes an OS notification with its text",
  !!(await until(async () => (await titles()).some((title) => /^An agent asks you: .*\[postId\]/.test(title)), 30000)),
  JSON.stringify(await titles()),
);
check("the header shows the unread count", (await unread()) > 0, String(await unread()));
await page.evaluate(() => window.teaideNotified.find((n) => /asks you/.test(n.title))?.onclick());
await page.evaluate(() => window.teaideHide(false));
check(
  "clicking a notification opens its item in the review queue",
  !!(await until(() => page.evaluate(() => /Should this goal cover/.test(document.querySelector("#queue")?.innerText ?? "")), 10000)),
  await page.evaluate(() => document.querySelector("#queue cds-modal-heading")?.innerText ?? "no queue"),
);
await page.keyboard.press("Escape");
const shownCount = await page.evaluate(() => window.teaideNotified.length);
await page.click("#notifications-action");
check(
  "the panel lists recent events",
  !!(await until(() => page.evaluate(() => document.querySelectorAll("#notifications-panel cds-notification").length > 0), 5000)),
);
if (shots) await page.screenshot({ path: join(shots, "assist-panel.png") });
check("opening the panel reads them: the unread count goes", !!(await until(async () => (await unread()) === 0, 10000)));
check("nothing is notified while the page is visible", (await page.evaluate(() => window.teaideNotified.length)) === shownCount);
await page.locator('#notifications-panel cds-checkbox[data-kind="diff"]').click();
check(
  "a kind can be turned off for this viewer",
  !!(await until(async () => (await answer("viewer", { viewer })).notify?.find((k) => k.kind === "diff")?.choice === "off", 10000)),
  JSON.stringify((await answer("viewer", { viewer })).notify),
);
check(
  "another viewer keeps every kind on",
  (await answer("viewer", { viewer: "someone-else" })).notify?.every((k) => k.choice === "on"),
);
check("agents.notifications is the panel's feed", ((await answer("notifications", { viewer })).notifications ?? []).some((n) => n.kind === "question" && n.target.kind === "decision"));
await page.click("#notifications-action");

// 5. ⌘K on a selection, and the Terminals action.
await page.evaluate(() => document.querySelector("#code").dispatchEvent(new CustomEvent("teaide-open-file", { detail: { path: "app/api/posts/route.ts", line: 14, column: 1 }, bubbles: true })));
await until(() => page.evaluate(() => /export async function GET/.test(document.querySelector("#code .code-editor:not([hidden]) .cm-content")?.textContent ?? "")), 20000);
await page.evaluate(() => {
  const content = document.querySelector("#code .code-editor:not([hidden]) .cm-content");
  const view = content.cmTile.root.view;
  const doc = view.state.doc;
  view.dispatch({ selection: { anchor: doc.line(14).from, head: doc.line(39).to } });
  view.focus();
});
const mod = process.platform === "darwin" ? "Meta" : "Control";
await page.keyboard.press(`${mod}+k`);
check(
  "⌘K on a selection opens a small prompt with the selection as a context item",
  !!(await until(() => page.evaluate(() => [...document.querySelectorAll("#selection-ask cds-dismissible-tag")].some((t) => t.getAttribute("text") === "app/api/posts/route.ts:14–39")), 5000)),
  await page.evaluate(() => document.querySelector("#selection-ask")?.innerText ?? "no prompt"),
);
if (shots) await page.screenshot({ path: join(shots, "assist-cmdk.png") });
await page.locator("#selection-prompt input").fill("Why does GET /api/posts fail on this handler?");
await page.locator("#selection-ask cds-modal-footer-button", { hasText: "Ask agents about the selection" }).click();
check(
  "asking about the selection answers in the Ask panel",
  !!(await until(() => page.evaluate(() => /Prisma client/.test(document.querySelector("#ask .ask-answer")?.innerText ?? "")), 30000)),
);
check(
  "the question's prompt carries the selection with its lines",
  received().some((turn) => /^question: Why does GET \/api\/posts fail on this handler/.test(turn.cue) && /<item kind="selection" path="app\/api\/posts\/route\.ts" first="14" last="39"/.test(turn.system)),
);
await page.keyboard.press("Escape");
await chrome.go(page, "Terminal");
await until(() => page.evaluate(() => !!document.querySelector("#screen x-terminal .w-terminal-pane:not([hidden]) .xterm-screen")), 20000);
await until(async () => ((await tool("terminal", "pty_list", {})).payload.result?.sessions ?? []).length > 0, 20000);
await page.locator("#screen x-terminal .w-terminal-pane:not([hidden]) .xterm-screen").click();
await page.keyboard.type("echo teaide-output-marker");
await page.keyboard.press("Enter");
await until(() => page.evaluate(() => [...document.querySelectorAll("#screen x-terminal .xterm-rows > div")].some((row) => row.textContent.trim() === "teaide-output-marker")), 10000);
await page.locator("#screen x-terminal cds-button[data-command=ask]").click();
check(
  "the Terminals action opens the same prompt with the terminal's output",
  !!(await until(() => page.evaluate(() => [...document.querySelectorAll("#selection-ask cds-dismissible-tag")].some((t) => /^Output of terminal /.test(t.getAttribute("text")))), 5000)),
  await page.evaluate(() => document.querySelector("#selection-ask")?.innerText ?? "no prompt"),
);
await page.locator("#selection-prompt input").fill("Why does GET /api/posts fail after this output?");
await page.locator("#selection-prompt input").press("Enter");
check(
  "the terminal output reaches the question's prompt",
  !!(await until(async () => received().some((turn) => /after this output/.test(turn.cue) && /<item kind="output"/.test(turn.system) && /teaide-output-marker/.test(turn.system)), 30000)),
);
await page.keyboard.press("Escape");

// Typed errors: a context item outside the project is refused with its code.
const outside = await tool("agents", "start_goal", { text: "Fix it", context: [{ kind: "file", path: "../etc/passwd" }] });
check("a context path outside the project is refused with a typed error", outside.kind === "tool.refused" && /context_unresolved/.test(outside.payload.problem.report) && /path_outside/.test(outside.payload.problem.report), JSON.stringify(outside));
const writing = await tool("agents", "ask", { question: "x", context: [{ kind: "result", integration: "git", tool: "git_commit", arguments: {} }] });
check("a changing tool is never context", writing.kind === "tool.refused" && /tool_changes/.test(writing.payload.problem.report), JSON.stringify(writing));

check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
await browser.close();
process.exit(failed.length === 0 ? 0 : 1);
