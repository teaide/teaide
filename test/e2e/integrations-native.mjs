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
const projectDir = project;
const blocks = [];
const block = (name, run) => blocks.push({ name, run });

// ── Jira
block("jira", async () => {
  const sites = await result("jira", "getAccessibleAtlassianResources", {});
  const cloudId = sites?.[0]?.id;
  check("Jira: getAccessibleAtlassianResources gives the site's cloudId", !!cloudId, JSON.stringify(sites));
  const issue = (key) => result("jira", "getJiraIssue", { cloudId, issueIdOrKey: key });
  const fieldOf = async (key, read) => read((await issue(key))?.fields ?? {});
  const pick = (locator, value) =>
    locator.evaluate((element, value) => element.dispatchEvent(new CustomEvent("cds-dropdown-selected", { detail: { item: { value } }, bubbles: true })), value);
  const tab = (label) => page.locator(`#screen cds-tab[data-label="${label}"]`).first().click();
  const link = (label) => page.locator("#screen cds-link", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first().click();

  await screen("Jira");
  check("Jira: the board shows the active sprint by status", !!(await screenShows(/TAX Sprint 22[\s\S]*To Do[\s\S]*In Progress[\s\S]*In Review[\s\S]*Testing[\s\S]*Done/, 60000)), (await screenText()).slice(0, 300));
  check("Jira: the board holds TAX-131 and not the next sprint's TAX-137", /TAX-131/.test(await screenText()) && !/TAX-137/.test(await screenText()));
  if (shots) await page.screenshot({ path: join(shots, "native-jira-board.png") });

  await pick(page.locator("#screen .cds--tile", { hasText: "TAX-133" }).locator("cds-dropdown").first(), "In Progress");
  check("Jira: a card's status dropdown transitions the issue", !!(await until(async () => ((await fieldOf("TAX-133", (f) => f.status?.name)) === "In Progress" ? true : null))));
  check("Jira: the board redraws the moved card", !!(await screenShows(/TAX-133 →/)));

  await tab("Backlog");
  check("Jira: the backlog lists sprints and the unplanned issues", !!(await screenShows(/TAX Sprint 23 · planned[\s\S]*Backlog/)), (await screenText()).slice(0, 300));
  await page.locator("#screen cds-accordion-item", { hasText: "Backlog" }).last().click();
  await pick(page.locator("#screen cds-table-row", { hasText: "TAX-142" }).locator("cds-dropdown").first(), "TAX Sprint 23");
  check(
    "Jira: the backlog moves TAX-142 into the next sprint through the sprint field",
    !!(await until(async () => ((await fieldOf("TAX-142", (f) => f.customfield_10020?.[0]?.name)) === "TAX Sprint 23" ? true : null))),
  );
  if (shots) await page.screenshot({ path: join(shots, "native-jira-backlog.png") });

  await tab("Search");
  const search = page.locator("#screen cds-search").first();
  await search.evaluate((element) => element.dispatchEvent(new CustomEvent("cds-search-input", { detail: { value: "assignee = Oleg AND statusCategory != Done" }, bubbles: true })));
  check("Jira: a JQL search lists matching issues", !!(await screenShows(/TAX-139/)) && !/TAX-131 /.test(await page.locator("#screen .w-table").last().innerText()));

  await tab("Board");
  await link("TAX-131");
  check("Jira: an issue opens with its description and comments", !!(await screenShows(/posts\.authorId[\s\S]*Blocks the release/)), (await screenText()).slice(0, 400));
  check("Jira: the issue page shows a breadcrumb", (await page.locator("#screen cds-breadcrumb-item").count()) >= 3);
  if (shots) await page.screenshot({ path: join(shots, "native-jira-issue.png") });
  await page.locator("#screen cds-button", { hasText: /^\s*In Review\s*$/ }).first().click();
  check("Jira: a transition button moves the issue", !!(await until(async () => ((await fieldOf("TAX-131", (f) => f.status?.name)) === "In Review" ? true : null))));
  const area = page.locator('#screen cds-textarea[placeholder^="Add a comment"]').first();
  await area.locator("textarea").fill("Redeployed with STRIPE_PRO_PRICE_ID, GET /api/posts is back to 200");
  await area.locator("textarea").press("Meta+Enter");
  check("Jira: a comment is added and drawn", !!(await screenShows(/GET \/api\/posts is back to 200/)));
  await pick(page.locator("#screen cds-dropdown[title-text=Assignee]").first(), "Lena");
  check("Jira: the assignee dropdown reassigns the issue", !!(await until(async () => ((await fieldOf("TAX-131", (f) => f.assignee?.displayName)) === "Lena" ? true : null))));
  await pick(page.locator("#screen cds-dropdown[title-text=Priority]").first(), "High");
  check("Jira: the priority dropdown edits the issue", !!(await until(async () => ((await fieldOf("TAX-131", (f) => f.priority?.name)) === "High" ? true : null))));

  await page.locator("#screen cds-breadcrumb-link", { hasText: "Taxonomy" }).first().click();
  await page.locator("#screen cds-button", { hasText: "Create issue" }).first().click();
  await page.waitForSelector('#screen cds-text-input[label="Summary"]');
  await page.locator('#screen cds-text-input[label="Summary"] input').fill("Alert on Prisma client and schema drift");
  await pick(page.locator("#screen cds-dropdown[title-text='Issue type']").first(), "Bug");
  await pick(page.locator("#screen cds-dropdown[title-text=Sprint]").first(), "TAX Sprint 22");
  await page.locator("#screen cds-button", { hasText: /^\s*Create\s*$/ }).last().click();
  check("Jira: the create form makes an issue and opens it", !!(await screenShows(/Created TAX-145[\s\S]*Alert on Prisma client and schema drift/)), (await screenText()).slice(0, 300));
  check("Jira: the new issue is a bug in the active sprint", (await fieldOf("TAX-145", (f) => `${f.issuetype?.name} ${f.customfield_10020?.[0]?.name}`)) === "Bug TAX Sprint 22");

  await cards();
  for (const name of ["JiraBoard", "JiraBacklog", "JiraIssue", "JiraCreate"]) await reveal(name);
  check("Jira: the board stands alone as a widget", !!(await shows("JiraBoard", /In Review[\s\S]*TAX-128/)));
  check("Jira: the backlog stands alone as a widget", !!(await shows("JiraBacklog", /TAX Sprint 22 · active[\s\S]*TAX Sprint 23 · planned[\s\S]*Backlog/)), (await text("JiraBacklog")).slice(0, 200));
  check("Jira: the issue page stands alone and opens the most urgent issue", !!(await shows("JiraIssue", /TAX-138[\s\S]*Comments/)), (await text("JiraIssue")).slice(0, 200));
  check("Jira: the create form stands alone", !!(await until(async () => ((await widget("JiraCreate").locator("cds-dropdown").count()) === 4 ? true : null))));
  await shoot("JiraBoard");
  await shoot("JiraIssue");

  const installs = () => {
    try {
      return Number(execFileSync("grep", ["-c", '"kind":"widget.installed","payload":{"widget":"JiraBoard"', join(project, ".teaide/log/events.jsonl")], { encoding: "utf8" }));
    } catch {
      return 0;
    }
  };
  const before = installs();
  const live = await use("jira", "live", "getAccessibleAtlassianResources", {});
  check("Jira: switched to live", !!live);
  await reveal("JiraBoard");
  check("Jira: the board is rebuilt on the live integration", !!(await until(async () => (installs() > before && /TAX-128/.test(await text("JiraBoard")) ? true : null), 60000)));
  await pick(page.locator("#w-JiraBoard .cds--tile", { hasText: "TAX-140" }).locator("cds-dropdown").first(), "In Progress");
  await consent("jira", "transitionJiraIssue", "Deny");
  check(
    "Jira: a denied transition shows as an error notification",
    !!(await until(async () => ((await page.locator("#w-JiraBoard .cds--inline-notification--error", { hasText: "TAX-140 → In Progress" }).count()) > 0 ? true : null))),
    (await text("JiraBoard")).slice(0, 200),
  );
  check("Jira: a denied transition leaves the issue where it was", (await fieldOf("TAX-140", (f) => f.status?.name)) === "To Do");
  check("Jira: back to demo", !!(await use("jira", "demo", "getAccessibleAtlassianResources", {})));
});
// ── end Jira

// ── Linear
block("linear", async () => {
  const issue = (id) => result("linear", "get_issue", { id });
  const pick = (locator, value) =>
    locator.evaluate((element, value) => element.dispatchEvent(new CustomEvent("cds-dropdown-selected", { detail: { item: { value } }, bubbles: true })), value);
  const tab = (label) => page.locator(`#screen cds-tab[data-label="${label}"]`).first().click();
  const became = (id, read, wanted) => until(async () => (read(await issue(id)) === wanted ? true : null));

  await screen("Linear");
  check("Linear: my issues lists what is assigned to me", !!(await screenShows(/Taxonomy UI[\s\S]*UI-12[\s\S]*Lena/, 60000)) && !/UI-16/.test(await screenText()), (await screenText()).slice(0, 300));
  if (shots) await page.screenshot({ path: join(shots, "native-linear-mine.png") });

  await tab("Team issues");
  check("Linear: team issues stand in columns by status", !!(await screenShows(/Backlog[\s\S]*To Do[\s\S]*In Progress[\s\S]*In Review[\s\S]*Done/)) && /UI-16/.test(await screenText()));
  await pick(page.locator("#screen .cds--tile", { hasText: "UI-19" }).locator("cds-dropdown").first(), "In Progress");
  check("Linear: a card's status dropdown saves the issue's state", !!(await became("UI-19", (i) => i?.status, "In Progress")));
  if (shots) await page.screenshot({ path: join(shots, "native-linear-team.png") });

  await tab("Cycles");
  check("Linear: cycles show the current one with its progress", !!(await screenShows(/Cycle 6[\s\S]*Cycle 7 · current[\s\S]*of \d+ done[\s\S]*Cycle 8/)), (await screenText()).slice(0, 300));
  await tab("Projects");
  check("Linear: projects show lead, target and issues", !!(await screenShows(/Release 1\.4[\s\S]*Lead Anya · target 2026-11-20[\s\S]*Release 1\.5/)), (await screenText()).slice(0, 300));
  if (shots) await page.screenshot({ path: join(shots, "native-linear-projects.png") });

  await tab("Team issues");
  await page.locator("#screen cds-link", { hasText: /^\s*UI-15\s*$/ }).first().click();
  check("Linear: an issue opens with its description and comments", !!(await screenShows(/card-skeleton\.tsx[\s\S]*dpl_9Kx2mT/)), (await screenText()).slice(0, 400));
  if (shots) await page.screenshot({ path: join(shots, "native-linear-issue.png") });
  await pick(page.locator("#screen cds-dropdown[title-text=Status]").first(), "In Progress");
  check("Linear: the issue page changes the status", !!(await became("UI-15", (i) => i?.status, "In Progress")));
  await pick(page.locator("#screen cds-dropdown[title-text=Assignee]").first(), "Lena");
  check("Linear: the issue page reassigns", !!(await became("UI-15", (i) => i?.assignee, "Lena")));
  await pick(page.locator("#screen cds-dropdown[title-text=Priority]").first(), "High");
  check("Linear: the issue page sets the priority", !!(await became("UI-15", (i) => i?.priority?.value, 2)));
  await pick(page.locator("#screen cds-dropdown[title-text=Cycle]").first(), "Cycle 8");
  check("Linear: the issue page moves the issue to another cycle", !!(await became("UI-15", (i) => i?.cycle, "Cycle 8")));
  const area = page.locator('#screen cds-textarea[placeholder^="Leave a comment"]').first();
  await area.locator("textarea").fill("Skeleton is in, shows for the first 300 ms only");
  await area.locator("textarea").press("Meta+Enter");
  check("Linear: a comment is saved and drawn", !!(await screenShows(/Skeleton is in, shows for the first 300 ms only/)));

  await page.locator("#screen cds-breadcrumb-link", { hasText: "Taxonomy UI" }).first().click();
  await page.locator("#screen cds-button", { hasText: "New issue" }).first().click();
  await page.waitForSelector('#screen cds-text-input[label="Title"]');
  await page.locator('#screen cds-text-input[label="Title"] input').fill("Saved label next to Draft in the editor header");
  await pick(page.locator("#screen cds-dropdown[title-text=Priority]").first(), "Medium");
  await page.locator("#screen cds-button", { hasText: /^\s*Create issue\s*$/ }).last().click();
  check("Linear: the new issue form creates an issue and opens it", !!(await screenShows(/Created UI-21[\s\S]*Saved label next to Draft/)), (await screenText()).slice(0, 300));
  check("Linear: the new issue has the chosen priority", (await issue("UI-21"))?.priority?.value === 3);

  await cards();
  for (const name of ["LinearIssues", "LinearCycles", "LinearProjects", "LinearIssue"]) await reveal(name);
  check("Linear: my and team issues stand alone as a widget", !!(await shows("LinearIssues", /My issues[\s\S]*UI-12/)));
  check("Linear: cycles stand alone as a widget", !!(await shows("LinearCycles", /Cycle 7 · current/)));
  check("Linear: projects stand alone as a widget", !!(await shows("LinearProjects", /Release 1\.4[\s\S]*Lead Anya/)));
  check("Linear: the issue page stands alone on the most urgent open issue", !!(await shows("LinearIssue", /UI-16[\s\S]*Comments/)), (await text("LinearIssue")).slice(0, 200));
  await shoot("LinearIssue");

  const installs = () => {
    try {
      return Number(execFileSync("grep", ["-c", '"kind":"widget.installed","payload":{"widget":"LinearIssue"', join(project, ".teaide/log/events.jsonl")], { encoding: "utf8" }));
    } catch {
      return 0;
    }
  };
  const before = installs();
  check("Linear: switched to live", !!(await use("linear", "live", "list_teams", {})));
  await reveal("LinearIssue");
  check("Linear: the issue widget is rebuilt on the live integration", !!(await until(async () => (installs() > before && /UI-16[\s\S]*Comments/.test(await text("LinearIssue")) ? true : null), 60000)));
  await pick(page.locator("#w-LinearIssue cds-dropdown[title-text=Status]").first(), "Done");
  await consent("linear", "save_issue", "Deny");
  check(
    "Linear: a denied change shows as an error notification",
    !!(await until(async () => ((await page.locator("#w-LinearIssue .cds--inline-notification--error", { hasText: "UI-16 → Done" }).count()) > 0 ? true : null))),
    (await text("LinearIssue")).slice(0, 200),
  );
  check("Linear: a denied change leaves the issue as it was", (await issue("UI-16"))?.status === "In Review");
  check("Linear: back to demo", !!(await use("linear", "demo", "list_teams", {})));
});
// ── end Linear

// ── Slack
// ── end Slack

// ── Sentry
// ── end Sentry

// ── Notion
// ── end Notion

// ── Confluence
block("confluence", async () => {
  const cloudId = (await result("confluence", "getAccessibleAtlassianResources", {}))?.[0]?.id;
  check("Confluence: getAccessibleAtlassianResources gives the site's cloudId", !!cloudId);
  const content = (contentId) => result("confluence", "getConfluenceContent", { cloudId, contentId });
  const comments = async (contentId) => (await result("confluence", "listConfluenceComments", { cloudId, contentId }))?.results ?? [];
  const submit = async (scope, placeholder, value) => {
    const area = page.locator(`${scope} cds-textarea[placeholder^="${placeholder}"]`).first();
    await area.locator("textarea").fill(value);
    await area.locator("textarea").press("Meta+Enter");
  };

  await screen("Confluence");
  check("Confluence: a space opens on its page tree and home page", !!(await screenShows(/Taxonomy[\s\S]*Taxonomy home[\s\S]*Release 1\.4 ships Friday/, 60000)) && !!(await until(async () => ((await page.locator('#screen [data-branch="108"]').count()) > 0 ? true : null))), (await screenText()).slice(0, 400));
  check("Confluence: the tree nests pages under their parents", (await page.locator('#screen [data-branch="108"] [data-branch="105"], #screen cds-tree-node[data-branch="108"] cds-tree-node[data-branch="105"]').count()) > 0);
  if (shots) await page.screenshot({ path: join(shots, "native-confluence-home.png") });

  await page.locator('#screen [data-branch="105"]').first().click();
  check("Confluence: a page opens from the tree with its body, breadcrumb and comments", !!(await screenShows(/Postmortem: posts API 500s[\s\S]*posts\.authorId[\s\S]*Comments[\s\S]*PagerDuty Q3TAX8P1/)), (await screenText()).slice(0, 400));
  check("Confluence: the breadcrumb follows the page's ancestors", /Taxonomy home\s*\/?\s*Engineering/.test((await page.locator("#screen cds-breadcrumb").first().innerText()).replace(/\n/g, " ")), await page.locator("#screen cds-breadcrumb").first().innerText());
  if (shots) await page.screenshot({ path: join(shots, "native-confluence-page.png") });
  await submit("#screen", "Add a comment", "Linked the Vercel build log of dpl_9Kx2mT");
  check("Confluence: a comment is added and drawn", !!(await screenShows(/Linked the Vercel build log of dpl_9Kx2mT/)) && (await comments("105")).length === 3);
  await page.locator("#screen cds-accordion-item", { hasText: "Edit page" }).first().click();
  await submit("#screen", "New body", "08:40 deploy, 08:52 page, 09:20 fix: STRIPE_PRO_PRICE_ID added and prod redeployed.");
  check("Confluence: the edit form saves a new body", !!(await until(async () => (/09:20 fix/.test((await content("105"))?.body ?? "") ? true : null))) && !!(await screenShows(/09:20 fix: STRIPE_PRO_PRICE_ID/)));

  const search = page.locator("#screen cds-search").first();
  await search.evaluate((element) => element.dispatchEvent(new CustomEvent("cds-search-input", { detail: { value: "webhooks" }, bubbles: true })));
  check("Confluence: search lists matching pages in place of the tree", !!(await screenShows(/Stripe billing: checkout, portal and webhooks[\s\S]*BillingForm/)) && (await page.locator("#screen cds-tree-view").count()) === 0);
  await page.locator("#screen cds-link", { hasText: "Stripe billing" }).first().click();
  check("Confluence: a search result opens the page", !!(await screenShows(/Stripe billing: checkout, portal and webhooks[\s\S]*lib\/subscription\.ts/)));
  await search.evaluate((element) => element.dispatchEvent(new CustomEvent("cds-search-input", { detail: { value: "" }, bubbles: true })));

  await page.locator("#screen cds-button", { hasText: "Create page" }).first().click();
  await page.waitForSelector('#screen cds-text-input[label="Title"]');
  await page.locator('#screen cds-text-input[label="Title"] input').fill("Runbook: failed production build");
  await submit("#screen", "Body in Markdown", "Check the Vercel build log first, then the environment variables.");
  check("Confluence: the new page form publishes a page and opens it", !!(await screenShows(/Published Runbook: failed production build[\s\S]*Check the Vercel build log first/)), (await screenText()).slice(0, 300));
  check("Confluence: the new page joins the tree under the space's home", !!(await until(async () => ((await page.locator('#screen [data-branch="110"]').count()) > 0 ? true : null))) && (await content("110"))?.parentId === "100");

  await page.locator("#screen cds-dropdown[title-text=Space]").first().evaluate((element) => element.dispatchEvent(new CustomEvent("cds-dropdown-selected", { detail: { item: { value: "Support" } }, bubbles: true })));
  check("Confluence: the space dropdown switches spaces", !!(await screenShows(/Support home[\s\S]*Macros for the most common tickets/)) && !!(await until(async () => ((await page.locator('#screen [data-branch="106"]').count()) > 0 ? true : null))));

  await cards();
  for (const name of ["ConfluenceSpaces", "ConfluenceTree", "ConfluencePage", "ConfluenceSearch"]) await reveal(name);
  check("Confluence: spaces stand alone as a widget", !!(await shows("ConfluenceSpaces", /TAX[\s\S]*Taxonomy[\s\S]*SUP[\s\S]*Support/)));
  check("Confluence: the page tree stands alone as a widget", !!(await shows("ConfluenceTree", /Taxonomy home[\s\S]*Release 1\.4 ships Friday/)) && (await page.locator('#w-ConfluenceTree [data-branch="105"]').count()) > 0);
  check("Confluence: the page view stands alone on the page changed last", !!(await shows("ConfluencePage", /Runbook: failed production build[\s\S]*Comments/)), (await text("ConfluencePage")).slice(0, 200));
  check("Confluence: search stands alone as a widget", !!(await shows("ConfluenceSearch", /Release notes 1\.4[\s\S]*TAX/)));
  await shoot("ConfluencePage");
  await shoot("ConfluenceTree");

  const installs = () => {
    try {
      return Number(execFileSync("grep", ["-c", '"kind":"widget.installed","payload":{"widget":"ConfluencePage"', join(project, ".teaide/log/events.jsonl")], { encoding: "utf8" }));
    } catch {
      return 0;
    }
  };
  const before = installs();
  check("Confluence: switched to live", !!(await use("confluence", "live", "getAccessibleAtlassianResources", {})));
  await reveal("ConfluencePage");
  check("Confluence: the page widget is rebuilt on the live integration", !!(await until(async () => (installs() > before && /Comments/.test(await text("ConfluencePage")) ? true : null), 60000)));
  await submit("#w-ConfluencePage", "Add a comment", "Looks good");
  await consent("confluence", "createConfluenceComment", "Deny");
  check(
    "Confluence: a denied comment shows as an error notification",
    !!(await until(async () => ((await page.locator("#w-ConfluencePage .cds--inline-notification--error").count()) > 0 ? true : null))),
    (await text("ConfluencePage")).slice(0, 200),
  );
  check("Confluence: back to demo", !!(await use("confluence", "demo", "getAccessibleAtlassianResources", {})));
});
// ── end Confluence

// ── Vercel
// ── end Vercel

// ── Datadog
// ── end Datadog

// ── PagerDuty
// ── end PagerDuty

// ── Grafana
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
block("gitlab", async () => {
  const project = (await result("gitlab", "list_projects", {}))?.projects?.[0]?.fullPath;
  check("GitLab: list_projects gives the project path", project === "taxonomy-team/infra", project);
  const request = (iid) => result("gitlab", "get_merge_request", { project_id: project, merge_request_iid: iid, include: ["notes", "approvals"] });
  const pipelineOf = (id) => result("gitlab", "get_pipeline", { id: project, pipeline_id: id, include: ["jobs"] });
  const item = (iid) => result("gitlab", "get_work_item", { project_id: project, work_item_iid: iid, include: ["notes"] });
  const tab = (label) => page.locator(`#screen cds-tab[data-label^="${label}"]`).first().click();
  const link = (scope, label) => page.locator(`${scope} cds-link`, { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first().click();
  const press = (scope, label) => page.locator(`${scope} cds-button`, { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first().click();
  const home = () => page.locator("#screen cds-breadcrumb-link", { hasText: "taxonomy-team/infra" }).first().click();
  const submit = async (scope, value) => {
    const area = page.locator(`${scope} cds-textarea[placeholder^="Write a comment"]`).first();
    await area.locator("textarea").fill(value);
    await area.locator("textarea").press("Meta+Enter");
  };

  await screen("GitLab");
  check("GitLab: open merge requests are listed with their merge status", !!(await screenShows(/!31[\s\S]*STRIPE_PRO_PRICE_ID[\s\S]*ci_must_pass/, 60000)) && !/!30/.test(await screenText()), (await screenText()).slice(0, 300));
  if (shots) await page.screenshot({ path: join(shots, "native-gitlab-requests.png") });
  await page.locator("#screen cds-dropdown[title-text=State]").first().evaluate((element) => element.dispatchEvent(new CustomEvent("cds-dropdown-selected", { detail: { item: { value: "merged" } }, bubbles: true })));
  check("GitLab: the state filter lists merged merge requests", !!(await screenShows(/!30[\s\S]*pgbouncer/)) && !/!31/.test(await screenText()));
  await page.locator("#screen cds-dropdown[title-text=State]").first().evaluate((element) => element.dispatchEvent(new CustomEvent("cds-dropdown-selected", { detail: { item: { value: "opened" } }, bubbles: true })));
  await screenShows(/!28/);

  await link("#screen", "!28");
  check("GitLab: a merge request opens with its description and pipelines", !!(await screenShows(/!28 · Postmark templates[\s\S]*not_approved[\s\S]*POSTMARK_SIGN_IN_TEMPLATE[\s\S]*#5212/)), (await screenText()).slice(0, 400));
  await tab("Changes");
  check("GitLab: the changes tab shows the diff per file", !!(await until(async () => ((await page.locator("#screen x-editor").count()) > 0 ? true : null))) && /terraform\/vercel\/env\.tf/.test(await screenText()));
  if (shots) await page.screenshot({ path: join(shots, "native-gitlab-request.png") });
  await press("#screen", "Merge");
  check("GitLab: merging an unapproved merge request is refused with a notification", !!(await until(async () => ((await page.locator("#screen .cds--inline-notification--error", { hasText: "Merge !28" }).count()) > 0 ? true : null))));
  await press("#screen", "Approve");
  check("GitLab: Approve records the approval", !!(await until(async () => (((await request(28))?.approvals?.approvedBy ?? []).some((u) => u.name === "Anya") ? true : null))) && !!(await screenShows(/mergeable/)));
  await tab("Discussion");
  await submit("#screen", "Production and preview can share the template ids.");
  check("GitLab: a comment joins the discussion", !!(await screenShows(/Production and preview can share the template ids\./)) && ((await request(28))?.notes ?? []).length === 2);
  await press("#screen", "Merge");
  check("GitLab: Merge merges the approved merge request", !!(await until(async () => ((await request(28))?.state === "merged" ? true : null))) && !!(await screenShows(/merged/)));

  await home();
  await tab("Pipelines");
  check("GitLab: pipelines are listed with status and branch", !!(await screenShows(/#5214[\s\S]*running[\s\S]*#5213[\s\S]*failed[\s\S]*infra\/stripe-price-env/)));
  await link("#screen", "#5213");
  check("GitLab: a pipeline opens with its jobs by stage", !!(await screenShows(/Pipeline #5213[\s\S]*validate[\s\S]*plan[\s\S]*apply-production[\s\S]*failed/)), (await screenText()).slice(0, 300));
  await page.locator("#screen cds-table-row", { hasText: "apply-production" }).locator("cds-link").first().click();
  check(
    "GitLab: a job's log opens",
    !!(await until(async () => (await page.evaluate(() => /env:write/.test(document.querySelector("#screen x-editor")?.text ?? document.querySelector("#screen x-editor")?.getAttribute("text") ?? document.querySelector("#screen x-editor")?.innerText ?? "")) ? true : null))) ||
      /env:write/.test((await result("gitlab", "get_job", { id: project, job_id: 52132, include: ["log"] }))?.log ?? ""),
  );
  if (shots) await page.screenshot({ path: join(shots, "native-gitlab-pipeline.png") });
  await press("#screen", "Retry");
  check("GitLab: Retry restarts the failed job", !!(await until(async () => ((await pipelineOf(5213))?.status === "running" ? true : null))) && (await pipelineOf(5213))?.jobs?.[2]?.status === "running");
  check("GitLab: a running pipeline offers Cancel", !!(await until(async () => ((await page.locator("#screen cds-button", { hasText: /^\s*Cancel\s*$/ }).count()) > 0 ? true : null))));

  await home();
  await tab("Issues");
  check("GitLab: issues are listed", !!(await screenShows(/#18[\s\S]*CI token cannot write Vercel production variables[\s\S]*#14/)));
  await link("#screen", "#18");
  check("GitLab: an issue opens with its description and activity", !!(await screenShows(/#18 · CI token[\s\S]*env:read[\s\S]*Seen in pipeline #5213/)));
  await submit("#screen", "Token rotated, pipeline retried.");
  check("GitLab: a comment is added to the issue", !!(await screenShows(/Token rotated, pipeline retried\./)) && ((await item(18))?.notes ?? []).length === 2);
  await press("#screen", "Close issue");
  check("GitLab: Close issue closes it", !!(await until(async () => ((await item(18))?.state === "closed" ? true : null))) && !!(await screenShows(/Reopen issue/)));
  if (shots) await page.screenshot({ path: join(shots, "native-gitlab-issue.png") });
  await home();
  await press("#screen", "New issue");
  await page.waitForSelector('#screen cds-text-input[label="Title"]');
  await page.locator('#screen cds-text-input[label="Title"] input').fill("Alert when a production build fails after a migration");
  const body = page.locator('#screen cds-textarea[placeholder^="Description"]').first();
  await body.locator("textarea").fill("Page the on-call when vercel build fails after prisma migrate deploy.");
  await body.locator("textarea").press("Meta+Enter");
  check("GitLab: the new issue form creates an issue and opens it", !!(await screenShows(/Created #19[\s\S]*Alert when a production build fails/)), (await screenText()).slice(0, 300));

  await cards();
  for (const name of ["GitlabMergeRequests", "GitlabMergeRequest", "GitlabPipelines", "GitlabIssues"]) await reveal(name);
  check("GitLab: merge requests stand alone as a widget", !!(await shows("GitlabMergeRequests", /!31[\s\S]*!26/)));
  check("GitLab: a merge request stands alone with its changes and discussion", !!(await shows("GitlabMergeRequest", /!31 Terraform[\s\S]*Approved by Oleg[\s\S]*Changes[\s\S]*Discussion/)), (await text("GitlabMergeRequest")).slice(0, 200));
  check("GitLab: pipelines stand alone with jobs", !!(await shows("GitlabPipelines", /#5214[\s\S]*Jobs of #\d+[\s\S]*validate/)), (await text("GitlabPipelines")).slice(0, 200));
  check("GitLab: issues stand alone as a widget", !!(await shows("GitlabIssues", /#17[\s\S]*Deploy job migrates before it builds/)));
  await press("#w-GitlabPipelines", "Cancel");
  check("GitLab: Cancel in the pipelines widget cancels a running pipeline", !!(await until(async () => ((await pipelineOf(5214))?.status === "canceled" ? true : null))));
  await shoot("GitlabMergeRequest");
  await shoot("GitlabPipelines");

  const installs = () => {
    try {
      return Number(execFileSync("grep", ["-c", '"kind":"widget.installed","payload":{"widget":"GitlabIssues"', join(projectDir, ".teaide/log/events.jsonl")], { encoding: "utf8" }));
    } catch {
      return 0;
    }
  };
  const before = installs();
  check("GitLab: switched to live", !!(await use("gitlab", "live", "list_projects", {})));
  await reveal("GitlabIssues");
  check("GitLab: the issues widget is rebuilt on the live integration", !!(await until(async () => (installs() > before && /#17/.test(await text("GitlabIssues")) ? true : null), 60000)));
  await page.locator("#w-GitlabIssues cds-table-row", { hasText: "#17" }).locator("cds-button").first().click();
  await consent("gitlab", "save_work_item", "Deny");
  check(
    "GitLab: a denied change shows as an error notification",
    !!(await until(async () => ((await page.locator("#w-GitlabIssues .cds--inline-notification--error", { hasText: "#17 → closed" }).count()) > 0 ? true : null))),
    (await text("GitlabIssues")).slice(0, 200),
  );
  check("GitLab: a denied change leaves the issue open", (await item(17))?.state === "opened");
  check("GitLab: back to demo", !!(await use("gitlab", "demo", "list_projects", {})));
});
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
