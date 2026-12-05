import { chromium } from "playwright-core";
import { createInterface } from "node:readline";
import { start, stop, widgetSource } from "./harness.mjs";
import { builtinOnly } from "./chrome.mjs";
import { mkdtempSync, mkdirSync, cpSync, copyFileSync, existsSync, readFileSync, writeFileSync } from "node:fs";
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

const project = mkdtempSync(join(tmpdir(), "teaide-auto-"));
cpSync(join(root, "demo/project"), project, { recursive: true });
mkdirSync(join(project, "widgets"), { recursive: true });
writeFileSync(join(project, "widgets/Integrations.elm"), widgetSource(root, "25-Integrations.elm"));
const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } });
const errors = [];
const foreign = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
page.on("request", (r) => !r.url().startsWith(new URL(url).origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
await page.goto(builtinOnly(url));
await page.locator("cds-side-nav-link", { hasText: "Widgets" }).click();

const order = (kind, payload) =>
  page.evaluate(
    async ({ kind, payload }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "info" || frame.reply.kind === "problem")) answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind, payload }));
      const answer = await reply;
      socket.close();
      return answer;
    },
    { kind, payload },
  );

// Answers a tool call through the core, as the shell's command line does.
const called = (integration, tool, args) =>
  page.evaluate(
    async ({ integration, tool, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused")) answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call: "auto-site", integration, tool, arguments: args } }));
      const answer = await reply;
      socket.close();
      return answer.kind === "tool.answered" ? answer.payload.result : null;
    },
    { integration, tool, args },
  );

const created = (reply) => (reply.kind === "info" && reply.payload.info.tag === "widget_created" ? reply.payload.info.widget : null);
const problem = (reply) => (reply.kind === "problem" ? reply.payload.problem.tag : null);

const drawn = async (widget, selector, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const card = page.locator(`#w-${widget}`);
    if ((await card.count()) > 0) {
      await card.scrollIntoViewIfNeeded().catch(() => {});
      if ((await page.locator(`#w-${widget} ${selector}`).count()) > 0) return true;
    }
    await page.waitForTimeout(400);
  }
  return false;
};
const shoot = async (widget) => shots && (await page.locator(`#w-${widget}`).screenshot({ path: join(shots, `auto-${widget}.png`) }).catch(() => {}));
const text = (widget) => page.evaluate((id) => document.getElementById(id)?.innerText ?? "", `w-${widget}`);

// Jira tools take the Atlassian site's cloudId first.
const cloudId = (await called("jira", "getAccessibleAtlassianResources", {}))?.[0]?.id;
const sprintIssues = { cloudId, jql: "sprint in openSprints() ORDER BY rank", fields: ["summary", "status", "assignee", "priority"] };
const jira = await order("widget.create", { name: null, integration: "jira", tool: "searchJiraIssuesUsingJql", arguments: sprintIssues });
const sprint = created(jira);
check("widget.create from jira.searchJiraIssuesUsingJql answers created", sprint === "JiraSearchJiraIssuesUsingJql", JSON.stringify(jira));
// The sandbox's person keeps their TeaIDE in the project's .teaide; a made widget lands in its widgets, never in the project's own widgets/
const layered = join(project, ".teaide", "widgets", `${sprint}.elm`);
check("the core wrote the widget file from the Auto template into the person's layer", existsSync(layered) && /Auto\.tool/.test(readFileSync(layered, "utf8")));
check("and not into the project's widgets/", !existsSync(join(project, "widgets", `${sprint}.elm`)));
check("the Jira issues are drawn as a table", await drawn(sprint, "cds-table-row"));
check("status-like and yes/no fields are drawn as tags (Jira's isLast)", await drawn(sprint, ".cds--tag"));
await shoot(sprint);

const datadog = await order("widget.create", { name: "ErrorRate", integration: "datadog", tool: "get_datadog_metric", arguments: { queries: ["error checkout"] } });
check("widget.create with a chosen name and arguments answers created", created(datadog) === "ErrorRate", JSON.stringify(datadog));
check(
  "datadog.get_datadog_metric points are drawn as a line chart",
  (await drawn("ErrorRate", "x-chart svg")) &&
    (await page.evaluate(() => document.querySelector("#w-ErrorRate x-chart")?.plot?.chart)) === "LineChart",
);
await shoot("ErrorRate");

