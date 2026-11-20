import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readdirSync, copyFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start, stop } from "./harness.mjs";

// Native integrations: each product's widgets on the taxonomy demo world, one block per integration, and for each a
// changing call on the same integration switched to live, which must wait on the consent card.
// `node integrations-native.mjs [build] [shots] [--only jira,slack]` runs every block, or the named ones.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const positional = process.argv.slice(2).filter((a, i, all) => !a.startsWith("--") && all[i - 1] !== "--only");
const build = resolve(positional[0] ?? join(root, "_build/default"));
const shots = positional[1];
const only = (() => {
  const at = process.argv.indexOf("--only");
  return at > 0 ? process.argv[at + 1].split(",") : null;
})();
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  if (!ok) console.log(`FAIL  ${name}${detail ? " — " + String(detail).slice(0, 400) : ""}`);
};

// Every demo widget is built into the scratch project, so blocks also see the cross-product widgets.
const project = mkdtempSync(join(tmpdir(), "teaide-native-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
mkdirSync(join(project, "app/api/posts"), { recursive: true });
copyFileSync(join(root, "demo/projects/taxonomy/app/api/posts/route.ts"), join(project, "app/api/posts/route.ts"));
writeFileSync(join(project, ".gitignore"), "widgets/\n.teaide/\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, "widgets"));
const strip = (file) => file.replace(/\.elm$/, "").replace(/^\d+-/, "");
for (const file of readdirSync(join(root, "demo/widgets")).filter((f) => f.endsWith(".elm")))
  copyFileSync(join(root, "demo/widgets", file), join(project, "widgets", `${strip(file)}.elm`));

// Live means the integration's live side, which here is the same demo server over stdio: the core treats it as a
// real service, so its changing calls need the person's consent.
const mcp = join(build, "integrations/teaide_mcp.exe");
const catalog = JSON.parse(execFileSync(mcp, ["catalog"], { encoding: "utf8" }));
for (const entry of catalog.integrations)
  if (entry.use === "demo" && entry.demo?.command === "teaide-mcp") entry.live = { transport: "stdio", command: mcp, args: entry.demo.args };
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".teaide/integrations.json"), JSON.stringify(catalog, null, 2));
writeFileSync(
  join(project, "widgets/Modes.elm"),
  `module Modes exposing (main)

import Integration
import Live
import Widget


type Msg
    = Use String
    | Done (Result String ())


main : Live.Program String Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( "", Cmd.none )
        , update = update
        , view = \\said -> Widget.panel "Modes" [ Widget.field "integration live|demo" Use, Widget.text said ]
        , subscriptions = \\_ -> Sub.none
        }


update : Msg -> String -> ( String, Cmd Msg )
update msg _ =
    case msg of
        Use line ->
            case String.words line of
                [ name, "live" ] ->
                    ( "switching", Live.attempt Done (Integration.set name Integration.Live) )

                [ name, _ ] ->
                    ( "switching", Live.attempt Done (Integration.set name Integration.Demo) )

                _ ->
                    ( "?", Cmd.none )

        Done (Ok ()) ->
            ( "switched", Cmd.none )

        Done (Err error) ->
            ( error, Cmd.none )
`,
);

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
const page = await browser.newPage({ viewport: { width: 1600, height: 1000 } });
const errors = [];
const foreign = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("request", (r) => !r.url().startsWith(new URL(url).origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
await page.goto(url);

// Helpers shared by the blocks.
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe().catch(() => null);
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(200);
  }
};
// A widget's card on the Widgets place, or its page when it is a screen.
const widget = (name) => page.locator(`#w-${name}`);
const text = (name) => page.evaluate((id) => document.getElementById(id)?.innerText ?? "", `w-${name}`);
const shows = (name, pattern, timeout = 30000) => until(async () => (pattern.test(await text(name)) ? true : null), timeout);
// Opens a screen widget from the side nav; its page is drawn in #screen.
const screen = async (title) => {
  await page.locator("cds-side-nav-link", { hasText: new RegExp(`^\\s*${title}\\s*$`) }).first().click();
  await page.waitForSelector("#screen", { timeout: 10000 });
};
const screenText = () => page.evaluate(() => document.getElementById("screen")?.innerText ?? "");
const screenShows = (pattern, timeout = 30000) => until(async () => (pattern.test(await screenText()) ? true : null), timeout);
const cards = async () => {
  await page.locator("cds-side-nav-link", { hasText: "Widgets" }).first().click();
};
const reveal = async (name) => {
  await until(async () => ((await widget(name).count()) > 0 ? true : null), 60000);
  await widget(name).scrollIntoViewIfNeeded().catch(() => {});
};
const shoot = async (name) => shots && (await widget(name).screenshot({ path: join(shots, `native-${name}.png`) }).catch(() => {}));
const tool = (integration, name, args) =>
  page.evaluate(
    async ({ integration, name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `native-${Math.random().toString(16).slice(2)}`;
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
const result = async (integration, name, args) => {
  const answer = await tool(integration, name, args);
  return answer.kind === "tool.answered" ? answer.payload.result : null;
};
// Switches an integration between demo and live through the hosted Integration module, and waits until a reading
// tool of it answers again.
const use = async (integration, mode, reading, args = {}) => {
  await cards();
  await reveal("Modes");
  const field = page.locator("#w-Modes cds-text-input input, #w-Modes input").first();
  await field.fill(`${integration} ${mode}`);
  await field.press("Enter");
  await shows("Modes", /switched/, 20000);
  return until(async () => ((await result(integration, reading, args)) ? true : null), 20000);
};
const queueHeading = () => page.evaluate(() => document.querySelector("#queue cds-modal-heading")?.innerText ?? "");
const footer = (label) => page.locator("#queue cds-modal-footer-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
// Waits for the consent card of integration.tool, checks its parts, and answers it.
const consent = async (integration, name, answer = "Deny") => {
  const asked = await until(async () => {
    if (!(await page.locator("#queue").count())) await page.click("#queue-action").catch(() => {});
    return new RegExp(`^Allow ${integration}\\.${name}\\?`).test(await queueHeading()) ? true : null;
  }, 20000);
  check(`a live ${integration}.${name} waits on the consent card`, !!asked, await queueHeading());
  if (!asked) return false;
  check(
    `the ${integration} consent card offers Allow once, Always for this widget and Deny`,
    (await footer("Allow once").count()) + (await footer("Always for this widget").count()) + (await footer("Deny").count()) === 3,
  );
  if (shots) await page.screenshot({ path: join(shots, `native-consent-${integration}.png`) });
  await footer(answer).click();
  await until(async () => (!new RegExp(`^Allow ${integration}\\.${name}\\?`).test(await queueHeading()) ? true : null), 8000);
  await page.keyboard.press("Escape");
  return true;
};
const blocks = [];
const block = (name, run) => blocks.push({ name, run });

// ── Jira
// ── end Jira

// ── Linear
// ── end Linear

// ── Slack
// ── end Slack

// ── Sentry
block("sentry", async () => {
  const button = (name, label) => widget(name).locator("cds-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const tab = (scope, label) => scope.locator("cds-tab", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const status = async (id) => (await result("sentry", "get_issue_details", { organizationSlug: "taxonomy", issueId: id }))?.issue?.status;
  await cards();

  await reveal("SentryIssues");
  check("SentryIssues lists the unresolved issues", !!(await shows("SentryIssues", /TAXONOMY-4F[\s\S]*TAXONOMY-3K/)), await text("SentryIssues"));
  check("SentryIssues counts events and users", /1240[\s\S]*386/.test(await text("SentryIssues")));
  check("SentryIssues charts the events per hour", (await widget("SentryIssues").locator("x-chart").count()) > 0);
  await widget("SentryIssues").locator("cds-search input").first().fill("prisma");
  check("searching the stream narrows it", !!(await until(async () => {
    const shown = await text("SentryIssues");
    return /TAXONOMY-4F/.test(shown) && !/TAXONOMY-3K/.test(shown) ? true : null;
  })));
  await widget("SentryIssues").locator("cds-search input").first().fill("");
  await shoot("SentryIssues");

  await reveal("SentryIssue");
  check("SentryIssue shows the most frequent error", !!(await shows("SentryIssue", /TAXONOMY-4F[\s\S]*posts\.authorId/)), await text("SentryIssue"));
  check("SentryIssue shows the stack trace, the Seer cause and the suspect commit", !!(await shows("SentryIssue", /app\/api\/posts\/route\.ts:23[\s\S]*Migration 20261118083500[\s\S]*Prisma: map Post\.authorId/)), await text("SentryIssue"));
  check("SentryIssue links the Jira ticket", /TAX-131/.test(await text("SentryIssue")));
  await tab(widget("SentryIssue"), "Events").click();
  check("SentryIssue lists the events with their release", !!(await shows("SentryIssue", /taxonomy@1\.3\.2[\s\S]*production/)));
  await tab(widget("SentryIssue"), "Tags").click();
  check("SentryIssue shows the tag distribution", !!(await shows("SentryIssue", /Chrome 131 · 52%/)), await text("SentryIssue"));
  await tab(widget("SentryIssue"), "Activity").click();
  check("SentryIssue shows the activity", !!(await shows("SentryIssue", /Paged by PagerDuty Q3TAX8P1/)));
  const area = widget("SentryIssue").locator("cds-textarea textarea, cds-textarea").first();
  await area.click();
  await page.keyboard.type("Rollback of the migration is not needed; waiting for the redeploy.");
  await page.keyboard.press("Meta+Enter");
  check("a comment lands in the activity", !!(await shows("SentryIssue", /You commented[\s\S]*waiting for the redeploy/)), await text("SentryIssue"));
  await shoot("SentryIssue");
  await tab(widget("SentryIssue"), "Details").click();
  const frame = widget("SentryIssue").locator("cds-link", { hasText: "app/api/posts/route.ts:23" }).first();
  await frame.click();
  check(
    "a stack frame opens its file in Code",
    !!(await until(async () => ((await page.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value"))) === "app/api/posts/route.ts" ? true : null), 15000)),
  );
  await cards();

  await reveal("SentryReleases");
  check("SentryReleases lists the releases", !!(await shows("SentryReleases", /taxonomy@1\.4\.0-rc2[\s\S]*taxonomy@1\.3\.2/)), await text("SentryReleases"));
  await widget("SentryReleases").locator("cds-link", { hasText: "taxonomy@1.3.2" }).first().click();
  check("a release shows its issues", !!(await shows("SentryReleases", /taxonomy@1\.3\.2[\s\S]*TAXONOMY-4F/)), await text("SentryReleases"));
  await tab(widget("SentryReleases"), "Commits").click();
  check("a release shows its commits", !!(await shows("SentryReleases", /keep \?from= on the login redirect/)));
  await shoot("SentryReleases");

  await until(async () => ((await page.locator("cds-side-nav-link", { hasText: /^\s*Sentry\s*$/ }).count()) > 0 ? true : null), 120000);
  await screen("Sentry");
  check("the Sentry screen lists the issues", !!(await screenShows(/TAXONOMY-2X[\s\S]*TAXONOMY-4F/)), await screenText());
  await page.locator("#screen cds-link", { hasText: /^\s*TAXONOMY-4G\s*$/ }).first().click();
  check("an issue opens from the stream with a breadcrumb", !!(await screenShows(/Issues[\s\S]*TAXONOMY-4G[\s\S]*verifyCurrentUserHasAccessToPost/)), await screenText());
  await page.locator("#screen cds-button", { hasText: /^\s*Resolve\s*$/ }).first().click();
  check("Resolve resolves the issue", !!(await until(async () => ((await status("TAXONOMY-4G")) === "resolved" ? true : null))));
  check("the page redraws as resolved", !!(await screenShows(/Resolved/)));
  if (shots) await page.screenshot({ path: join(shots, "native-SentryApp.png") });
  await page.locator("#screen cds-button", { hasText: /^\s*Reopen\s*$/ }).first().click();
  check("Reopen reopens it", !!(await until(async () => ((await status("TAXONOMY-4G")) === "unresolved" ? true : null))));
  await page.locator("#screen cds-breadcrumb-link", { hasText: /^\s*Issues\s*$/ }).first().click();
  check("the breadcrumb leads back to the stream", !!(await screenShows(/Events per hour/)));
  await tab(page.locator("#screen"), "Releases").click();
  check("the Releases tab embeds the releases", !!(await screenShows(/taxonomy@1\.4\.0-rc2/)));

  // Switching to live rebuilds every widget with a fresh model: a filter typed before the switch is gone once SentryIssues is rebuilt.
  await cards();
  await reveal("SentryIssues");
  await widget("SentryIssues").locator("cds-search input").first().fill("prisma");
  await until(async () => (!/TAXONOMY-3K/.test(await text("SentryIssues")) ? true : null));
  check("the live Sentry answers", !!((await use("sentry", "live", "find_organizations", {})) || (await until(async () => ((await result("sentry", "find_organizations", {})) ? true : null), 120000))));
  await reveal("SentryIssues");
  check("SentryIssues is rebuilt on the live Sentry", !!(await shows("SentryIssues", /TAXONOMY-3K/, 120000)));
  await button("SentryIssues", "Resolve").click();
  await consent("sentry", "update_issue", "Deny");
  check("a refused live change shows as an error", !!(await shows("SentryIssues", /was refused/)), await text("SentryIssues"));
  check("the refused change did not resolve anything", (await status("TAXONOMY-2X")) === "unresolved");
  check("Sentry back on the demo", !!((await use("sentry", "demo", "find_organizations", {})) || (await until(async () => ((await result("sentry", "find_organizations", {})) ? true : null), 120000))));
});
// ── end Sentry

// ── Notion
// ── end Notion

// ── Confluence
// ── end Confluence

// ── Vercel
// ── end Vercel

// ── Datadog
block("datadog", async () => {
  const button = (scope, label) => scope.locator("cds-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const tab = (scope, label) => scope.locator("cds-tab", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const big = (scope, label, value) => until(async () => ((await scope.locator(`cds-big-number[label="${label}"][value="${value}"]`).count()) > 0 ? true : null));
  const drafts = async () => (await result("datadog", "search_datadog_monitors", { query: "draft:true" }))?.monitors ?? [];
  await cards();

  await reveal("DatadogMonitors");
  check("DatadogMonitors lists the monitors with status, priority and tags", !!(await shows("DatadogMonitors", /Alert[\s\S]*P1[\s\S]*api: 5xx on \/api\/posts > 5%[\s\S]*service:api[\s\S]*Muted[\s\S]*web: LCP/)), await text("DatadogMonitors"));
  check("DatadogMonitors counts the statuses", !!(await big(widget("DatadogMonitors"), "Alert", "3")) && !!(await big(widget("DatadogMonitors"), "Warn", "1")) && !!(await big(widget("DatadogMonitors"), "OK", "2")));
  await widget("DatadogMonitors").locator("cds-search input").first().fill("service:db");
  check("searching narrows the monitors", !!(await until(async () => (/pgbouncer/.test(await text("DatadogMonitors")) && !/api: 5xx/.test(await text("DatadogMonitors")) ? true : null))));
  await widget("DatadogMonitors").locator("cds-link", { hasText: "pgbouncer clients waiting" }).first().click();
  check("a picked monitor shows its query and message", !!(await shows("DatadogMonitors", /max\(last_5m\):max:pgbouncer\.pools\.cl_waiting[\s\S]*Clients queue for a connection/)), await text("DatadogMonitors"));
  await button(widget("DatadogMonitors"), "Clone as draft").click();
  check("Clone as draft creates a draft monitor", !!(await until(async () => ((await drafts()).some((m) => m.name === "Copy of db: pgbouncer clients waiting > 30") ? true : null))));
  check("the draft shows in the list", !!(await shows("DatadogMonitors", /Draft[\s\S]*Copy of db: pgbouncer/)), await text("DatadogMonitors"));
  await shoot("DatadogMonitors");

  await reveal("DatadogMetrics");
  check("DatadogMetrics lists the metric names and plots the first", !!(await shows("DatadogMetrics", /trace\.next\.request\.errors[\s\S]*prisma\.query\.duration[\s\S]*Last[\s\S]*27\.9 %/)), await text("DatadogMetrics"));
  await widget("DatadogMetrics").locator("cds-link", { hasText: "prisma.query.duration" }).first().click();
  check("a picked metric is plotted", !!(await shows("DatadogMetrics", /p95:prisma\.query\.duration[\s\S]*Max[\s\S]*1310 ms/)) && (await widget("DatadogMetrics").locator("x-chart").count()) > 0, await text("DatadogMetrics"));
  await shoot("DatadogMetrics");

  await reveal("DatadogLogs");
  check("DatadogLogs lists the logs, newest first", !!(await shows("DatadogLogs", /09:41:12[\s\S]*error[\s\S]*api[\s\S]*P2022[\s\S]*08:41:00[\s\S]*prisma migrate deploy/)), await text("DatadogLogs"));
  check("DatadogLogs charts the logs by service", (await widget("DatadogLogs").locator("x-chart").count()) > 0);
  await widget("DatadogLogs").locator("cds-search input").first().fill("service:deploy");
  check("searching narrows the logs", !!(await until(async () => (/STRIPE_PRO_PRICE_ID/.test(await text("DatadogLogs")) && !/Hydration mismatch/.test(await text("DatadogLogs")) ? true : null))));
  await shoot("DatadogLogs");

  await reveal("DatadogDashboard");
  check("DatadogDashboard shows the first dashboard with its widgets", !!(await shows("DatadogDashboard", /Taxonomy API: requests, errors, latency[\s\S]*Error rate on GET \/api\/posts[\s\S]*pgbouncer clients waiting/)), await text("DatadogDashboard"));
  check("its widgets are charts", !!(await until(async () => ((await widget("DatadogDashboard").locator("x-chart").count()) >= 4 ? true : null))));
  await shoot("DatadogDashboard");

  await until(async () => ((await page.locator("cds-side-nav-link", { hasText: /^\s*Datadog\s*$/ }).count()) > 0 ? true : null), 120000);
  await screen("Datadog");
  check("the Datadog screen names the alerting monitors", !!(await screenShows(/3 monitors alerting[\s\S]*api: Prisma P2022 errors/)), await screenText());
  check("the Monitors tab embeds the monitors", !!(await screenShows(/Clone as draft/)));
  await tab(page.locator("#screen"), "Logs").click();
  check("the Logs tab embeds the logs", !!(await screenShows(/Logs by service/)));
  await tab(page.locator("#screen"), "Dashboards").click();
  check("the Dashboards tab embeds a dashboard", !!(await screenShows(/Open in Datadog/)));
  if (shots) await page.screenshot({ path: join(shots, "native-DatadogApp.png") });

  await until(async () => ((await page.locator("cds-side-nav-link", { hasText: /^\s*Metrics\s*$/ }).count()) > 0 ? true : null), 120000);
  await screen("Metrics");
  check("Metrics reads Datadog series by the real tool", !!(await screenShows(/Datadog: error rate[\s\S]*trace\.next\.request\.errors/)), await screenText());
  await until(async () => ((await page.locator("cds-side-nav-link", { hasText: /^\s*Incident\s*$/ }).count()) > 0 ? true : null), 120000);
  await screen("Incident");
  check("Incident reads PagerDuty, Sentry and Datadog in the aligned shapes", !!(await screenShows(/api: 5xx on \/api\/posts[\s\S]*TAXONOMY-4F[\s\S]*app\/api\/posts\/route\.ts:23/)), await screenText());

  await cards();
  check("the live Datadog answers", !!((await use("datadog", "live", "search_datadog_monitors", {})) || (await until(async () => ((await result("datadog", "search_datadog_monitors", {})) ? true : null), 120000))));
  await reveal("DatadogMonitors");
  check("DatadogMonitors is rebuilt on the live Datadog", !!(await shows("DatadogMonitors", /api: 5xx/, 120000)));
  await button(widget("DatadogMonitors"), "Clone as draft").click();
  await consent("datadog", "create_datadog_monitor", "Deny");
  check("a refused live change shows as an error", !!(await shows("DatadogMonitors", /was refused/)), await text("DatadogMonitors"));
  check("the refused change created nothing", (await drafts()).length === 0);
  check("Datadog back on the demo", !!((await use("datadog", "demo", "search_datadog_monitors", {})) || (await until(async () => ((await result("datadog", "search_datadog_monitors", {})) ? true : null), 120000))));
});
// ── end Datadog

// ── PagerDuty
block("pagerduty", async () => {
  const button = (scope, label) => scope.locator("cds-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const tab = (scope, label) => scope.locator("cds-tab", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const incident = async (id) => await result("pagerduty", "get_incident", { incident_id: id });
  // The timeline is a Carbon progress indicator: its text lives in attributes, not in innerText.
  const timeline = (scope) => scope.evaluate((root) => [...root.querySelectorAll("cds-progress-step")].map((step) => `${step.getAttribute("label")} ${step.getAttribute("secondary-label")}`).join("\n"));
  const timelineShows = (scope, pattern) => until(async () => (pattern.test(await timeline(scope)) ? true : null));
  const pick = async (scope, label) => {
    await scope.locator("cds-dropdown").first().click();
    await scope.locator("cds-dropdown-item", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first().evaluate((item) => item.click());
  };
  await cards();

  await reveal("PagerdutyIncidents");
  check("PagerdutyIncidents lists the open incidents", !!(await shows("PagerdutyIncidents", /Q3TAX8P1[\s\S]*Q3TAX4V9/)), await text("PagerdutyIncidents"));
  check("PagerdutyIncidents leaves the resolved ones out", !/Q3TAX3W1/.test(await text("PagerdutyIncidents")));
  check("PagerdutyIncidents marks the urgency", /Triggered\s*High[\s\S]*api: 5xx/.test(await text("PagerdutyIncidents")), await text("PagerdutyIncidents"));
  await shoot("PagerdutyIncidents");

  await reveal("PagerdutyIncident");
  check("PagerdutyIncident shows the newest open high-urgency incident", !!(await shows("PagerdutyIncident", /#416[\s\S]*api: 5xx on \/api\/posts[\s\S]*Q3TAX8P1/)), await text("PagerdutyIncident"));
  check("PagerdutyIncident shows the timeline", !!(await timelineShows(widget("PagerdutyIncident"), /Triggered through the integration[\s\S]*Notified Igor/)), await timeline(widget("PagerdutyIncident")));
  check("PagerdutyIncident shows the notes", !!(await shows("PagerdutyIncident", /Migration 20261118083500/)));
  await button(widget("PagerdutyIncident"), "Acknowledge").click();
  check("Acknowledge acknowledges the incident", !!(await until(async () => ((await incident("Q3TAX8P1"))?.status === "acknowledged" ? true : null))));
  check("the page redraws as acknowledged with a timeline entry", !!(await shows("PagerdutyIncident", /Acknowledged/)) && !!(await timelineShows(widget("PagerdutyIncident"), /Acknowledged by You/)), await timeline(widget("PagerdutyIncident")));
  const area = widget("PagerdutyIncident").locator("cds-textarea").first();
  await area.click();
  await page.keyboard.type("Redeploy is running with STRIPE_PRO_PRICE_ID set.");
  await page.keyboard.press("Meta+Enter");
  check("a note lands in the notes and the timeline", !!(await shows("PagerdutyIncident", /You[\s\S]*Redeploy is running/)) && !!(await timelineShows(widget("PagerdutyIncident"), /annotate Redeploy is running/)), await timeline(widget("PagerdutyIncident")));
  await pick(widget("PagerdutyIncident"), "Misha");
  check("Reassign hands the incident over", !!(await until(async () => ((await incident("Q3TAX8P1"))?.assignments?.[0]?.assignee?.summary === "Misha" ? true : null))));
  check("the timeline shows the reassignment", !!(await timelineShows(widget("PagerdutyIncident"), /Reassigned to Misha by You/)));
  await shoot("PagerdutyIncident");

  await reveal("PagerdutyOncall");
  check("PagerdutyOncall shows who is on call by policy and level", !!(await shows("PagerdutyOncall", /Taxonomy: backend[\s\S]*Level 1[\s\S]*Igor[\s\S]*Level 2[\s\S]*Misha/)), await text("PagerdutyOncall"));
  check("PagerdutyOncall shows the rotation of the first schedule", !!(await shows("PagerdutyOncall", /Rotation[\s\S]*7 days a turn[\s\S]*Igor[\s\S]*Misha[\s\S]*You/)), await text("PagerdutyOncall"));
  await widget("PagerdutyOncall").locator("cds-link", { hasText: "Taxonomy: release QA" }).first().click();
  check("picking a schedule shows its rotation", !!(await shows("PagerdutyOncall", /3 days a turn[\s\S]*Oleg/)));
  await shoot("PagerdutyOncall");

  await reveal("PagerdutyServices");
  check("PagerdutyServices lists the services with status and open incidents", !!(await shows("PagerdutyServices", /api[\s\S]*Critical[\s\S]*TAXONOMY-4F[\s\S]*Taxonomy: backend/)), await text("PagerdutyServices"));
  check("a service without open incidents is active", /webhooks[\s\S]*Active[\s\S]*No open incidents/.test(await text("PagerdutyServices")));
  await shoot("PagerdutyServices");

  await until(async () => ((await page.locator("cds-side-nav-link", { hasText: /^\s*PagerDuty\s*$/ }).count()) > 0 ? true : null), 120000);
  await screen("PagerDuty");
  check("the PagerDuty screen lists the incidents", !!(await screenShows(/#417[\s\S]*pgbouncer[\s\S]*#414/)), await screenText());
  await page.locator("#screen cds-link", { hasText: /^\s*#414\s*$/ }).first().click();
  check("an incident opens from the list with a breadcrumb", !!(await screenShows(/Incidents[\s\S]*Q3TAX4V9[\s\S]*Production deployment failed[\s\S]*Timeline/)) && !!(await timelineShows(page.locator("#screen"), /Acknowledged by Igor/)), await screenText());
  await button(page.locator("#screen"), "Resolve").click();
  check("Resolve resolves it", !!(await until(async () => ((await incident("Q3TAX4V9"))?.status === "resolved" ? true : null))));
  check("the page redraws as resolved", !!(await screenShows(/Resolved/)) && !!(await timelineShows(page.locator("#screen"), /Resolved by You/)));
  if (shots) await page.screenshot({ path: join(shots, "native-PagerdutyApp.png") });
  await page.locator("#screen cds-breadcrumb-link", { hasText: /^\s*Incidents\s*$/ }).first().click();
  check("the breadcrumb leads back to the list without the resolved incident", !!(await until(async () => (/#417/.test(await screenText()) && !/#414/.test(await screenText()) ? true : null))));
  await tab(page.locator("#screen"), "On-call").click();
  check("the On-call tab embeds the schedules", !!(await screenShows(/Escalation policies[\s\S]*Schedules/)));
  await tab(page.locator("#screen"), "Services").click();
  check("the Services tab embeds the services", !!(await screenShows(/Stripe checkout and the billing page/)));

  await cards();
  await reveal("PagerdutyIncidents");
  await pick(widget("PagerdutyIncidents"), "Resolved");
  await shows("PagerdutyIncidents", /Q3TAX3W1/);
  check("the live PagerDuty answers", !!((await use("pagerduty", "live", "get_user_data", {})) || (await until(async () => ((await result("pagerduty", "get_user_data", {})) ? true : null), 120000))));
  await reveal("PagerdutyIncidents");
  check("PagerdutyIncidents is rebuilt on the live PagerDuty", !!(await shows("PagerdutyIncidents", /Q3TAX6S2/, 120000)));
  await button(widget("PagerdutyIncidents"), "Acknowledge").click();
  await consent("pagerduty", "manage_incidents", "Deny");
  check("a refused live change shows as an error", !!(await shows("PagerdutyIncidents", /was refused/)), await text("PagerdutyIncidents"));
  check("the refused change did not acknowledge anything", (await incident("Q3TAX5B3"))?.status === "triggered");
  check("PagerDuty back on the demo", !!((await use("pagerduty", "demo", "get_user_data", {})) || (await until(async () => ((await result("pagerduty", "get_user_data", {})) ? true : null), 120000))));
});
// ── end PagerDuty

// ── Grafana
block("grafana", async () => {
  const button = (scope, label) => scope.locator("cds-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const tab = (scope, label) => scope.locator("cds-tab", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  // A metric is a Carbon big number: its label and value are attributes.
  const big = (scope, label, value) => until(async () => ((await scope.locator(`cds-big-number[label="${label}"][value="${value}"]`).count()) > 0 ? true : null));
  const silences = async () => ((await tool("grafana", "alerting_silences_read", { operation: "list" })).payload?.result ?? []).filter((s) => s.status.state === "active");
  await cards();

  await reveal("GrafanaDashboards");
  check("GrafanaDashboards lists the dashboards with folder and tags", !!(await shows("GrafanaDashboards", /API: RED metrics[\s\S]*Taxonomy[\s\S]*sre[\s\S]*Release 1\.4: rollout/)), await text("GrafanaDashboards"));
  await widget("GrafanaDashboards").locator("cds-search input").first().fill("billing");
  check("searching narrows the dashboards", !!(await until(async () => (/Billing: Stripe/.test(await text("GrafanaDashboards")) && !/API: RED/.test(await text("GrafanaDashboards")) ? true : null))));
  await widget("GrafanaDashboards").locator("cds-link", { hasText: "Billing: Stripe checkout" }).first().click();
  check("a picked dashboard links to Grafana", !!(await until(async () => ((await widget("GrafanaDashboards").locator('a[href$="/d/tax-billing"], cds-link[href$="/d/tax-billing"]').count()) > 0 ? true : null))), await text("GrafanaDashboards"));
  await shoot("GrafanaDashboards");

  await reveal("GrafanaDashboard");
  check("GrafanaDashboard shows the starred dashboard", !!(await shows("GrafanaDashboard", /Signups and PRO subscriptions[\s\S]*Posts created per minute[\s\S]*taxonomy_posts_created_total/)), await text("GrafanaDashboard"));
  check("a stat panel shows the latest value", !!(await big(widget("GrafanaDashboard"), "PRO subscriptions", "418")));
  check("a time series panel is a chart", !!(await until(async () => ((await widget("GrafanaDashboard").locator("x-chart").count()) >= 1 ? true : null))));
  await shoot("GrafanaDashboard");

  await reveal("GrafanaAlerts");
  check("GrafanaAlerts lists the rules with their state", !!(await shows("GrafanaAlerts", /Firing[\s\S]*api 5xx > 1 req\/s[\s\S]*severity=critical[\s\S]*Pending[\s\S]*Stripe webhook lag/)), await text("GrafanaAlerts"));
  check("GrafanaAlerts counts the states", !!(await big(widget("GrafanaAlerts"), "Firing", "3")) && !!(await big(widget("GrafanaAlerts"), "Pending", "1")) && !!(await big(widget("GrafanaAlerts"), "Normal", "1")));
  await button(widget("GrafanaAlerts"), "Silence").click();
  check("Silence creates a silence for the rule", !!(await until(async () => ((await silences()).some((s) => s.matchers.some((m) => m.name === "__alert_rule_uid__" && m.value === "ar-api-5xx")) ? true : null))));
  check("the rule shows as silenced", !!(await shows("GrafanaAlerts", /Firing\s*Silenced[\s\S]*Unsilence/)), await text("GrafanaAlerts"));
  await shoot("GrafanaAlerts");
  await button(widget("GrafanaAlerts"), "Unsilence").click();
  check("Unsilence expires it", !!(await until(async () => ((await silences()).length === 0 ? true : null))));

  await reveal("GrafanaExplore");
  check("GrafanaExplore lists the metric names", !!(await shows("GrafanaExplore", /http_requests_total[\s\S]*taxonomy_posts_created_total/)), await text("GrafanaExplore"));
  await widget("GrafanaExplore").locator("cds-link", { hasText: "pgbouncer_pools_client_waiting_connections" }).first().click();
  check("a picked metric is queried and charted", !!(await shows("GrafanaExplore", /pgbouncer_pools_client_waiting_connections[\s\S]*Last[\s\S]*31[\s\S]*38/)) && (await widget("GrafanaExplore").locator("x-chart").count()) > 0, await text("GrafanaExplore"));
  const promql = widget("GrafanaExplore").locator("cds-text-input input, input").last();
  await promql.fill('sum(rate(http_requests_total{code=~"5.."}[5m]))');
  await promql.press("Enter");
  check("a typed PromQL expression is queried", !!(await shows("GrafanaExplore", /code=~"5\.\."[\s\S]*33\.9/)), await text("GrafanaExplore"));
  await shoot("GrafanaExplore");

  await until(async () => ((await page.locator("cds-side-nav-link", { hasText: /^\s*Grafana\s*$/ }).count()) > 0 ? true : null), 120000);
  await screen("Grafana");
  check("the Grafana screen browses dashboards by folder", !!(await screenShows(/Taxonomy[\s\S]*API: RED metrics[\s\S]*Infrastructure[\s\S]*Postgres and pgbouncer[\s\S]*Starred/)), await screenText());
  await page.locator("#screen cds-link", { hasText: "API: RED metrics" }).first().click();
  check("a dashboard opens with its panels and a breadcrumb", !!(await screenShows(/Dashboards[\s\S]*tax-api[\s\S]*Requests per second[\s\S]*5xx per second[\s\S]*pgbouncer clients waiting/)), await screenText());
  check("its panels are charts", !!(await until(async () => ((await page.locator("#screen x-chart").count()) >= 3 ? true : null))));
  if (shots) await page.screenshot({ path: join(shots, "native-GrafanaApp.png") });
  await page.locator("#screen cds-breadcrumb-link", { hasText: /^\s*Dashboards\s*$/ }).first().click();
  check("the breadcrumb leads back to the browser", !!(await screenShows(/Signups and PRO subscriptions/)));
  await tab(page.locator("#screen"), "Alerting").click();
  check("the Alerting tab embeds the rules", !!(await screenShows(/pgbouncer clients waiting > 30/)));
  await tab(page.locator("#screen"), "Explore").click();
  check("the Explore tab embeds Explore", !!(await screenShows(/Metrics[\s\S]*http_requests_total/)), await screenText());

  await until(async () => ((await page.locator("cds-side-nav-link", { hasText: /^\s*Metrics\s*$/ }).count()) > 0 ? true : null), 120000);
  await screen("Metrics");
  check("Metrics reads the starred Grafana dashboard's first panel", !!(await screenShows(/Grafana: Posts created per minute/)), await screenText());

  await cards();
  await reveal("GrafanaAlerts");
  const state = widget("GrafanaAlerts").locator("cds-dropdown").first();
  await state.click();
  await widget("GrafanaAlerts").locator("cds-dropdown-item", { hasText: /^\s*normal\s*$/ }).first().evaluate((item) => item.click());
  await until(async () => (!/api 5xx/.test(await text("GrafanaAlerts")) ? true : null));
  // After other blocks the core may still be rebuilding widgets from their switches, so a switch can take longer than use() waits.
  check("the live Grafana answers", !!((await use("grafana", "live", "list_datasources", {})) || (await until(async () => ((await result("grafana", "list_datasources", {})) ? true : null), 120000))));
  await reveal("GrafanaAlerts");
  check("GrafanaAlerts is rebuilt on the live Grafana", !!(await shows("GrafanaAlerts", /api 5xx/, 120000)));
  await button(widget("GrafanaAlerts"), "Silence").click();
  await consent("grafana", "alerting_silences_write", "Deny");
  check("a refused live change shows as an error", !!(await shows("GrafanaAlerts", /was refused/)), await text("GrafanaAlerts"));
  check("the refused change silenced nothing", (await silences()).length === 0);
  check("Grafana back on the demo", !!((await use("grafana", "demo", "list_datasources", {})) || (await until(async () => ((await result("grafana", "list_datasources", {})) ? true : null), 120000))));
});
// ── end Grafana

// ── Stripe
// ── end Stripe

// ── Postgres
// ── end Postgres

// ── Kubernetes
// ── end Kubernetes

// ── Docker
// ── end Docker

// ── AWS
// ── end AWS

// ── LaunchDarkly
// ── end LaunchDarkly

// ── PostHog
// ── end PostHog

// ── GitLab
// ── end GitLab

// ── Google Drive, Gmail, Calendar
// ── end Google Drive, Gmail, Calendar

// ── Figma
// ── end Figma

// ── Zoom, Discord
// ── end Zoom, Discord

// ── Cross-product
// ── end Cross-product

// ── Rest of the catalog
// ── end Rest of the catalog

for (const { name, run } of blocks) {
  if (only && !only.includes(name)) continue;
  const before = results.length;
  try {
    await run();
  } catch (error) {
    check(`${name}: the block ran to its end`, false, String(error?.stack ?? error));
  }
  const mine = results.slice(before);
  console.log(`${mine.every((r) => r.ok) ? "ok   " : "FAIL "} block ${name}: ${mine.filter((r) => r.ok).length}/${mine.length}`);
}

check("no requests outside the core origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.length === 0, JSON.stringify(errors));
await browser.close();
stop(child);
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
console.log(`${results.filter((r) => r.ok).length} of ${results.length} checks passed`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
