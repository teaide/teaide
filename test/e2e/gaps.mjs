import { chromium } from "playwright-core";
import { createInterface } from "node:readline";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { builtinOnly } from "./chrome.mjs";

// The gaps checklist of docs/research/gaps.md, probed on the demo (demo/run.sh --project taxonomy, replay provider, no
// tokens): each row prints have, partial or missing. Missing rows are reported, not failed; the run fails only when the
// demo cannot be reached or a probe breaks. TEAIDE_GAPS_URL=<address> probes a demo that is already running.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const url =
  process.env.TEAIDE_GAPS_URL ??
  (await new Promise((found) => {
    const child = start("sh", [join(root, "demo/run.sh"), "--project", "taxonomy"], { stdio: ["ignore", "pipe", "inherit"], env: process.env });
    createInterface({ input: child.stdout }).on("line", (line) => {
      if (line.startsWith("TeaIDE: ")) found(line.slice("TeaIDE: ".length));
    });
  }));
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
await page.addInitScript(() => {
  const shown = [];
  window.teaideNotified = shown;
  window.Notification = class {
    static permission = "granted";
    static requestPermission = async () => "granted";
    constructor(title) {
      shown.push(title);
    }
    close() {}
  };
  window.teaideHide = (hidden) => {
    Object.defineProperty(document, "visibilityState", { configurable: true, get: () => (hidden ? "hidden" : "visible") });
    document.hasFocus = () => !hidden;
    document.dispatchEvent(new Event("visibilitychange"));
  };
});
await page.goto(builtinOnly(url));
await page.waitForFunction(() => document.querySelectorAll("cds-side-nav-link").length >= 3, null, { timeout: 60000 });
const settled = (fn, arg, timeout) => page.waitForFunction(fn, arg, { timeout }).then(() => "settled", () => "timed out");
const mod = process.platform === "darwin" ? "Meta" : "Control";

const catalog = await page.evaluate(async () => {
  const token = new URL(location.href).searchParams.get("token");
  const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
  await new Promise((opened) => (socket.onopen = opened));
  const value = new Promise((answered) => {
    socket.onmessage = (message) => {
      const frame = JSON.parse(message.data);
      if (frame.reply?.kind === "source.changed" && frame.reply.payload.source === "integrations") answered(frame.reply.payload.value);
    };
  });
  socket.send(JSON.stringify({ kind: "source.watch", payload: { sources: ["integrations"] } }));
  const integrations = await value;
  socket.close();
  return integrations;
});

await page.mouse.click(1200, 600);
await page.keyboard.press(`${mod}+Shift+P`);
await settled(() => document.querySelectorAll("#finder [role=option]").length > 20, null, 10000);
const commands = await page.evaluate(() => [...document.querySelectorAll("#finder [role=option]")].map((option) => option.innerText.replace(/\s+/g, " ").trim()));
await page.keyboard.press("Escape");

await page.locator("#command-line input").fill("call agents.usage");
await page.locator("#command-line input").press("Enter");
const called = await settled(() => /Pin as widget/.test(document.querySelector("#pin[open]")?.innerText ?? ""), null, 30000);
for (let attempt = 0; attempt < 5 && (await page.locator("#pin[open]").count()) > 0; attempt++) {
  await page.locator("#pin[open] cds-modal-footer-button", { hasText: /^\s*Close\s*$/ }).click();
  await settled(() => !document.querySelector("#pin[open]"), null, 3000);
}

const agentNodes = () => page.evaluate(() => document.querySelectorAll(".node.agent").length);
const before = await agentNodes();
await page.evaluate(() => window.teaideHide(true));
await page.locator("#command-line input").fill("Fix the posts API crash after the Prisma migration");
await page.locator("#command-line input").press("Enter");
if ((await settled((count) => document.querySelectorAll(".node.agent").length >= count + 4, before, 60000)) === "timed out")
  throw new Error("the recorded goal did not spawn its planner and three agents, so the agent rows cannot be probed");