const field = page.locator("#w-ErrorRate cds-text-input input").first();
await field.fill("sbp latency p95");
await field.press("Enter");
check(
  "an argument changed in the widget's form re-queries the tool live",
  await page
    .waitForFunction(
      () =>
        /p95:sbp\.request\.duration/.test(document.getElementById("w-ErrorRate")?.innerText ?? "") &&
        (document.querySelector("#w-ErrorRate x-chart")?.plot?.rows?.[0]?.value ?? 0) > 100,
      null,
      { timeout: 20000 },
    )
    .then(() => true, () => false),
  (await text("ErrorRate")).slice(0, 200),
);

const outline = await order("widget.create", { name: null, integration: "lsp", tool: "lsp_document_symbols", arguments: { path: "src/report.ml" } });
check("widget.create from lsp.lsp_document_symbols answers created", created(outline) === "Outline", JSON.stringify(outline));
check("the document symbols are drawn as an outline tree", await drawn("Outline", "cds-tree-view cds-tree-node", 45000), (await text("Outline")).slice(0, 200));
await shoot("Outline");

await page.locator("#command-line input").fill("widget from lsp.lsp_diagnostics path=src/report.ml");
await page.locator("#command-line input").press("Enter");
check("the command line makes a problems panel from lsp.lsp_diagnostics", await drawn("Problems", "cds-accordion-item", 45000), (await text("Problems")).slice(0, 200));
await shoot("Problems");

const agents = await order("widget.create_from_bus", { name: null, source: "agents" });
check("widget.create_from_bus answers created", created(agents) === "BusAgents", JSON.stringify(agents));
check("a Bus source is drawn as a table", await drawn("BusAgents", "cds-table-row"));

check("a taken name is refused", problem(await order("widget.create", { name: "ErrorRate", integration: "jira", tool: "searchJiraIssuesUsingJql", arguments: sprintIssues })) === "widget_exists");
check("a library name is refused", problem(await order("widget.create", { name: "Widget", integration: "jira", tool: "searchJiraIssuesUsingJql", arguments: sprintIssues })) === "widget_name_reserved");
check("a name that is not a module name is refused", problem(await order("widget.create", { name: "sprint board", integration: "jira", tool: "searchJiraIssuesUsingJql", arguments: sprintIssues })) === "widget_name_invalid");
check("an unknown integration is refused", problem(await order("widget.create", { name: null, integration: "nowhere", tool: "x", arguments: {} })) === "integration_unknown");
check("an unknown tool is refused", problem(await order("widget.create", { name: null, integration: "jira", tool: "nothing", arguments: {} })) === "tool_unknown");
check("an unknown Bus source is refused", problem(await order("widget.create_from_bus", { name: null, source: "nothing" })) === "source_unknown");

check("the integrations catalog offers Make widget per tool", await drawn("Integrations", "cds-button"));
await page.locator("#w-Integrations cds-button", { hasText: "Make widget" }).first().click();
check(
  "Make widget in the catalog writes a widget through Teaide.createWidget",
  await page.waitForFunction(() => /Widget made/.test(document.getElementById("w-Integrations")?.innerText ?? ""), null, { timeout: 20000 }).then(() => true, () => false),
  (await text("Integrations")).slice(0, 300),
);

await page.locator("#command-line input").fill(`call jira.searchJiraIssuesUsingJql cloudId=${cloudId} jql=project=KAI`);
await page.locator("#command-line input").press("Enter");
check("the shell shows a tool result it called", await page.waitForSelector("#pin .pin-result", { timeout: 15000 }).then(() => true, () => false));
if (shots) await page.screenshot({ path: join(shots, "auto-pin.png") });
await page.locator("#pin .pin-action").click();
check("Pin as widget turns the shown result into a live widget", await drawn("JiraSearchJiraIssuesUsingJql2", "cds-table-row"));
check(
  "the shell says the widget was created",
  await page.waitForFunction(() => [...document.querySelectorAll('#notices [data-toast^="notice:"]')].some((n) => /was created/.test(n.getAttribute("subtitle") ?? "")), null, { timeout: 5000 }).then(() => true, () => false),
);

check("no requests outside the core origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.length === 0, JSON.stringify(errors));
await browser.close();
stop(child);
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