const spawned = (await agentNodes()) - before;
const planned = await page.evaluate(() => [...document.querySelectorAll(".node.agent")].some((node) => /Plan the goal/.test(node.innerText)));
const branched = await page.evaluate(() => [...document.querySelectorAll(".node.goal")].some((node) => /teaide\/g\d+/.test(node.innerText)));
await settled(() => Number(document.querySelector("#queue-action cds-badge-indicator")?.getAttribute("count") ?? "0") >= 3, null, 60000);
const badge = await page.evaluate(() => Number(document.querySelector("#queue-action cds-badge-indicator")?.getAttribute("count") ?? "0"));
const notified = await page.evaluate(() => window.teaideNotified.length);
await page.evaluate(() => window.teaideHide(false));
await page.click("#queue-action");
await page.waitForSelector("#queue");
const cards = new Map();
for (let turn = 0; turn < 6; turn++) {
  await page.waitForTimeout(1200);
  const card = await page.evaluate(() => {
    const modal = document.querySelector("#queue");
    const heading = modal?.querySelector("cds-modal-heading")?.innerText ?? "";
    const accepts = [...(modal?.querySelectorAll("cds-modal-footer-button, cds-button, button") ?? [])].filter((button) => /^\s*(Accept|Keep)\b/.test(button.innerText)).length;
    const hunks = modal?.querySelectorAll("x-diff").length ?? 0;
    const kind = modal?.querySelector("x-diff") ? "diff" : /^Allow /.test(heading) ? "consent" : modal?.querySelector("cds-modal-body cds-button") ? "question" : "other";
    return { kind, heading, accepts, hunks };
  });
  cards.set(card.kind, card);
  await page.evaluate(() => document.activeElement?.blur());
  await page.keyboard.press("j");
}
await page.keyboard.press("Escape");

await page.evaluate(() => [...document.querySelectorAll("cds-side-nav-link")].find((link) => link.innerText.trim() === "Code")?.click());
await page.keyboard.press(`${mod}+p`);
await page.locator("#file-search input").fill("app/api/posts/route.ts");
await settled(() => /route\.ts/.test(document.querySelector("#finder [role=option]")?.innerText ?? ""), null, 10000);
await page.locator("#file-search input").press("Enter");
if ((await settled(() => /export async function GET/.test(document.querySelector("x-editor .cm-content")?.textContent ?? ""), null, 20000)) === "timed out")
  throw new Error("app/api/posts/route.ts did not open in Code, so the editor rows cannot be probed");
await page.locator("x-editor .cm-content").first().click();
await page.keyboard.press(`${mod}+ArrowDown`);
await page.keyboard.type("\nconst posts = ");
await page.waitForTimeout(3000);
const ghosts = await page.evaluate(() => [...document.querySelectorAll("x-editor *")].filter((element) => /ghost|inline-?suggest|prediction/i.test(element.className?.baseVal ?? element.className ?? "")).length);
for (let undo = 0; undo < 4; undo++) await page.keyboard.press(`${mod}+z`);
await page.keyboard.press(`${mod}+a`);
await page.keyboard.press(`${mod}+k`);
await page.waitForTimeout(1500);
const asked = await page.evaluate(() => {
  const active = document.activeElement;
  const typing = active && /INPUT|TEXTAREA/.test(active.tagName) && !active.closest(".cm-content") ? "a field" : null;
  return document.querySelector("#finder") ? "the palette" : document.querySelector("cds-modal[open]") ? "a modal" : typing;
});
await page.keyboard.press("Escape");
await browser.close();

const tools = new Map(catalog.flatMap((entry) => (entry.tools ?? []).map((tool) => [`${entry.name}.${tool.name}`, { entry, tool }])));
const tool = (name) => ({ name: `tool ${name}`, found: () => (tools.has(name) ? `${name} is in the catalog` : null) });
const argument = (name, field) => ({
  name: `${name} {${field}}`,
  found: () => (tools.get(name)?.tool.form?.some((input) => input.name === field) ? `${name} takes ${field}` : null),
});
const listed = (...names) => ({
  name: `catalog entry ${names.join(" or ")}`,
  found: () => {
    const entry = catalog.find((candidate) => names.includes(candidate.name));
    return entry ? `${entry.name} is in the catalog (${entry.mode})` : null;
  },
});
const switched = (...names) => ({
  name: `${names.join(" or ")} switched on`,
  found: () => {
    const entry = catalog.find((candidate) => names.includes(candidate.name) && candidate.mode !== "off");
    return entry ? `${entry.name} is ${entry.mode}` : null;
  },
});
const command = (pattern) => ({ name: `palette command ${pattern}`, found: () => commands.find((label) => pattern.test(label)) ?? null });
const seen = (name, observed) => ({ name, found: () => observed() });

const rows = [
  { id: "A1", feature: "An agent that edits, runs commands and searches", have: [seen("a goal spawns agents", () => (spawned >= 2 ? `${spawned} agents spawned` : null))] },
  { id: "A2", feature: "Ask mode: read-only questions", have: [tool("agents.ask")] },
  { id: "A3", feature: "Plan mode: an editable plan before agents start", have: [tool("agents.plan")], partial: [seen("a planner node", () => (planned ? "the planner splits the goal on its own" : null))] },
  { id: "A5", feature: "Debug mode", have: [argument("agents.start_goal", "profile"), tool("debug.debug_launch")] },
  { id: "A6", feature: "Agent profiles, custom modes and subagents", have: [tool("agents.profiles")], partial: [tool("agents.start_goal")] },
  { id: "A8", feature: "Rerun a goal on an interval", have: [tool("agents.schedule_goal")] },
  { id: "A9", feature: "Steer a running agent; agent-to-agent messages", have: [tool("agents.tell")] },
  { id: "A11", feature: "Search past goals", have: [tool("agents.search")], partial: [tool("agents.timeline")] },
  { id: "A12", feature: "The agent asks the person mid-task", have: [seen("a question card", () => cards.get("question")?.heading ?? null)] },
  { id: "A14", feature: "Checkpoints: rewind to before a step", have: [tool("agents.rewind")], partial: [seen("a goal branch", () => (branched ? "agents work on teaide/<goal>, apart from the checkout" : null))] },
  { id: "A19", feature: "Pick the model per goal", have: [argument("agents.start_goal", "model")] },
  { id: "W4", feature: "Start a goal from a branch or PR", have: [argument("agents.start_goal", "base")], partial: [tool("git.git_checkout_pull_request")] },
  { id: "W5", feature: "Best of N with a compare view", have: [argument("agents.start_goal", "attempts")] },
  { id: "W7", feature: "Archive old goals and worktrees", have: [tool("agents.archive_goal")] },
  { id: "W10", feature: "Triggers: start a goal when a tool's answer changes", have: [tool("agents.subscribe")], partial: [tool("agents.schedule_goal")] },
  { id: "W16", feature: "OS notifications when agents need you", have: [seen("a Notification", () => (notified > 0 ? `${notified} notifications` : null))], partial: [seen("the header badge", () => (badge > 0 ? `badge shows ${badge}` : null))] },
  { id: "T1", feature: "Terminal and integration calls ask consent", have: [seen("a consent card", () => cards.get("consent")?.heading ?? null)] },
  { id: "T3", feature: "Web search for agents", have: [switched("exa", "brave-search", "tavily", "perplexity", "fetch", "firecrawl")], partial: [listed("exa", "brave-search", "tavily", "perplexity", "fetch", "firecrawl")] },
  { id: "T4", feature: "A browser the agent drives", have: [tool("browser.browser_screenshot")], partial: [listed("playwright", "puppeteer")] },
  { id: "R1", feature: "Accept an agent's diff per hunk", have: [seen("per-hunk accept", () => ((cards.get("diff")?.accepts ?? 0) > 1 ? `${cards.get("diff").accepts} accept buttons` : null))], partial: [seen("a diff card", () => (cards.get("diff") ? `"${cards.get("diff").heading}" is accepted whole` : null))] },
  { id: "R3", feature: "An agent reviews diffs", have: [tool("agents.review")] },
  { id: "R4", feature: "An agent reviews pull requests", have: [argument("agents.review", "pull_request")] },
  { id: "E1", feature: "Tab: AI completion as ghost text", have: [seen("ghost text while typing", () => (ghosts > 0 ? `${ghosts} ghost elements` : null))] },
  { id: "E6", feature: "⌘K sends the selection to agents", have: [seen("⌘K opens a prompt", () => asked)] },
  { id: "X1", feature: "@-mention files and context in a goal", have: [argument("agents.start_goal", "context")] },
  { id: "X6", feature: "Semantic codebase search", have: [tool("index.search")] },
  { id: "X8", feature: "Project rules and AGENTS.md for agents", have: [tool("agents.rules")] },
  { id: "K2", feature: "Custom commands (saved goals)", have: [tool("agents.commands")], partial: [seen("call in the command line", () => (called === "settled" ? "call agents.usage shows its result" : null))] },
  { id: "M5", feature: "Usage visible in the IDE", have: [tool("agents.usage")] },
  { id: "L10", feature: "Rebindable shortcuts", have: [command(/keyboard shortcuts/i)], partial: [command(/⌘|⇧|F\d/)] },
  { id: "I1", feature: "Start agents from Slack, Linear and others", have: [tool("agents.subscribe"), tool("slack.slack_get_channel_history")], partial: [tool("slack.slack_get_channel_history")] },
];

const judged = rows.map((row) => {
  const held = row.have.map((probe) => probe.found());
  const partly = (row.partial ?? []).map((probe) => probe.found()).filter((evidence) => evidence !== null);
  return held.every((evidence) => evidence !== null)
    ? { ...row, status: "have", evidence: held.join("; ") }
    : partly.length > 0
      ? { ...row, status: "partial", evidence: partly.join("; ") }
      : { ...row, status: "missing", evidence: `no ${row.have.map((probe) => probe.name).join(", ")}` };
});
for (const row of judged) console.log(`${row.status.padEnd(8)} ${row.id.padEnd(4)} ${row.feature} — ${row.evidence}`);
const tally = ["have", "partial", "missing"].map((status) => `${judged.filter((row) => row.status === status).length} ${status}`);
console.log(`${judged.length} rows: ${tally.join(", ")}`);
process.exit(0);
