import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, readdirSync, copyFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start, stop } from "./harness.mjs";
import * as chrome from "./chrome.mjs";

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
// real service, so its changing calls need the person's consent. The demo server needs none of the live side's
// secrets, and the hub starts a live server only with every secret it needs, so those entries need none here.
const mcp = join(build, "integrations/teaide_mcp.exe");
const catalog = JSON.parse(execFileSync(mcp, ["catalog"], { encoding: "utf8" }));
for (const entry of catalog.integrations)
  if (entry.use === "demo" && entry.demo?.command === "teaide-mcp") {
    entry.live = { transport: "stdio", command: mcp, args: entry.demo.args };
    entry.needs = [];
  }
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".teaide/integrations.json"), JSON.stringify(catalog, null, 2));
writeFileSync(
  join(project, "widgets/Modes.elm"),
  `module Modes exposing (main)

import Integration
import Json.Decode
import Live
import Widget


type Msg
    = Use String
    | Done (Result String ())
    | Got Json.Decode.Value


type alias Model =
    { said : String, links : List String }


main : Live.Program Model Msg (Widget.Widget Msg)
main =
    Live.program
        { init = ( { said = "", links = [] }, Cmd.none )
        , update = update
        , view = \\model -> Widget.panel "Modes" (Widget.field "integration live|demo" Use :: Widget.text model.said :: List.map Widget.text model.links)
        , subscriptions = \\_ -> Live.listen "integrations" Got
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Use line ->
            case String.words line of
                [ name, "live" ] ->
                    ( { model | said = "switching" }, Live.attempt Done (Integration.set name Integration.Live) )

                [ name, _ ] ->
                    ( { model | said = "switching" }, Live.attempt Done (Integration.set name Integration.Demo) )

                _ ->
                    ( { model | said = "?" }, Cmd.none )

        Done (Ok ()) ->
            ( { model | said = "switched" }, Cmd.none )

        Done (Err error) ->
            ( { model | said = error }, Cmd.none )

        Got value ->
            ( { model
                | links =
                    Result.withDefault []
                        (Json.Decode.decodeValue
                            (Json.Decode.list
                                (Json.Decode.map3 (\\name mode tag -> "link " ++ name ++ " " ++ mode ++ " " ++ tag)
                                    (Json.Decode.field "name" Json.Decode.string)
                                    (Json.Decode.field "mode" Json.Decode.string)
                                    (Json.Decode.at [ "link", "tag" ] Json.Decode.string)
                                )
                            )
                            value
                        )
              }
            , Cmd.none
            )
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
await page.goto(chrome.address(url));
await chrome.drawn(page);
console.log(`workspace: ${chrome.mode}`);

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
const text = (name) => page.evaluate((id) => (document.getElementById(id)?.innerText ?? "").replaceAll("\u200E", ""), `w-${name}`);
const shows = (name, pattern, timeout = 30000) => until(async () => (pattern.test(await text(name)) ? true : null), timeout);
// Opens a screen widget from the side nav, or the pack's palette as a document; its page is drawn in #screen.
const screen = async (title) => {
  await chrome.go(page, title);
  await page.waitForSelector("#screen", { timeout: 10000 });
};
const screenText = () => page.evaluate(() => (document.getElementById("screen")?.innerText ?? "").replaceAll("\u200E", ""));
const screenShows = (pattern, timeout = 30000) => until(async () => (pattern.test(await screenText()) ? true : null), timeout);
const pagedShows = async (scope, pattern) => {
  const read = () => page.evaluate((selector) => (document.querySelector(selector)?.innerText ?? "").replaceAll("\u200E", ""), scope);
  if (!(await until(async () => (pattern.test(await read()) || (await page.locator(`${scope} cds-pagination`).count()) > 0 ? true : null)))) return false;
  for (let turn = 0; turn < 20; turn++) {
    if (await until(async () => (pattern.test(await read()) ? true : null), 1500)) return true;
    const turned = await page.evaluate((selector) => {
      const forward = [...document.querySelectorAll(`${selector} cds-pagination`)]
        .map((pagination) => [...(pagination.shadowRoot?.querySelectorAll(".cds--pagination__control-buttons cds-button") ?? [])].at(-1))
        .find((button) => button && !button.disabled);
      forward?.click();
      return forward !== undefined;
    }, scope);
    if (!turned) return false;
  }
  return false;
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
// Waits until the core has installed no widget for 5 s, as after a demo/live switch rebuilds them all.
const rebuilt = async () => {
  const { readFileSync } = await import("node:fs");
  const installed = () => readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split('"widget.installed"').length;
  let seen = { count: installed(), at: Date.now() };
  await until(async () => {
    const count = installed();
    if (count !== seen.count) seen = { count, at: Date.now() };
    return Date.now() - seen.at > 5000 ? true : null;
  }, 180000);
};
// The integration's mode and link as the core's `integrations` source says, read over a socket of its own, so it
// answers even while the widget host waits on a consent card.
const linkOf = (integration) =>
  page.evaluate(async (integration) => {
    const token = new URL(location.href).searchParams.get("token");
    const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
    await new Promise((opened) => (socket.onopen = opened));
    const value = await new Promise((answered) => {
      socket.onmessage = (message) => {
        const frame = JSON.parse(message.data);
        if (frame.reply?.kind === "source.changed" && frame.reply.payload.source === "integrations") answered(frame.reply.payload.value);
      };
      socket.send(JSON.stringify({ kind: "source.watch", payload: { sources: ["integrations"] } }));
      setTimeout(() => answered(null), 5000);
    });
    socket.close();
    const entry = (value ?? []).find((one) => one.name === integration);
    return entry ? `${entry.mode} ${entry.link?.tag}` : "";
  }, integration);
// Switches an integration between demo and live through the hosted Integration module, waits until its link is ready
// in that mode, the widgets are rebuilt, and a reading tool of it answers.
const use = async (integration, mode, reading, args = {}) => {
  const switched = await until(async () => {
    if ((await linkOf(integration)) === `${mode} ready`) return true;
    if (!(await linkOf(integration)).startsWith(mode)) {
      await chrome.go(page, "Widgets");
      await reveal("Modes");
      const field = page.locator("#w-Modes cds-text-input input, #w-Modes input").first();
      await field.fill(`${integration} ${mode}`, { timeout: 5000 });
      await field.press("Enter");
    }
    return (await until(async () => ((await linkOf(integration)) === `${mode} ready` ? true : null), 60000)) ? true : null;
  }, 180000);
  await rebuilt();
  await chrome.go(page, "Widgets").catch(() => {});
  return switched && until(async () => ((await result(integration, reading, args)) ? true : null), 30000);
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
  check("Jira: a JQL search lists matching issues", !!(await screenShows(/TAX-139/)) && !/TAX-131 /.test(await page.locator("#screen cds-table").last().innerText()));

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

  await chrome.go(page, "Widgets");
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
    !!(await until(async () => ((await page.locator("#w-JiraBoard cds-inline-notification[kind=error]", { hasText: "TAX-140 → In Progress" }).count()) > 0 ? true : null))),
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

  await chrome.go(page, "Widgets");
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
    !!(await until(async () => ((await page.locator("#w-LinearIssue cds-inline-notification[kind=error]", { hasText: "UI-16 → Done" }).count()) > 0 ? true : null))),
    (await text("LinearIssue")).slice(0, 200),
  );
  check("Linear: a denied change leaves the issue as it was", (await issue("UI-16"))?.status === "In Review");
  check("Linear: back to demo", !!(await use("linear", "demo", "list_teams", {})));
});
// ── end Linear

// ── Slack
block("slack", async () => {
  const press = (scope, label) =>
    until(() =>
      page.evaluate(
        ({ scope, label }) => {
          const link = [...document.querySelectorAll(`${scope} cds-link`)].find((one) => one.textContent.trim() === label);
          link?.click();
          return !!link;
        },
        { scope, label },
      ),
    );
  const typeInto = async (scope, placeholder, value, key = "Enter") => {
    const input = page.locator(`${scope} cds-text-input[placeholder="${placeholder}"] input`).first();
    await input.fill(value);
    await input.press(key);
  };
  const searchIn = async (scope, placeholder, value) => {
    await page.locator(`${scope} cds-search[placeholder="${placeholder}"] input`).first().fill(value);
  };

  await screen("Slack");
  check("slack: the sidebar lists the channels with unread counts", !!(await screenShows(/#taxonomy-dev\s+3 new[\s\S]*#incidents\s+4 new/)), await screenText());
  check("slack: a private channel is marked", /#release-1-4\s+private/.test(await screenText()));
  check("slack: the team channel opens first, oldest message on top", !!(await screenShows(/Morning! Reminder[\s\S]*GET \/api\/posts returns 500/)));
  check("slack: messages carry reactions and thread counts", /👀 3/.test(await screenText()) && /3 replies/.test(await screenText()));
  await shoot("SlackApp");

  await press("#screen", "3 replies");
  check("slack: a thread opens beside the channel", !!(await screenShows(/Thread · #taxonomy-dev[\s\S]*TAXONOMY-4F, app\/api\/posts\/route\.ts:23/)), await screenText());
  check("slack: the thread says reactions are read-only", /no tool to add one/.test(await screenText()));
  await typeInto("#screen", "Reply…", "Rolling back the Prisma client now");
  check("slack: a reply lands in the thread", !!(await screenShows(/Confirmed on prod[\s\S]*Rolling back the Prisma client now/)), await screenText());
  const thread = await result("slack", "slack_read_thread", { channel_id: "C01", message_ts: "1794994500.000100" });
  check("slack: the demo server keeps the reply", JSON.stringify(thread ?? {}).includes("Rolling back the Prisma client"), JSON.stringify(thread).slice(0, 300));

  await typeInto("#screen", "Message #taxonomy-dev", "Standup moved to 11:30");
  check("slack: a message sent from the composer shows at the bottom", !!(await screenShows(/Standup moved to 11:30/)));

  await press("#screen", "#incidents");
  check("slack: picking a channel opens its history", !!(await screenShows(/PrismaClientKnownRequestError[\s\S]*Fix: add STRIPE_PRO_PRICE_ID/)));
  check("slack: the opened channel's unread count clears", !/#incidents\s+4 new/.test(await screenText()));

  await press("#screen", "Igor Sokolov");
  check("slack: a user profile opens", !!(await screenShows(/Profile[\s\S]*Igor Sokolov[\s\S]*Backend engineer[\s\S]*igor@taxonomy\.dev/)), await screenText());

  await searchIn("#screen", "Search messages: words, in:#channel, from:@person", "migration");
  check("slack: search finds messages and thread replies", !!(await screenShows(/Results for “migration”[\s\S]*#incidents/)), await screenText());
  await searchIn("#screen", "Search messages: words, in:#channel, from:@person", "from:@oleg in:#taxonomy-dev");
  check("slack: search understands from: and in:", !!(await screenShows(/Clicking Upgrade to PRO twice/)) && !/PrismaClientKnownRequestError/.test(await screenText()), await screenText());
  await press("#screen", "Back to channels");

  await chrome.go(page, "Widgets");
  for (const [name, pattern] of [
    ["SlackChannels", /#taxonomy-dev[\s\S]*3 new/],
    ["SlackChannel", /Taxonomy development[\s\S]*Standup moved to 11:30/],
    ["SlackThread", /Let's decide at standup[\s\S]*Moved to 1\.5/],
    ["SlackSearch", /Slack search/],
    ["SlackPeople", /Anya Petrova[\s\S]*Engineering lead · you/],
  ]) {
    await reveal(name);
    check(`slack: the ${name} widget draws its screen`, !!(await shows(name, pattern)), await text(name));
    await shoot(name);
  }
  await searchIn("#w-SlackSearch", "Words, in:#channel, from:@person", "blockers");
  check("slack: the search widget reaches private channels too", !!(await shows("SlackSearch", /#release-1-4[\s\S]*Blockers so far/)), await text("SlackSearch"));
  await page.locator('#w-SlackSearch cds-radio-button[value="Public channels"]').first().click();  check("slack: public-only search leaves private channels out", !!(await until(async () => (!/#release-1-4/.test(await text("SlackSearch")) ? true : null))), await text("SlackSearch"));
  await press("#w-SlackPeople", "Lena Kim");
  check("slack: the people widget opens a profile", !!(await shows("SlackPeople", /Product designer[\s\S]*Europe\/Lisbon/)), await text("SlackPeople"));

  const installs = () => {
    try {
      return Number(execFileSync("grep", ["-c", '"kind":"widget.installed","payload":{"widget":"SlackChannel"', join(project, ".teaide/log/events.jsonl")], { encoding: "utf8" }));
    } catch {
      return 0;
    }
  };
  const before = installs();
  check("slack: the live side answers", !!(await use("slack", "live", "slack_search_channels", { query: "" })));
  await reveal("SlackChannel");
  check(
    "slack: the channel widget is rebuilt on the live integration",
    !!(await until(async () => (installs() > before && /Morning! Reminder/.test(await text("SlackChannel")) ? true : null), 60000)),
  );
  await typeInto("#w-SlackChannel", "Message #taxonomy-dev", "Posting from a live widget");
  await consent("slack", "slack_send_message", "Deny");
  check(
    "slack: a denied post shows as an error notification",
    !!(await until(async () => ((await page.locator("#w-SlackChannel cds-inline-notification[kind=error]", { hasText: "Not sent" }).count()) > 0 ? true : null))),
    await text("SlackChannel"),
  );
  check("slack: back on the demo side", !!(await use("slack", "demo", "slack_search_channels", { query: "" })));
});
// ── end Slack

// ── Sentry
block("sentry", async () => {
  const button = (name, label) => widget(name).locator("cds-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const tab = (scope, label) => scope.locator("cds-tab", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const status = async (id) => (await result("sentry", "get_issue_details", { organizationSlug: "taxonomy", issueId: id }))?.issue?.status;
  await chrome.go(page, "Widgets");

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
    !!(await until(async () => ((await page.evaluate(() => (document.querySelector(".code-group-focused #code-tabs") ?? document.querySelector("#code-tabs"))?.getAttribute("value"))) === "app/api/posts/route.ts" ? true : null), 15000)),
  );
  await chrome.go(page, "Widgets");

  await reveal("SentryReleases");
  check("SentryReleases lists the releases", !!(await shows("SentryReleases", /taxonomy@1\.4\.0-rc2[\s\S]*taxonomy@1\.3\.2/)), await text("SentryReleases"));
  await widget("SentryReleases").locator("cds-link", { hasText: "taxonomy@1.3.2" }).first().click();
  check("a release shows its issues", !!(await shows("SentryReleases", /taxonomy@1\.3\.2[\s\S]*TAXONOMY-4F/)), await text("SentryReleases"));
  await tab(widget("SentryReleases"), "Commits").click();
  check("a release shows its commits", !!(await shows("SentryReleases", /keep \?from= on the login redirect/)));
  await shoot("SentryReleases");

  await until(async () => ((await chrome.offers(page, "Sentry")) ? true : null), 120000);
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
  await chrome.go(page, "Widgets");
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
block("notion", async () => {
  const search = await result("notion", "notion-search", { query: "Release 1.4 checklist" });
  const checklist = search?.results?.find((r) => r.title === "Release 1.4 checklist");
  check("notion-search finds the release checklist with Notion's result shape", !!checklist?.url && search.type === "workspace_search", JSON.stringify(search).slice(0, 300));
  const pageText = async () => (await result("notion", "notion-fetch", { id: checklist.url }))?.text ?? "";
  check("notion-fetch answers Notion-flavored Markdown in <content>", /<content>[\s\S]*- \[ \] One PRO subscription/.test(await pageText()));

  await screen("Notion");
  check("the Notion screen lists recent pages in its sidebar tree", !!(await screenShows(/Release 1\.4 checklist/)), (await screenText()).slice(0, 300));
  await page.locator('#screen cds-tree-node[label="Release 1.4 checklist"]').first().locator("#label").first().click();
  const todo = (label) => page.locator(`#screen cds-checkbox[label-text="${label}"]`);
  check(
    "a page opens with its blocks: headings, to-dos, callout",
    !!(await screenShows(/Run prisma migrate deploy only after a green Vercel build[\s\S]*Before the freeze/, 60000)) &&
      !!(await until(async () => (await todo("STRIPE_PRO_PRICE_ID set in Vercel production").count()) > 0 || null)),
    (await screenText()).slice(0, 400),
  );
  check("the page shows its breadcrumb from the ancestor path", !!(await screenShows(/Engineering wiki/)));
  check("the page shows its discussions", !!(await screenShows(/Holding the migration until dpl_9Kx2mT/)));
  await shoot("NotionApp");
  if (shots) await page.screenshot({ path: join(shots, "native-notion-page.png"), fullPage: true });

  await todo("One PRO subscription per Upgrade click (TAX-138)").first().locator("label").click();
  check("ticking a to-do updates the page in Notion", !!(await until(async () => (/- \[x\] One PRO subscription/.test(await pageText()) ? true : null))));

  const comment = page.locator('#screen cds-text-input[placeholder="Add a comment"] input').first();
  await comment.fill("Go/no-go stays at 17:30");
  await comment.press("Enter");
  const comments = async () => JSON.stringify(await result("notion", "notion-get-comments", { page_id: checklist.url, include_resolved: true }));
  check("a comment is added to the page", !!(await until(async () => (/Go\/no-go stays at 17:30/.test(await comments()) ? true : null))));
  check("the new comment is drawn", !!(await screenShows(/Go\/no-go stays at 17:30/)));
  await page.locator("#screen cds-button", { hasText: /^\s*Resolve\s*$/ }).first().click();
  check("resolving a discussion resolves it in Notion", !!(await until(async () => ((await comments()).match(/resolved=\\"true\\"/g)?.length ?? 0) >= 2 || null)));

  await page.locator("#screen cds-button", { hasText: "Edit blocks" }).first().click();
  const block = page.locator('#screen cds-textarea').first();
  await block.locator("textarea").fill("- [ ] Announce 1.4 in #taxonomy-dev");
  await block.locator("textarea").press("Meta+Enter");
  check("adding a block in edit mode appends it to the page", !!(await until(async () => (/- \[ \] Announce 1\.4 in #taxonomy-dev/.test(await pageText()) ? true : null))));
  await page.locator("#screen cds-button", { hasText: "Done editing" }).first().click();

  await page.locator("#screen cds-button", { hasText: "New subpage" }).first().click();
  await page.locator('#screen cds-modal cds-text-input[label="Title"] input').first().fill("1.4 retro notes");
  await page.locator("#screen cds-modal cds-modal-footer-button", { hasText: "Create" }).first().click();
  check("New subpage creates the page under the open one and opens it", !!(await screenShows(/1\.4 retro notes[\s\S]*Release 1\.4 checklist/)));
  check("the new subpage is linked from its parent", /<page url="[^"]+">1\.4 retro notes<\/page>/.test(await pageText()));

  await page.locator("#screen cds-breadcrumb-link", { hasText: "Release 1.4 checklist" }).first().click();
  await page.locator("#screen cds-link, #screen a", { hasText: "Launch tasks" }).first().click();
  check("a database opens as a table of its rows", !!(await screenShows(/Refund double PRO subscriptions[\s\S]*Oleg/)), (await screenText()).slice(0, 400));
  await page.locator("#screen cds-tab", { hasText: "Board" }).first().click();
  check("the board groups rows by status", !!(await screenShows(/Not started[\s\S]*In progress[\s\S]*Done/)));
  if (shots) await page.screenshot({ path: join(shots, "native-notion-board.png"), fullPage: true });
  await page.locator("#screen cds-button", { hasText: "New row" }).first().click();
  await page.locator('#screen cds-modal cds-text-input[label="Name"] input').first().fill("Release notes in the docs");
  await page.locator("#screen cds-modal cds-modal-footer-button", { hasText: "Add" }).first().click();
  const rows = async () => JSON.stringify(await result("notion", "notion-query-data-sources", { data: { mode: "rows", data_source_url: "collection://9b0e4c2a-7d1f-4e8b-a3c5-000000000050" } }));
  check("New row adds a row to the data source", !!(await until(async () => (/Release notes in the docs/.test(await rows()) ? true : null))), (await screenText()).slice(0, 300));
  if (shots) await page.screenshot({ path: join(shots, "native-notion-row.png"), fullPage: true });

  await page.locator("#screen cds-search input").first().fill("postmortem");
  const node = (scope, label) => page.locator(`${scope} cds-tree-node[label="${label}"]`).count();
  check(
    "searching narrows the sidebar to matching pages",
    !!(await until(async () => ((await node("#screen", "Postmortem draft: posts API 500s")) > 0 && (await node("#screen", "Prod on-call rota")) === 0) || null)),
    await page.evaluate(() => [...document.querySelectorAll("#screen cds-tree-node")].map((n) => n.getAttribute("label")).join(", ")),
  );

  await chrome.go(page, "Widgets");
  for (const [name, pattern] of [
    ["NotionSearch", /Notion search/],
    ["NotionPage", /Edited/],
    ["NotionDatabase", /Launch tasks[\s\S]*Refund double PRO subscriptions/],
    ["NotionComments", /Notion comments/],
  ]) {
    await reveal(name);
    check(`the ${name} widget draws on the demo world`, !!(await shows(name, pattern)), (await text(name)).slice(0, 300));
    await shoot(name);
  }
  check("the NotionSearch widget lists recent pages as a tree", !!(await until(async () => (await node("#w-NotionSearch", "Release 1.4 checklist")) > 0 || null)));

  check("notion switches to live", !!(await use("notion", "live", "notion-search", { query: "Release" })));
  await reveal("NotionComments");
  await until(async () => (await page.locator('#w-NotionComments cds-text-input[placeholder="Add a comment"]').count()) > 0 || null);
  const field = page.locator('#w-NotionComments cds-text-input[placeholder="Add a comment"] input').first();
  await field.fill("Asked from a live widget");
  await field.press("Enter");
  const refused = (name) => page.locator(`#w-${name} cds-inline-notification[kind=error]`, { hasText: "did not happen" }).count();
  await consent("notion", "notion-create-comment", "Deny");
  await until(async () => (await refused("NotionComments")) > 0 || null);
  check("a denied comment shows as an error notification", (await refused("NotionComments")) > 0, (await text("NotionComments")).slice(0, 300));
  check("notion switches back to demo", !!(await use("notion", "demo", "notion-search", { query: "Release" })));
});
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

  await chrome.go(page, "Widgets");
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
    !!(await until(async () => ((await page.locator("#w-ConfluencePage cds-inline-notification[kind=error]").count()) > 0 ? true : null))),
    (await text("ConfluencePage")).slice(0, 200),
  );
  check("Confluence: back to demo", !!(await use("confluence", "demo", "getAccessibleAtlassianResources", {})));
});
// ── end Confluence

// ── Vercel
// A live changing call from a card: triggers it until its consent card is up (a widget rebuilt by the switch to live
// loses the first press), denies every card of that tool, and waits for the widget to show the refusal.
// Does a navigation until the screen shows its result and keeps showing it, so a late rebuild cannot undo it.
const steady = async (act, pattern) => {
  for (let attempt = 0; attempt < 4; attempt++) {
    await act();
    if (!(await screenShows(pattern, 8000))) continue;
    if (!(await until(async () => (pattern.test(await screenText()) ? null : true), 4000))) return true;
  }
  return false;
};
// Denies every consent card of an integration until none comes for a while, and closes the queue. A widget that
// calls a changing tool as it starts holds the widget host until its card is answered, so the cards come one by one.
const denyAll = async (integration, patience = 5000) => {
  const heading = new RegExp(`^Allow ${integration}\\.`);
  const asking = async () => {
    if (!(await page.locator("#queue").count())) await page.click("#queue-action").catch(() => {});
    return heading.test(await queueHeading()) ? true : null;
  };
  const { readFileSync } = await import("node:fs");
  const answered = () => readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split('"consent.answered"').length;
  let denied = 0;
  while (denied < 20 && (await until(asking, patience))) {
    const before = answered();
    await footer("Deny").click();
    denied++;
    await until(async () => (answered() > before ? true : null), 5000);
    await until(async () => ((await page.locator("#queue").count()) === 0 || !heading.test(await queueHeading()) ? true : null), 700);
  }
  await page.keyboard.press("Escape");
  await until(async () => ((await page.locator("#queue").count()) === 0 ? true : null), 5000);
  await until(async () => {
    await page.evaluate(() => document.querySelectorAll("#notices cds-toast-notification").forEach((toast) => toast.shadowRoot?.querySelector("button")?.click()));
    return (await page.locator("#notices cds-toast-notification[kind='error']").count()) === 0 ? true : null;
  }, 5000);
  return denied;
};
// After a switch to live: denies the cards that widgets raise as they start, round after round, until the rebuild
// has passed with no card left, so nothing holds the widget host.
const quietLive = async (integration) => {
  for (let round = 0; round < 10; round++) {
    const first = await denyAll(integration, 6000);
    await rebuilt();
    const second = await denyAll(integration, 2500);
    if (first + second === 0) return;
  }
};
const refused = async (name, integration, toolName, press, pattern) => {
  const heading = new RegExp(`^Allow ${integration}\\.${toolName}\\?`);
  const asking = async () => {
    if (!(await page.locator("#queue").count())) await page.click("#queue-action").catch(() => {});
    return heading.test(await queueHeading()) ? true : null;
  };
  await quietLive(integration);
  for (let attempt = 0; attempt < 4; attempt++) {
    await page.keyboard.press("Escape");
    await reveal(name);
    await press();
    if (!(await until(asking, 8000))) continue;
    await consent(integration, toolName, "Deny");
    await denyAll(integration, 1500);
    if (await shows(name, pattern, 8000)) return true;
  }
  return false;
};
block("vercel", async () => {
  const inScreen = (selector, text) => page.locator(`#screen ${selector}`, { hasText: text }).first();
  const modalButton = (label) => page.locator("#screen cds-modal[open] cds-modal-footer-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  await rebuilt();
  await screen("Vercel");
  check("vercel: the app lists the team's projects", !!(await screenShows(/taxonomy-storybook/)), (await screenText()).slice(0, 300));
  check("vercel: a project tile shows its production domain and commit", !!(await screenShows(/taxonomy\.dev[\s\S]*Release 1\.3\.2/)));
  await shoot("vercel-projects");
  await inScreen("cds-tab", /^\s*Deployments\s*$/).click();
  check("vercel: the team's deployments list the failed production build", !!(await screenShows(/dpl_9Kx2mT[\s\S]*Error[\s\S]*Production/)));
  check("vercel: the current production deployment is tagged", !!(await screenShows(/dpl_5Ft8iP[\s\S]*Current/)));
  await inScreen("cds-tab", /^\s*Projects\s*$/).click();
  check("vercel: a project page opens with a breadcrumb", await steady(() => inScreen("cds-clickable-tile", "nextjs").click(), /taxonomy-team\/taxonomy · nextjs[\s\S]*Taxonomy\s*\/?\s*taxonomy/), (await screenText()).slice(0, 300));
  check("vercel: the project page shows its production deployment", !!(await screenShows(/Production Deployment[\s\S]*dpl_5Ft8iP/)));
  await inScreen("cds-tab", /^\s*Domains\s*$/).click();
  check("vercel: domains say what they serve", !!(await screenShows(/www\.taxonomy\.dev[\s\S]*redirects to taxonomy\.dev[\s\S]*staging\.taxonomy\.dev[\s\S]*branch release\/1\.4/)));
  await inScreen("cds-tab", /^\s*Environment Variables\s*$/).click();
  check("vercel: STRIPE_PRO_PRICE_ID is set for preview only", await pagedShows("#screen", /STRIPE_PRO_PRICE_ID\s*No Production\s*Preview/), (await screenText()).match(/STRIPE_PRO_PRICE_ID.{0,60}/s)?.[0]);
  await shoot("vercel-env");
  await inScreen("cds-button", "Add Environment Variable").click();
  await page.waitForSelector("#screen cds-modal[open]", { timeout: 10000 });
  await page.locator("#screen cds-modal[open] cds-text-input input").nth(0).fill("STRIPE_PRO_PRICE_ID");
  await page.locator("#screen cds-modal[open] cds-text-input input").nth(1).fill("price_1PQtaxPRO1999m");
  await modalButton("Save").click();
  check("vercel: adding a variable reports success", !!(await screenShows(/Vercel accepted the change/)), (await screenText()).slice(0, 400));
  const envs = await result("vercel", "filter_project_envs", { idOrName: "taxonomy", teamId: "taxonomy-team" });
  check(
    "vercel: the variable now serves production",
    envs?.envs?.some((env) => env.key === "STRIPE_PRO_PRICE_ID" && env.target.includes("production")),
    JSON.stringify(envs?.envs?.filter((env) => env.key === "STRIPE_PRO_PRICE_ID")),
  );
  await inScreen("cds-tab", /^\s*Environment Variables\s*$/).click();
  check(
    "vercel: the table redraws with Production",
    await pagedShows("#screen", /STRIPE_PRO_PRICE_ID\s*Production\s*Preview/),
    (await screenText()).match(/STRIPE_PRO_PRICE_ID.{0,80}/gs)?.join(" | "),
  );
  await inScreen("cds-tab", /^\s*Deployments\s*$/).click();
  await inScreen("cds-link", "dpl_9Kx2mT").click();
  check("vercel: the deployment page shows the failure", !!(await screenShows(/Build failed[\s\S]*exited with 1/)));
  check("vercel: the build log names the missing variable", !!(await screenShows(/Invalid environment variables: \{ STRIPE_PRO_PRICE_ID/)));
  check("vercel: the deployment page has commit and duration", !!(await screenShows(/e3f81d2[\s\S]*Duration\s*29s/)));
  await shoot("vercel-deployment");
  await page.screenshot({ path: shots ? join(shots, "native-vercel-deployment-page.png") : join(project, "vercel.png") }).catch(() => {});
  await inScreen("cds-button", /^\s*Redeploy\s*$/).click();
  await page.waitForSelector("#screen cds-modal[open]", { timeout: 10000 });
  await modalButton("Continue").click();
  check("vercel: redeploy opens the new deployment building", !!(await screenShows(/dpl_\d+Rd9Kx[\s\S]*Building/)), (await screenText()).slice(0, 300));
  check("vercel: with the variable set the redeploy becomes ready", !!(await screenShows(/Ready[\s\S]*Domains[\s\S]*taxonomy\.dev/, 30000)), (await screenText()).slice(0, 500));
  const listed = await result("vercel", "list_deployments", { teamId: "taxonomy-team", projectId: "taxonomy", target: "production", limit: 1 });
  check("vercel: the redeploy is the newest production deployment", /Rd9Kx/.test(listed?.deployments?.[0]?.uid ?? ""), JSON.stringify(listed?.deployments?.[0]));
  const rollback = await tool("vercel", "request_rollback", { projectId: "prj_T4xN0my8Lw", deploymentId: "dpl_5Ft8iP", teamId: "taxonomy-team" });
  const back = await result("vercel", "get_deployment", { idOrUrl: "dpl_5Ft8iP", teamId: "taxonomy-team" });
  check("vercel: an instant rollback points production back", rollback.kind === "tool.answered" && back?.alias?.includes("taxonomy.dev"), JSON.stringify(back?.alias));
  await inScreen("cds-breadcrumb-link", /^\s*taxonomy\s*$/).click();
  check("vercel: the breadcrumb leads back to the project", !!(await screenShows(/Production Deployment[\s\S]*dpl_5Ft8iP/)));

  await chrome.go(page, "Widgets");
  for (const [name, pattern] of [
    ["VercelProjects", /taxonomy-storybook[\s\S]*ui\.taxonomy\.dev/],
    ["VercelDeployments", /dpl_9Kx2mT[\s\S]*Release 1\.4\.0-rc2/],
    ["VercelDeployment", /Build failed[\s\S]*STRIPE_PRO_PRICE_ID/],
    ["VercelEnv", /STRIPE_PRO_PRICE_ID/],
    ["VercelDomains", /staging\.taxonomy\.dev/],
  ]) {
    await reveal(name);
    check(`vercel: the ${name} card draws`, await pagedShows(`#w-${name}`, pattern), (await text(name)).slice(0, 1500));
    await shoot(name);
  }
  await screen("Deploys");
  check("vercel: the Deploys screen lists Vercel deployments", await pagedShows("#screen", /taxonomy: Release 1\.4\.0-rc2/), (await screenText()).slice(0, 600));

  check("vercel: live switch answers", !!(await use("vercel", "live", "list_teams")));
  await chrome.go(page, "Widgets");
  await reveal("VercelDeployments");
  await shows("VercelDeployments", /dpl_9Kx2mT/);
  check(
    "vercel: a denied redeploy shows the refusal",
    await refused("VercelDeployments", "vercel", "create_deployment", () => widget("VercelDeployments").locator("cds-button", { hasText: "Redeploy" }).first().click(), /was refused/),
    (await text("VercelDeployments")).slice(0, 300),
  );
  check("vercel: demo switch answers", !!(await use("vercel", "demo", "list_teams")));
});
// ── end Vercel

// ── Datadog
block("datadog", async () => {
  const button = (scope, label) => scope.locator("cds-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const tab = (scope, label) => scope.locator("cds-tab", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const big = (scope, label, value) => until(async () => ((await scope.locator(`cds-big-number[label="${label}"][value="${value}"]`).count()) > 0 ? true : null));
  const drafts = async () => (await result("datadog", "search_datadog_monitors", { query: "draft:true" }))?.monitors ?? [];
  await chrome.go(page, "Widgets");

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

  await until(async () => ((await chrome.offers(page, "Datadog")) ? true : null), 120000);
  await screen("Datadog");
  check("the Datadog screen names the alerting monitors", !!(await screenShows(/3 monitors alerting[\s\S]*api: Prisma P2022 errors/)), await screenText());
  check("the Monitors tab embeds the monitors", !!(await screenShows(/Clone as draft/)));
  await tab(page.locator("#screen"), "Logs").click();
  check("the Logs tab embeds the logs", !!(await screenShows(/Logs by service/)));
  await tab(page.locator("#screen"), "Dashboards").click();
  check("the Dashboards tab embeds a dashboard", !!(await screenShows(/Open in Datadog/)));
  if (shots) await page.screenshot({ path: join(shots, "native-DatadogApp.png") });

  await until(async () => ((await chrome.offers(page, "Metrics")) ? true : null), 120000);
  await screen("Metrics");
  check("Metrics reads Datadog series by the real tool", !!(await screenShows(/Datadog: error rate[\s\S]*trace\.next\.request\.errors/)), await screenText());
  await until(async () => ((await chrome.offers(page, "Incident")) ? true : null), 120000);
  await screen("Incident");
  check("Incident reads PagerDuty, Sentry and Datadog in the aligned shapes", !!(await screenShows(/api: 5xx on \/api\/posts[\s\S]*TAXONOMY-4F[\s\S]*app\/api\/posts\/route\.ts:23/)), await screenText());

  await chrome.go(page, "Widgets");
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
  await chrome.go(page, "Widgets");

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

  await until(async () => ((await chrome.offers(page, "PagerDuty")) ? true : null), 120000);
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

  await chrome.go(page, "Widgets");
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
  await chrome.go(page, "Widgets");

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

  await until(async () => ((await chrome.offers(page, "Grafana")) ? true : null), 120000);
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

  await until(async () => ((await chrome.offers(page, "Metrics")) ? true : null), 120000);
  await screen("Metrics");
  check("Metrics reads the starred Grafana dashboard's first panel", !!(await screenShows(/Grafana: Posts created per minute/)), await screenText());

  await chrome.go(page, "Widgets");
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
block("stripe", async () => {
  const accounts = await result("stripe", "list_available_accounts_or_orgs", {});
  const account = accounts?.accounts?.[0];
  check("list_available_accounts_or_orgs answers the account's stripe_context", !!account?.stripe_context && account.livemode === false, JSON.stringify(accounts));
  const read = (id, parameters = {}) =>
    result("stripe", "stripe_api_read", { stripe_api_operation_id: id, parameters, stripe_context: account.stripe_context, livemode: account.livemode });
  const balance = await read("GetBalance");
  check("stripe_api_read GetBalance answers Stripe's balance object", balance?.object === "balance" && balance.available?.[0]?.amount > 0, JSON.stringify(balance).slice(0, 200));
  const refused = (name) => page.locator(`#w-${name} cds-inline-notification[kind=error]`, { hasText: "did not happen" }).count();
  const link = (scope, label) => page.locator(`${scope} cds-link`, { hasText: label }).first();
  const button = (scope, label) => page.locator(`${scope} cds-button`, { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();

  await screen("Stripe");
  check("the Stripe home shows the balance and failed payments", !!(await screenShows(/Recent payments[\s\S]*Failed payments/)), (await screenText()).slice(0, 300));
  check("the home warns of customers with two live PRO subscriptions (TAX-138)", !!(await screenShows(/Grace Wu has 2 live subscriptions[\s\S]*Rita Patel has 2 live subscriptions/)));
  check("failed payments carry their failure reasons", !!(await screenShows(/card_declined · insufficient_funds[\s\S]*resource_missing/)));
  if (shots) await page.screenshot({ path: join(shots, "native-stripe-home.png"), fullPage: true });

  await button("#screen", "Payments").click();
  check("Payments lists every payment with its status", !!(await screenShows(/Failure reason[\s\S]*Taxonomy PRO monthly \(second subscription, TAX-138\)/)) && (await pagedShows("#screen", /Tom Becker/)));
  await button("#screen", "Customers").click();
  check("Customers lists the customers", !!(await screenShows(/Rita Patel[\s\S]*rita@paperplane\.blog/)));
  await link("#screen", "Rita Patel").click();
  check("a customer page shows their subscriptions and payments", !!(await screenShows(/More than one live subscription[\s\S]*Subscriptions[\s\S]*Payments/)));
  if (shots) await page.screenshot({ path: join(shots, "native-stripe-customer.png"), fullPage: true });

  await link("#screen", "$10.00").click();
  check("a payment page shows its details", !!(await screenShows(/Payment details[\s\S]*pi_3OdT1011/)), (await screenText()).slice(0, 300));
  await button("#screen", "Refund").click();
  await page.locator("#screen cds-modal cds-modal-footer-button", { hasText: "Refund" }).first().click();
  const refunds = async () => JSON.stringify(await read("GetRefunds", { payment_intent: "pi_3OdT1011" }));
  check("Refund refunds the duplicate payment in Stripe", !!(await until(async () => (/"amount":1000/.test(await refunds()) ? true : null))));
  check("the payment page shows the refund", !!(await screenShows(/Refunded/)));

  await link("#screen", "sub_1Tax03RitaB").click();
  check("a subscription page shows the plan and its period", !!(await screenShows(/Current period ends/)));
  await button("#screen", "Cancel now").click();
  await page.locator("#screen cds-modal cds-modal-footer-button", { hasText: "Cancel subscription" }).first().click();
  const subscription = async () => (await read("GetSubscriptionsSubscriptionExposedId", { id: "sub_1Tax03RitaB" }))?.status;
  check("Cancel now cancels the duplicate subscription in Stripe", !!(await until(async () => ((await subscription()) === "canceled" ? true : null))));
  check("the home no longer warns about Rita Patel", !!(await until(async () => {
    await button("#screen", "Home").click().catch(() => {});
    const shown = await screenText();
    return /Grace Wu has 2/.test(shown) && !/Rita Patel has 2/.test(shown) ? true : null;
  })));

  await chrome.go(page, "Widgets");
  for (const [name, pattern] of [
    ["StripeOverview", /Recent payments[\s\S]*Failed payments/],
    ["StripePayments", /Failure reason/],
    ["StripeCustomers", /Rita Patel/],
    ["StripeSubscriptions", /Grace Wu/],
  ]) {
    await reveal(name);
    check(`the ${name} widget draws on the demo world`, !!(await shows(name, pattern)), (await text(name)).slice(0, 300));
    await shoot(name);
  }

  await screen("Payments");
  check("the Payments screen reads the same Stripe tools", !!(await screenShows(/Stripe: payments[\s\S]*Sam Lee/)), (await screenText()).slice(0, 300));
  await chrome.go(page, "Widgets");

  check("stripe switches to live", !!(await use("stripe", "live", "list_available_accounts_or_orgs", {})));
  await reveal("StripeSubscriptions");
  await shows("StripeSubscriptions", /Grace Wu/);
  await link("#w-StripeSubscriptions", "PRO monthly").click();
  await shows("StripeSubscriptions", /Current period ends/);
  await button("#w-StripeSubscriptions", "Cancel at period end").click();
  await consent("stripe", "stripe_api_write", "Deny");
  await until(async () => (await refused("StripeSubscriptions")) > 0 || null);
  check("a denied change shows as an error notification", (await refused("StripeSubscriptions")) > 0, (await text("StripeSubscriptions")).slice(0, 300));
  check("stripe switches back to demo", !!(await use("stripe", "demo", "list_available_accounts_or_orgs", {})));
});
// ── end Stripe

// ── Postgres
block("postgres", async () => {
  const inScreen = (selector, text) => page.locator(`#screen ${selector}`, { hasText: text }).first();
  await rebuilt();
  await screen("Postgres");
  check("postgres: the app shows the server and its connections", !!(await screenShows(/PostgreSQL 16\.4[\s\S]*92 of 100 connections/)), (await screenText()).slice(0, 300));
  check("postgres: the tables list has rows and index use", !!(await screenShows(/_prisma_migrations[\s\S]*posts\s*7\s*8/)), (await screenText()).slice(0, 600));
  check("postgres: a table opens on its data with pagination", await steady(() => inScreen("cds-link", /^\s*posts\s*$/).click(), /Our 2027 writing roadmap[\s\S]*clp1maya00001/), (await screenText()).slice(0, 600));
  check("postgres: the grid counts the rows", !!(await screenShows(/7 columns · 8 rows/)));
  await page.locator("#screen cds-pagination").first().evaluate((el) => {
    el.page = 2;
    el.dispatchEvent(new CustomEvent("cds-pagination-changed-current", { bubbles: true, composed: true, detail: { page: 2 } }));
  });
  check("postgres: the next page reads the next rows", !!(await screenShows(/Untitled Post|Notes on server components|Paperplane: issue 41/)), (await screenText()).slice(0, 600));
  await inScreen("cds-tab", /^\s*Structure\s*$/).click();
  check("postgres: the structure shows author_id with its foreign key", !!(await screenShows(/author_id\s*text\s*NOT NULL[\s\S]*FK → users/)), (await screenText()).match(/author_id.{0,80}/s)?.[0]);
  await inScreen("cds-tab", /^\s*Indexes\s*$/).click();
  check("postgres: indexes include posts_author_id_idx", !!(await screenShows(/posts_author_id_idx[\s\S]*Index/)));
  await inScreen("cds-tab", /^\s*Relations\s*$/).click();
  check("postgres: relations show posts.author_id → users.id", !!(await screenShows(/posts\.author_id\s*→ users\.id/)));
  await shoot("postgres-table");
  if (shots) await page.screenshot({ path: join(shots, "native-postgres-table.png") });
  await inScreen("cds-breadcrumb-link", /PostgreSQL/).click();
  await inScreen("cds-tab", /^\s*SQL Editor\s*$/).click();
  const area = page.locator("#screen cds-textarea textarea").first();
  await area.fill('SELECT * FROM posts WHERE "authorId" = \'clp1maya00001\'');
  await area.press("ControlOrMeta+Enter");
  check("postgres: the pre-migration query fails like production", !!(await screenShows(/column \\?"authorId\\?" does not exist/)), (await screenText()).slice(0, 600));
  await area.fill("SELECT id, title, published FROM posts WHERE author_id = 'clp1maya00001'");
  await area.press("ControlOrMeta+Enter");
  check("postgres: the editor draws the result rows", !!(await screenShows(/Style guide for new writers/)));
  await inScreen("cds-button", /^\s*Explain\s*$/).click();
  check("postgres: explain uses the author_id index", !!(await screenShows(/Index Scan[\s\S]*posts_author_id_idx/)), (await screenText()).slice(-600));
  await area.fill("UPDATE posts SET published = true WHERE id = 'clp8x2k0a0003'");
  await area.press("ControlOrMeta+Enter");
  check("postgres: an update reports no rows", !!(await screenShows(/returned no rows/)));
  const published = await result("postgres", "list_tables", { table_names: "posts" });
  check("postgres: list_tables answers the toolbox shape", Array.isArray(published) && published[0]?.object_details?.columns?.length === 7, JSON.stringify(published)?.slice(0, 200));
  if (shots) await page.screenshot({ path: join(shots, "native-postgres-editor.png") });

  await chrome.go(page, "Widgets");
  for (const [name, pattern] of [
    ["PostgresSchema", /_prisma_migrations[\s\S]*posts/],
    ["PostgresTable", /Our 2027 writing roadmap|Release notes for Lumen 3\.2/],
    ["PostgresQuery", /SQL editor/],
  ]) {
    await reveal(name);
    check(`postgres: the ${name} card draws`, !!(await shows(name, pattern)), (await text(name)).slice(0, 600));
    await shoot(name);
  }

  await screen("Payments");
  check("postgres: the Payments screen groups a table by its categorical column", !!(await screenShows(/posts by published/)), (await screenText()).slice(-400));

  check("postgres: live switch answers", !!(await use("postgres", "live", "list_tables")));
  await chrome.go(page, "Widgets");
  await reveal("PostgresQuery");
  const live = page.locator("#w-PostgresQuery cds-textarea textarea").first();
  check(
    "postgres: a denied statement shows the refusal",
    await refused(
      "PostgresQuery",
      "postgres",
      "execute_sql",
      async () => {
        await live.fill("DELETE FROM sessions WHERE user_id = 'clp1kenj00005'");
        await live.press("ControlOrMeta+Enter");
      },
      /The statement failed/,
    ),
    (await text("PostgresQuery")).slice(0, 400),
  );
  await quietLive("postgres");
  check("postgres: demo switch answers", !!(await use("postgres", "demo", "list_tables")));
});
// ── end Postgres

// ── Kubernetes
block("kubernetes", async () => {
  const inScreen = (selector, text) => page.locator(`#screen ${selector}`, { hasText: text }).first();
  const modalButton = (label) => page.locator("#screen cds-modal[open] cds-modal-footer-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  await rebuilt();
  await screen("Kubernetes");
  check("kubernetes: the app opens on the project's namespace", !!(await screenShows(/Namespace taxonomy-prod · 8 pods/)), (await screenText()).slice(0, 300));
  check("kubernetes: workloads show the unavailable deployment", !!(await screenShows(/stripe-sync\s*0\/1/)), (await screenText()).slice(0, 600));
  await inScreen("cds-tab", /^\s*Pods\s*$/).click();
  check("kubernetes: pods show status and restarts", !!(await screenShows(/stripe-sync-7f6e5d4c3-x7k2p\s*0\/1[\s\S]*CrashLoopBackOff\s*11/)), (await screenText()).slice(0, 900));
  await inScreen("cds-tab", /^\s*Events\s*$/).click();
  check("kubernetes: events list the back-off warning", !!(await screenShows(/Warning\s*BackOff[\s\S]*Back-off restarting failed container/)));
  check(
    "kubernetes: the pod page explains the crash",
    await steady(async () => {
      await inScreen("cds-tab", /^\s*Pods\s*$/).click();
      await inScreen("cds-link", "stripe-sync-7f6e5d4c3-x7k2p").click();
    }, /CrashLoopBackOff[\s\S]*exit code 1[\s\S]*restarted 11 times/), (await screenText()).slice(0, 600));
  await inScreen("cds-tab", /^\s*Logs\s*$/).click();
  check("kubernetes: the pod log names the missing variable", !!(await screenShows(/Invalid environment variables: \{ STRIPE_PRO_PRICE_ID/)), (await screenText()).slice(-700));
  await inScreen("cds-tab", /^\s*Events\s*$/).click();
  check("kubernetes: the pod's events are its own", !!(await screenShows(/Scheduled[\s\S]*Successfully assigned taxonomy-prod\/stripe-sync/)));
  if (shots) await page.screenshot({ path: join(shots, "native-kubernetes-pod.png") });
  await inScreen("cds-button", /^\s*Delete pod\s*$/).click();
  await page.waitForSelector("#screen cds-modal[open]", { timeout: 10000 });
  await modalButton("Delete").click();
  check("kubernetes: deleting a pod returns to the namespace", !!(await screenShows(/The cluster accepted the change/)), (await screenText()).slice(0, 400));
  await inScreen("cds-tab", /^\s*Pods\s*$/).click();
  check("kubernetes: a fresh pod replaces the deleted one", !!(await until(async () => (/stripe-sync-7f6e5d4c3-(?!x7k2p)\w+\s*0\/1[\s\S]*?CrashLoopBackOff\s*0\s*40s/.test(await screenText()) ? true : null))), (await screenText()).slice(0, 900));
  await inScreen("cds-tab", /^\s*Workloads\s*$/).click();
  await inScreen("cds-link", /^\s*og-cache\s*$/).click();
  check("kubernetes: a deployment page shows replicas and image", !!(await screenShows(/2 ready of 2[\s\S]*ghcr\.io\/taxonomy-team\/og-cache:1\.3\.2/)), (await screenText()).slice(0, 600));
  await inScreen("cds-button", /^\s*Scale\s*$/).click();
  await page.waitForSelector("#screen cds-modal[open]", { timeout: 10000 });
  await page.locator("#screen cds-modal[open] cds-number-input").first().evaluate((el) => {
    el.value = "3";
    el.dispatchEvent(new CustomEvent("cds-number-input", { bubbles: true, composed: true, detail: { value: "3" } }));
  });
  await modalButton("Scale").click();
  check("kubernetes: scaling reads back three replicas", !!(await screenShows(/3 ready of 3/)), (await screenText()).slice(0, 600));
  const scale = await result("kubernetes", "resources_scale", { apiVersion: "apps/v1", kind: "Deployment", name: "og-cache", namespace: "taxonomy-prod" });
  check("kubernetes: resources_scale without a scale reads it", scale?.spec?.replicas === 3, JSON.stringify(scale));

  await chrome.go(page, "Widgets");
  for (const [name, pattern] of [
    ["KubernetesPods", /stripe-sync-7f6e5d4c3[\s\S]*CrashLoopBackOff/],
    ["KubernetesPod", /Namespace\s*taxonomy-prod[\s\S]*Image[\s\S]*Logs/],
    ["KubernetesWorkloads", /og-cache[\s\S]*3\/3/],
  ]) {
    await reveal(name);
    check(`kubernetes: the ${name} card draws`, !!(await shows(name, pattern)), (await text(name)).slice(0, 900));
    await shoot(name);
  }
  await screen("Cloud");
  check("kubernetes: the Cloud screen lists deployments", !!(await screenShows(/og-cache[\s\S]*taxonomy-prod/)), (await screenText()).slice(0, 400));

  check("kubernetes: live switch answers", !!(await use("kubernetes", "live", "namespaces_list")));
  await chrome.go(page, "Widgets");
  await reveal("KubernetesWorkloads");
  await shows("KubernetesWorkloads", /og-cache/);
  check(
    "kubernetes: a denied scale shows the refusal",
    await refused("KubernetesWorkloads", "kubernetes", "resources_scale", () => widget("KubernetesWorkloads").locator("cds-button", { hasText: "+" }).first().click(), /was refused/),
    (await text("KubernetesWorkloads")).slice(0, 300),
  );
  check("kubernetes: demo switch answers", !!(await use("kubernetes", "demo", "namespaces_list")));
});
// ── end Kubernetes

// ── Docker
block("docker", async () => {
  const inScreen = (selector, text) => page.locator(`#screen ${selector}`, { hasText: text }).first();
  await rebuilt();
  await screen("Docker");
  check("docker: the app counts running containers", !!(await screenShows(/5 of 6 containers running/)), (await screenText()).slice(0, 300));
  check("docker: containers show state and ports", !!(await screenShows(/taxonomy-web\s*taxonomy\/web:dev[\s\S]*exited \(1\)[\s\S]*postgres\s*postgres:16[\s\S]*running\s*5432->5432\/tcp/)), (await screenText()).slice(0, 700));
  await inScreen("cds-tab", /^\s*Images\s*$/).click();
  check("docker: images show size and users", !!(await screenShows(/taxonomy\/web:dev[\s\S]*486 MB\s*taxonomy-web/)), (await screenText()).slice(0, 700));
  check(
    "docker: a container page opens on its logs",
    await steady(async () => {
      await inScreen("cds-tab", /^\s*Containers\s*$/).click();
      await inScreen("cds-link", /^\s*taxonomy-web\s*$/).click();
    }, /Invalid environment variables: \{ STRIPE_PRO_PRICE_ID/),
    (await screenText()).slice(0, 500),
  );
  await inScreen("cds-tab", /^\s*Inspect\s*$/).click();
  check("docker: inspect shows the exit and the network", !!(await screenShows(/exited \(1\)[\s\S]*compose_default[\s\S]*Finished\s*2026-11-18 09:38/)), (await screenText()).slice(0, 700));
  if (shots) await page.screenshot({ path: join(shots, "native-docker-container.png") });
  await inScreen("cds-button", /^\s*Start\s*$/).click();
  check("docker: start brings the container up", !!(await screenShows(/Stop\s*Restart[\s\S]*Start taxonomy-web\s*Docker did it/)), (await screenText()).slice(0, 500));
  const up = await result("docker", "list_containers", {});
  check("docker: list_containers without all lists the six running", up?.result?.length === 6 && up.result[0].state.Running === true, JSON.stringify(up)?.slice(0, 200));
  await inScreen("cds-button", /^\s*Restart\s*$/).click();
  check("docker: restart stops and starts it", !!(await screenShows(/Restart taxonomy-web\s*Docker did it/)), (await screenText()).slice(0, 500));
  await inScreen("cds-button", /^\s*Stop\s*$/).click();
  check("docker: stop exits it", !!(await screenShows(/Start\s*Remove[\s\S]*Stop taxonomy-web\s*Docker did it/)));

  await chrome.go(page, "Widgets");
  for (const [name, pattern] of [
    ["DockerContainers", /taxonomy-web[\s\S]*exited[\s\S]*mailpit/],
    ["DockerLogs", /Invalid environment variables|webhook signing secret/],
    ["DockerImages", /6 images · 1283 MB/],
  ]) {
    await reveal(name);
    check(`docker: the ${name} card draws`, !!(await shows(name, pattern)), (await text(name)).slice(0, 600));
    await shoot(name);
  }

  check("docker: live switch answers", !!(await use("docker", "live", "list_containers")));
  check(
    "docker: a denied stop shows the refusal",
    await refused("DockerContainers", "docker", "stop_container", () => widget("DockerContainers").locator("cds-button", { hasText: "Stop" }).first().click(), /was refused/),
    (await text("DockerContainers")).slice(0, 300),
  );
  check("docker: demo switch answers", !!(await use("docker", "demo", "list_containers")));
});
// ── end Docker

// ── AWS
block("aws", async () => {
  const inScreen = (selector, text) => page.locator(`#screen ${selector}`, { hasText: text }).first();
  const modalButton = (label) => page.locator("#screen cds-modal[open] cds-modal-footer-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  await rebuilt();
  await screen("AWS");
  check("aws: the app names the account", !!(await screenShows(/Account 481516234211/)), (await screenText()).slice(0, 300));
  await inScreen("cds-tab", /^\s*EC2\s*$/).click();
  check("aws: EC2 lists instances with state", !!(await screenShows(/taxonomy-eks-node-1[\s\S]*t3\.large[\s\S]*running[\s\S]*taxonomy-meilisearch-standby[\s\S]*stopped/)), (await screenText()).slice(0, 900));
  check(
    "aws: starting an instance runs it",
    await steady(async () => {
      if (await page.locator("#screen cds-modal[open]").count()) return;
      await inScreen("cds-tab", /^\s*EC2\s*$/).click();
      await inScreen("cds-button", /^\s*Start\s*$/).click();
      await page.waitForSelector("#screen cds-modal[open]", { timeout: 5000 });
      await modalButton("Start").click();
    }, /Start taxonomy-meilisearch-standby\s*EC2 accepted the request/),
    (await screenText()).slice(0, 500),
  );
  const script = 'result = await call_boto3(service_name="ec2", operation_name="DescribeInstances", params={})\nresult';
  const described = await result("aws", "aws___run_script", { code: script });
  check(
    "aws: run_script answers boto3's DescribeInstances with the instance running",
    described?.return_value?.Reservations?.[0]?.Instances?.every((i) => i.State.Name === "running") && described?.api_calls?.[0]?.operation_name === "DescribeInstances",
    JSON.stringify(described)?.slice(0, 300),
  );
  await inScreen("cds-tab", /^\s*CloudWatch\s*$/).click();
  check("aws: CloudWatch lists the firing alarms", !!(await screenShows(/taxonomy-prod-rds-connections\s*ALARM[\s\S]*DatabaseConnections > 90/)), (await screenText()).slice(0, 900));
  check("aws: the alarm's metric is charted", (await page.locator("#screen x-chart").count()) > 0);
  if (shots) await page.screenshot({ path: join(shots, "native-aws-cloudwatch.png") });
  await inScreen("cds-tab", /^\s*Lambda\s*$/).click();
  check("aws: Lambda lists functions", !!(await screenShows(/taxonomy-prisma-migrate\s*nodejs20\.x\s*512 MB/)));
  await inScreen("cds-tab", /^\s*S3\s*$/).click();
  check("aws: S3 lists buckets", !!(await screenShows(/taxonomy-db-backups/)));

  await chrome.go(page, "Widgets");
  for (const [name, pattern] of [
    ["AwsInstances", /taxonomy-ci-runner[\s\S]*c6i\.xlarge/],
    ["AwsAlarms", /taxonomy-prod-rds-cpu[\s\S]*ALARM/],
  ]) {
    await reveal(name);
    check(`aws: the ${name} card draws`, !!(await shows(name, pattern)), (await text(name)).slice(0, 600));
    await shoot(name);
  }
  await screen("Cloud");
  check("aws: the Cloud screen shows instances and alarms", !!(await screenShows(/taxonomy-prod-rds-connections[\s\S]*taxonomy-eks-node-1/)), (await screenText()).slice(0, 600));

  check("aws: live switch answers", !!(await use("aws", "live", "aws___list_regions")));
  check("aws: on a live account even the inventory script waits for consent", await consent("aws", "aws___run_script", "Deny"));
  await quietLive("aws");
  await chrome.go(page, "Widgets");
  await reveal("AwsInstances");
  check("aws: a denied script shows the refusal", !!(await shows("AwsInstances", /script was refused/)), (await text("AwsInstances")).slice(0, 300));
  await quietLive("aws");
  check("aws: demo switch answers", !!(await use("aws", "demo", "aws___list_regions")));
});
// ── end AWS

// ── LaunchDarkly
block("launchdarkly", async () => {
  const projects = await result("launchdarkly", "get-projects", {});
  const projectKey = projects?.items?.[0]?.key;
  check("get-projects lists the project", !!projectKey, JSON.stringify(projects));
  const env = (await result("launchdarkly", "get-projects", { projectKey }))?.environments?.[0]?.key;
  check("get-projects with projectKey lists its environments", !!env);
  const flags = await result("launchdarkly", "get-flags", { projectKey, env });
  const autosave = flags?.items?.find((f) => /autosave/.test(f.key));
  check("get-flags summarises the flags of one environment", !!autosave && typeof autosave.on === "boolean", JSON.stringify(flags).slice(0, 300));
  const flag = () => result("launchdarkly", "get-flags", { projectKey, env, flagKey: autosave.key });
  const button = (scope, label) => page.locator(`${scope} cds-button`, { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const confirm = (scope) => page.locator(`${scope} cds-modal cds-modal-footer-button`, { hasText: "Confirm" }).first().click();
  const refused = (name) => page.locator(`#w-${name} cds-inline-notification[kind=error]`, { hasText: "did not happen" }).count();

  await screen("LaunchDarkly");
  check("the flags list shows every flag with its targeting state", !!(await screenShows(/Editor: autosave drafts[\s\S]*On[\s\S]*Posts: author_id fallback[\s\S]*Off/)), (await screenText()).slice(0, 300));
  if (shots) await page.screenshot({ path: join(shots, "native-launchdarkly-flags.png"), fullPage: true });
  await page.locator("#screen cds-link", { hasText: "Editor: autosave drafts" }).first().click();
  check("a flag page shows targets, rules and the default rule", !!(await screenShows(/Individual targets[\s\S]*user-lena[\s\S]*email endsWith @taxonomy\.dev[\s\S]*Default rule/)), (await screenText()).slice(0, 400));
  check("the flag page shows the flag's status across environments", !!(await screenShows(/Status across environments[\s\S]*production[\s\S]*staging/)));
  if (shots) await page.screenshot({ path: join(shots, "native-launchdarkly-flag.png"), fullPage: true });

  await button("#screen", "Set rollout").click();
  await page.locator("#screen cds-menu-item, #screen cds-overflow-menu-item", { hasText: /^\s*50%\s*$/ }).first().click();
  await confirm("#screen");
  check("Set rollout changes the default rule in LaunchDarkly", !!(await until(async () => ((await flag())?.fallthrough?.rollout?.variations?.[0]?.weight === 50000 ? true : null))), JSON.stringify((await flag())?.fallthrough));
  await button("#screen", "Turn targeting off").click();
  await confirm("#screen");
  check("Turn targeting off turns the flag off in LaunchDarkly", !!(await until(async () => ((await flag())?.on === false ? true : null))));
  await until(async () => (await button("#screen", "Turn targeting on").count()) > 0 || null);
  await button("#screen", "Turn targeting on").click();
  await confirm("#screen");
  check("Turn targeting on turns it back on", !!(await until(async () => ((await flag())?.on === true ? true : null))));

  await chrome.go(page, "Widgets");
  for (const [name, pattern] of [
    ["LaunchdarklyFlags", /Editor: autosave drafts/],
    ["LaunchdarklyFlag", /Default rule/],
  ]) {
    await reveal(name);
    check(`the ${name} widget draws on the demo world`, !!(await shows(name, pattern)), (await text(name)).slice(0, 300));
    await shoot(name);
  }

  await screen("Flags");
  check("the Flags screen reads the hosted LaunchDarkly tools", !!(await screenShows(/Editor: autosave drafts[\s\S]*TAX-128/)), (await screenText()).slice(0, 300));
  await chrome.go(page, "Widgets");

  check("launchdarkly switches to live", !!(await use("launchdarkly", "live", "get-projects", {})));
  await reveal("LaunchdarklyFlag");
  await until(async () => (await button("#w-LaunchdarklyFlag", "Turn targeting off").count()) > 0 || null);
  await button("#w-LaunchdarklyFlag", "Turn targeting off").click();
  await confirm("#w-LaunchdarklyFlag");
  await consent("launchdarkly", "toggle-flag", "Deny");
  check("a denied toggle shows as an error notification", !!(await until(async () => (await refused("LaunchdarklyFlag")) > 0 || null)), (await text("LaunchdarklyFlag")).slice(0, 300));
  check("launchdarkly switches back to demo", !!(await use("launchdarkly", "demo", "get-projects", {})));
});
// ── end LaunchDarkly

// ── PostHog
block("posthog", async () => {
  const insights = await result("posthog", "insights-list", {});
  const funnel = insights?.results?.find((i) => i.query?.source?.kind === "FunnelsQuery");
  check("insights-list answers saved insights with their query kind", !!funnel?.id, JSON.stringify(insights).slice(0, 300));
  const queried = await result("posthog", "insight-query", { insightId: String(funnel.id), output_format: "json" });
  check("insight-query answers a funnel's steps", queried?.results?.[0]?.count > 0 && queried.results[0].order === 0, JSON.stringify(queried).slice(0, 300));
  const flags = async () => (await result("posthog", "feature-flag-get-all", {}))?.results ?? [];
  const button = (scope, label) => page.locator(`${scope} cds-button`, { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  const refused = (name) => page.locator(`#w-${name} cds-inline-notification[kind=error]`, { hasText: "did not happen" }).count();

  await screen("PostHog");
  check("the insights list shows funnels and trends", !!(await screenShows(/Signup to first post[\s\S]*Funnel[\s\S]*Trends/)), (await screenText()).slice(0, 300));
  await page.locator("#screen cds-link", { hasText: funnel.name }).first().click();
  check("a funnel page shows its steps with conversion", !!(await screenShows(/Step[\s\S]*Conversion[\s\S]*Visited \/[\s\S]*100%[\s\S]*Upgraded to PRO/)), (await screenText()).slice(0, 400));
  check("the funnel is drawn as a chart", !!(await until(async () => (await page.locator("#screen x-chart, #screen .cds--cc--chart-wrapper, #screen [class*=chart]").count()) > 0 || null)));
  if (shots) await page.screenshot({ path: join(shots, "native-posthog-funnel.png"), fullPage: true });
  const trend = insights.results.find((i) => i.query?.source?.kind === "TrendsQuery");
  await page.locator("#screen cds-breadcrumb-link", { hasText: "Insights" }).first().click();
  await page.locator("#screen cds-link", { hasText: trend.name }).first().click();
  check("a trend page shows its latest, peak and lowest values", !!(await screenShows(/Last modified/)) && !!(await until(async () => (await page.locator("#screen cds-big-number, #screen [class*=big-number], #screen .cds--tile").count()) > 0 || null)));

  await button("#screen", "Feature flags").click();
  check("Feature flags lists the flags with their rollout", !!(await screenShows(/Editor autosave experiment[\s\S]*Enabled/)), (await screenText()).slice(0, 300));
  if (shots) await page.screenshot({ path: join(shots, "native-posthog-flags.png"), fullPage: true });
  const before = (await flags()).find((f) => f.active);
  await button("#screen", "Disable").click();
  check("Disable turns a flag off in PostHog", !!(await until(async () => ((await flags()).find((f) => f.id === before.id)?.active === false ? true : null))));
  check("the flag shows as disabled", !!(await screenShows(/Disabled[\s\S]*Enable/)));

  await chrome.go(page, "Widgets");
  for (const [name, pattern] of [
    ["PosthogInsights", /Signup to first post/],
    ["PosthogInsight", /Last modified/],
    ["PosthogFlags", /Editor autosave experiment/],
  ]) {
    await reveal(name);
    check(`the ${name} widget draws on the demo world`, !!(await shows(name, pattern)), (await text(name)).slice(0, 300));
    await shoot(name);
  }
  await screen("Metrics");
  check("the Metrics screen reads the funnel through insight-query", !!(await screenShows(/PostHog: Signup to first post/)), (await screenText()).slice(0, 300));
  await chrome.go(page, "Widgets");

  check("posthog switches to live", !!(await use("posthog", "live", "insights-list", {})));
  await reveal("PosthogFlags");
  await until(async () => (await button("#w-PosthogFlags", "Disable").count()) > 0 || null);
  await button("#w-PosthogFlags", "Disable").click();
  await consent("posthog", "feature-flag-disable", "Deny");
  check("a denied change shows as an error notification", !!(await until(async () => (await refused("PosthogFlags")) > 0 || null)), (await text("PosthogFlags")).slice(0, 300));
  check("posthog switches back to demo", !!(await use("posthog", "demo", "insights-list", {})));
});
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
  check("GitLab: merging an unapproved merge request is refused with a notification", !!(await until(async () => ((await page.locator("#screen cds-inline-notification[kind=error]", { hasText: "Merge !28" }).count()) > 0 ? true : null))));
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

  await chrome.go(page, "Widgets");
  for (const name of ["GitlabMergeRequests", "GitlabMergeRequest", "GitlabPipelines", "GitlabIssues"]) await reveal(name);
  check("GitLab: merge requests stand alone as a widget", !!(await shows("GitlabMergeRequests", /!31[\s\S]*!26/)));
  check("GitLab: a merge request stands alone with its changes and discussion", !!(await shows("GitlabMergeRequest", /!31 Terraform[\s\S]*Approved by Oleg[\s\S]*Changes[\s\S]*Discussion/)), (await text("GitlabMergeRequest")).slice(0, 200));
  check("GitLab: pipelines stand alone with jobs", !!(await shows("GitlabPipelines", /#5214[\s\S]*Jobs of #\d+[\s\S]*validate/)), (await text("GitlabPipelines")).slice(0, 200));
  check("GitLab: issues stand alone as a widget", !!(await shows("GitlabIssues", /Deploy job migrates before it builds[\s\S]*#17/)));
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
    !!(await until(async () => ((await page.locator("#w-GitlabIssues cds-inline-notification[kind=error]", { hasText: "#17 → closed" }).count()) > 0 ? true : null))),
    (await text("GitlabIssues")).slice(0, 200),
  );
  check("GitLab: a denied change leaves the issue open", (await item(17))?.state === "opened");
  check("GitLab: back to demo", !!(await use("gitlab", "demo", "list_projects", {})));
});
// ── end GitLab

// ── Google Drive, Gmail, Calendar
block("google", async () => {
  const click = (scope, tag, label) =>
    until(() =>
      page.evaluate(
        ({ scope, tag, label }) => {
          const found = [...document.querySelectorAll(`${scope} ${tag}`)].find((one) => one.textContent.trim() === label);
          found?.click();
          return !!found;
        },
        { scope, tag, label },
      ),
    );
  const fill = (scope, placeholder, value) => page.locator(`${scope} cds-text-input[placeholder="${placeholder}"] input`).first().fill(value);
  const submit = async (scope, placeholder, value) => {
    await fill(scope, placeholder, value);
    await page.locator(`${scope} cds-text-input[placeholder="${placeholder}"] input`).first().press("Enter");
  };
  const search = (scope, placeholder, value) => page.locator(`${scope} cds-search[placeholder="${placeholder}"] input`).first().fill(value);
  const hides = (name, pattern) => until(async () => (!pattern.test(await text(name)) ? true : null));

  await chrome.go(page, "Widgets");
  await reveal("GoogleDrive");
  check("drive: My Drive lists folders and files", !!(await shows("GoogleDrive", /My Drive[\s\S]*Release 1\.4[\s\S]*Taxonomy — signup funnel/)), await text("GoogleDrive"));
  check("drive: files inside folders stay out of the root", !/TAX-131: posts API logs/.test(await text("GoogleDrive")));
  await click("#w-GoogleDrive", "cds-link", "Release 1.4");
  check("drive: a folder opens with its files", !!(await shows("GoogleDrive", /Release 1\.4 rollout plan[\s\S]*TAX-131: posts API logs/)), await text("GoogleDrive"));
  await click("#w-GoogleDrive", "cds-link", "TAX-131: posts API logs");
  check("drive: a file shows its content and sharing", !!(await shows("GoogleDrive", /posts\.authorId[\s\S]*Shared with[\s\S]*Oleg\s+owner/)), await text("GoogleDrive"));
  await click("#w-GoogleDrive", "cds-button", "New file");
  await fill("#w-GoogleDrive", "Untitled document", "Go/no-go notes");
  await fill("#w-GoogleDrive", "What the document says", "TAX-131 fixed, TAX-138 in review");
  await click("#w-GoogleDrive", "cds-button", "Create");
  check("drive: a created file opens", !!(await shows("GoogleDrive", /Go\/no-go notes[\s\S]*TAX-131 fixed, TAX-138 in review/)), await text("GoogleDrive"));
  const made = await result("gdrive", "search_files", { query: "parentId = 'f1' and title contains 'Go/no-go'" });
  check("drive: the demo server keeps the new file in the open folder", (made?.files ?? []).length === 1, JSON.stringify(made));
  await search("#w-GoogleDrive", "Search in Drive", "autosave");
  check("drive: search reads file text", !!(await shows("GoogleDrive", /Results for “autosave”[\s\S]*Research: why writers lose drafts/)), await text("GoogleDrive"));
  await shoot("GoogleDrive");
  await reveal("GoogleDriveFile");
  check("drive: the file widget shows the latest file", !!(await shows("GoogleDriveFile", /Owner[\s\S]*Shared with/)), await text("GoogleDriveFile"));

  await reveal("GmailInbox");
  check("gmail: labels carry unread counts and the inbox lists threads", !!(await shows("GmailInbox", /Inbox\s+4[\s\S]*Charged twice for PRO[\s\S]*1\.4 rollout plan/)), await text("GmailInbox"));
  await click("#w-GmailInbox", "cds-link", "Re: Charged twice for PRO");
  check("gmail: a thread opens with every message", !!(await shows("GmailInbox", /can you refund one\?[\s\S]*Adding the two receipts/i)), await text("GmailInbox"));
  await click("#w-GmailInbox", "cds-button", "Mark read");
  check("gmail: marking read removes the label", !!(await shows("GmailInbox", /Mark unread/)), await text("GmailInbox"));
  const read = await result("gmail", "get_thread", { threadId: "t5" });
  check("gmail: the demo server dropped UNREAD", !JSON.stringify(read ?? "UNREAD").includes("UNREAD"), JSON.stringify(read).slice(0, 300));
  await submit("#w-GmailInbox", "Reply to Maya Chen (saved as a draft)", "Refunded the second subscription, sorry about that.");
  check("gmail: a reply is saved as a draft", !!(await shows("GmailInbox", /Reply draft: done/)), await text("GmailInbox"));
  await click("#w-GmailInbox", "cds-button", "Compose");
  check("gmail: compose says drafts are not sent", !!(await shows("GmailInbox", /no tool that sends/)), await text("GmailInbox"));
  await fill("#w-GmailInbox", "name@example.com, …", "team@taxonomy.dev");
  await fill("#w-GmailInbox", "Subject", "Go/no-go moved to 17:00");
  await fill("#w-GmailInbox", "Write the message", "See you there.");
  await click("#w-GmailInbox", "cds-button", "Save draft");
  check("gmail: drafts list both drafts", !!(await shows("GmailInbox", /Go\/no-go moved to 17:00/)) && /Re: Charged twice for PRO/.test(await text("GmailInbox")), await text("GmailInbox"));
  await search("#w-GmailInbox", "Search mail: words, from:, subject:, is:unread", "from:vercel");
  check("gmail: search understands from:", !!(await shows("GmailInbox", /Failed production deployment/)) && !!(await hides("GmailInbox", /1\.4 regression/)), await text("GmailInbox"));
  await shoot("GmailInbox");
  await reveal("GmailThread");
  check("gmail: the thread widget shows the starred conversation", !!(await shows("GmailThread", /Charged twice for PRO[\s\S]*Adding the two receipts/)), await text("GmailThread"));

  await reveal("GoogleCalendar");
  check("calendar: the day agenda shows the first day", !!(await shows("GoogleCalendar", /10:00–10:15[\s\S]*Taxonomy standup[\s\S]*Release 1\.4 go\/no-go/)), await text("GoogleCalendar"));
  check("calendar: other days stay out of the day agenda", !/Stripe live mode review/.test(await text("GoogleCalendar")));
  await click("#w-GoogleCalendar", "cds-content-switcher-item", "Week");
  check("calendar: the week agenda groups events by day", !!(await shows("GoogleCalendar", /2026-11-18[\s\S]*2026-11-19[\s\S]*Stripe live mode review[\s\S]*2026-11-20/)), await text("GoogleCalendar"));
  await click("#w-GoogleCalendar", "cds-link", "Stripe live mode review");
  check("calendar: an event page shows guests and the call link", !!(await shows("GoogleCalendar", /Organizer\s+Igor[\s\S]*Join the call[\s\S]*3 guests/)), await text("GoogleCalendar"));
  await click("#w-GoogleCalendar", "cds-button", "Yes");
  check("calendar: answering Yes is confirmed", !!(await shows("GoogleCalendar", /Answer accepted: done/)), await text("GoogleCalendar"));
  const answered = await result("calendar", "get_event", { eventId: "ev05" });
  check("calendar: the demo server keeps the answer", (answered?.attendees ?? []).some((guest) => guest.self && guest.responseStatus === "accepted"), JSON.stringify(answered).slice(0, 400));
  await click("#w-GoogleCalendar", "cds-button", "New event");
  await fill("#w-GoogleCalendar", "What it is about", "Posts API postmortem");
  await fill("#w-GoogleCalendar", "yyyy-mm-dd", "2026-11-19");
  await fill("#w-GoogleCalendar", "emails, comma separated", "igor@taxonomy.dev, oleg@taxonomy.dev");
  await click("#w-GoogleCalendar", "cds-button", "Create event");
  check("calendar: a created event opens with its guests", !!(await shows("GoogleCalendar", /Posts API postmortem[\s\S]*2026-11-19 12:00–12:30[\s\S]*3 guests/)), await text("GoogleCalendar"));
  await click("#w-GoogleCalendar", "cds-button", "Delete");
  await until(async () => ((await page.locator("#w-GoogleCalendar cds-modal[open]").count()) > 0 ? true : null));
  await click("#w-GoogleCalendar", "cds-modal-footer-button", "Delete");
  check("calendar: a deleted event leaves the agenda", !!(await hides("GoogleCalendar", /Posts API postmortem/)), await text("GoogleCalendar"));
  await shoot("GoogleCalendar");

  await screen("Google");
  check("google: the product screen holds Drive, Gmail and Calendar", !!(await screenShows(/Google Workspace[\s\S]*Drive[\s\S]*Gmail[\s\S]*Calendar[\s\S]*My Drive/)), await screenText());
  await chrome.go(page, "Widgets");

  const installs = () => {
    try {
      return Number(execFileSync("grep", ["-c", '"kind":"widget.installed","payload":{"widget":"GoogleCalendarEvent"', join(project, ".teaide/log/events.jsonl")], { encoding: "utf8" }));
    } catch {
      return 0;
    }
  };
  const before = installs();
  check("calendar: the live side answers", !!(await use("calendar", "live", "list_calendars", {})));
  await reveal("GoogleCalendarEvent");
  check(
    "calendar: the invitation widget is rebuilt on the live integration",
    !!(await until(async () => (installs() > before && /Where/.test(await text("GoogleCalendarEvent")) ? true : null), 60000)),
    await text("GoogleCalendarEvent"),
  );
  await click("#w-GoogleCalendarEvent", "cds-button", "Maybe");
  await consent("calendar", "respond_to_event", "Deny");
  check(
    "calendar: a denied answer shows as an error notification",
    !!(await until(async () => ((await page.locator("#w-GoogleCalendarEvent cds-inline-notification[kind=error]", { hasText: "Answer not sent" }).count()) > 0 ? true : null))),
    await text("GoogleCalendarEvent"),
  );
  check("calendar: back on the demo side", !!(await use("calendar", "demo", "list_calendars", {})));
});
// ── end Google Drive, Gmail, Calendar

// ── Figma
// ── end Figma

// ── Zoom, Discord
block("zoom-discord", async () => {
  const click = (scope, tag, label) =>
    until(() =>
      page.evaluate(
        ({ scope, tag, label }) => {
          const found = [...document.querySelectorAll(`${scope} ${tag}`)].find((one) => (one.getAttribute("label") ?? one.textContent.trim()) === label);
          found?.click();
          return !!found;
        },
        { scope, tag, label },
      ),
    );
  const search = (scope, placeholder, value) => page.locator(`${scope} cds-search[placeholder="${placeholder}"] input`).first().fill(value);
  const send = async (scope, placeholder, value) => {
    const input = page.locator(`${scope} cds-text-input[placeholder="${placeholder}"] input`).first();
    await input.fill(value);
    await input.press("Enter");
  };

  await chrome.go(page, "Widgets");
  await reveal("ZoomMeetings");
  check("zoom: meetings list upcoming and recorded ones", !!(await shows("ZoomMeetings", /Release 1\.4 go\/no-go[\s\S]*upcoming[\s\S]*Editor UX review[\s\S]*recorded/)), await text("ZoomMeetings"));
  check("zoom: the widget says scheduling has no tool", /only read meetings/.test(await text("ZoomMeetings")));
  await click("#w-ZoomMeetings", "cds-link", "Editor UX review");
  check("zoom: a recorded meeting's page has its AI summary and next steps", !!(await shows("ZoomMeetings", /AI summary[\s\S]*quiet toast[\s\S]*TAX-128[\s\S]*Play the recording/)), await text("ZoomMeetings"));
  await click("#w-ZoomMeetings", "cds-link", "Release 1.4 go/no-go");
  check("zoom: an upcoming meeting's page has its agenda and join link", !!(await shows("ZoomMeetings", /Agenda[\s\S]*TAX-131 and TAX-138[\s\S]*No summary yet[\s\S]*Join/)), await text("ZoomMeetings"));
  await search("#w-ZoomMeetings", "Search meetings by topic, agenda or summary", "migration");
  check("zoom: search reads summaries", !!(await until(async () => (/Sprint 21 retro/.test(await text("ZoomMeetings")) && !/1\.5 grooming/.test(await text("ZoomMeetings")) ? true : null))), await text("ZoomMeetings"));
  await shoot("ZoomMeetings");
  await reveal("ZoomRecordings");
  check("zoom: recordings open the newest with summary and transcript", !!(await shows("ZoomRecordings", /Editor UX review[\s\S]*Summary[\s\S]*Next steps[\s\S]*Transcript[\s\S]*closed the tab/)), await text("ZoomRecordings"));
  await click("#w-ZoomRecordings", "cds-link", "Sprint 21 retro");
  check("zoom: picking a recording shows its transcript", !!(await shows("ZoomRecordings", /gate them on the Vercel build status/)), await text("ZoomRecordings"));
  await shoot("ZoomRecordings");
  await screen("Zoom");
  check("zoom: the product screen holds meetings and recordings", !!(await screenShows(/Meetings[\s\S]*Recordings[\s\S]*Taxonomy standup/)), await screenText());

  await chrome.go(page, "Widgets");
  await reveal("DiscordChannels");
  check("discord: the server, its channels and the first channel's messages", !!(await shows("DiscordChannels", /Taxonomy community[\s\S]*7 members[\s\S]*#bugs[\s\S]*1\.4 ships on Friday[\s\S]*🎉 14/)), await text("DiscordChannels"));
  await click("#w-DiscordChannels", "cds-link", "#bugs");
  check("discord: picking a channel shows its messages oldest first", !!(await shows("DiscordChannels", /My posts list[\s\S]*charged twice for PRO[\s\S]*refund the second subscription/)), await text("DiscordChannels"));
  await send("#w-DiscordChannels", "Message #bugs", "The posts list is back, thanks for the reports");
  check("discord: a sent message lands in the channel", !!(await shows("DiscordChannels", /The posts list is back/)), await text("DiscordChannels"));
  await click("#w-DiscordChannels", "cds-menu-item", "React 👍");
  check("discord: a reaction is added", !!(await shows("DiscordChannels", /👍 1/)), await text("DiscordChannels"));
  const bugs = await result("discord", "discord_read_messages", { channelId: "1002" });
  check("discord: the demo server keeps the message and the reaction", /The posts list is back/.test(JSON.stringify(bugs)) && /👍/.test(JSON.stringify(bugs)), JSON.stringify(bugs).slice(0, 300));
  await click("#w-DiscordChannels", "cds-menu-item", "Delete message");
  await until(async () => ((await page.locator("#w-DiscordChannels cds-modal[open]").count()) > 0 ? true : null));
  await click("#w-DiscordChannels", "cds-modal-footer-button", "Delete");
  check("discord: a deleted message leaves the channel", !!(await until(async () => (!/My posts list on \/dashboard/.test(await text("DiscordChannels")) ? true : null))), await text("DiscordChannels"));
  await search("#w-DiscordChannels", "Search messages on the server", "autosave");
  check("discord: search covers every channel", !!(await shows("DiscordChannels", /Results for “autosave”[\s\S]*#ideas[\s\S]*Autosave please/)), await text("DiscordChannels"));
  await search("#w-DiscordChannels", "Search messages on the server", "");
  await shoot("DiscordChannels");
  await reveal("DiscordMembers");
  check("discord: members carry their roles", !!(await shows("DiscordMembers", /Anya \(Taxonomy\)[\s\S]*admin[\s\S]*sam_writes[\s\S]*pro/)), await text("DiscordMembers"));
  await screen("Discord");
  check("discord: the product screen holds channels and members", !!(await screenShows(/Channels[\s\S]*Members[\s\S]*Taxonomy community/)), await screenText());
  await chrome.go(page, "Widgets");

  const installs = () => {
    try {
      return Number(execFileSync("grep", ["-c", '"kind":"widget.installed","payload":{"widget":"DiscordChannels"', join(project, ".teaide/log/events.jsonl")], { encoding: "utf8" }));
    } catch {
      return 0;
    }
  };
  const before = installs();
  check("discord: the live side answers", !!(await use("discord", "live", "discord_list_servers", {})));
  await reveal("DiscordChannels");
  check(
    "discord: the widget is rebuilt on the live integration",
    !!(await until(async () => (installs() > before && /1\.4 ships on Friday/.test(await text("DiscordChannels")) ? true : null), 60000)),
  );
  await send("#w-DiscordChannels", "Message #announcements", "Posting from a live widget");
  await consent("discord", "discord_send", "Deny");
  check(
    "discord: a denied message shows as an error notification",
    !!(await until(async () => ((await page.locator("#w-DiscordChannels cds-inline-notification[kind=error]", { hasText: "Discord did not do it" }).count()) > 0 ? true : null))),
    await text("DiscordChannels"),
  );
  check("discord: back on the demo side", !!(await use("discord", "demo", "discord_list_servers", {})));
});
// ── end Zoom, Discord

// ── Cross-product
block("cross", async () => {
  const sites = await result("jira", "getAccessibleAtlassianResources", {});
  const cloudId = sites?.[0]?.id;
  const status = async (key) => (await result("jira", "getJiraIssue", { cloudId, issueIdOrKey: key }))?.fields?.status?.name;
  const seen = (pattern, timeout = 30000) =>
    until(async () => {
      await widget("IssueTrail").scrollIntoViewIfNeeded().catch(() => {});
      return pattern.test(await text("IssueTrail")) ? true : null;
    }, timeout);
  await chrome.go(page, "Widgets");
  await reveal("IssueTrail");
  check(
    "IssueTrail joins the newest Sentry issue that links a ticket, the Jira ticket and the Slack thread that names it",
    !!(await seen(/TAXONOMY-4[FG][\s\S]*TAX-131[\s\S]*Thread in #taxonomy-dev/, 60000)),
    (await text("IssueTrail")).slice(0, 400),
  );
  const shown = (await text("IssueTrail")).match(/TAXONOMY-4[FG]/)?.[0];
  check("IssueTrail shows the thread's replies", !!(await seen(/Is it every post or only the dashboard list\?/)), (await text("IssueTrail")).slice(0, 600));
  await shoot("IssueTrail");
  await widget("IssueTrail")
    .locator("cds-dropdown")
    .first()
    .evaluate((element) => element.dispatchEvent(new CustomEvent("cds-dropdown-selected", { detail: { item: { value: "In Review" } }, bubbles: true })));
  check("IssueTrail transitions the Jira ticket", !!(await until(async () => ((await status("TAX-131")) === "In Review" ? true : null))));
  const area = widget("IssueTrail").locator("cds-textarea textarea, cds-textarea").first();
  await area.click();
  await page.keyboard.type("TAX-131 is in review: the redeploy with STRIPE_PRO_PRICE_ID is out");
  await page.keyboard.press("Meta+Enter");
  check("IssueTrail replies in the Slack thread", !!(await seen(/the redeploy with STRIPE_PRO_PRICE_ID is out/)), (await text("IssueTrail")).slice(0, 600));
  await widget("IssueTrail").locator("cds-link", { hasText: /route\.ts:\d+/ }).first().click();
  check(
    "IssueTrail opens the crashing frame in Code",
    !!(await until(async () => (/^app\/api\/posts\/.*route\.ts$/.test((await page.evaluate(() => (document.querySelector(".code-group-focused #code-tabs") ?? document.querySelector("#code-tabs"))?.getAttribute("value"))) ?? "") ? true : null), 15000)),
  );
  await chrome.go(page, "Widgets");
  await reveal("IssueTrail");
  await seen(/Resolve/);
  await widget("IssueTrail").locator("cds-button", { hasText: /^\s*Resolve\s*$/ }).first().click();
  check(
    "IssueTrail resolves the Sentry issue",
    !!(await until(async () => ((await result("sentry", "get_issue_details", { organizationSlug: "taxonomy", issueId: shown }))?.issue?.status === "resolved" ? true : null))),
    String(shown),
  );
  check("cross: Slack on the live side", !!(await use("slack", "live", "slack_search_channels", { query: "" })));
  await reveal("IssueTrail");
  await seen(/Thread in #taxonomy-dev/, 60000);
  await widget("IssueTrail").locator("cds-textarea textarea, cds-textarea").first().click();
  await page.keyboard.type("Posting from a live widget");
  await page.keyboard.press("Meta+Enter");
  await consent("slack", "slack_send_message", "Deny");
  check(
    "cross: a denied reply shows as an error notification",
    !!(await until(async () => ((await page.locator("#w-IssueTrail cds-inline-notification[kind=error]", { hasText: "was not done" }).count()) > 0 ? true : null))),
    (await text("IssueTrail")).slice(0, 300),
  );
  check("cross: Slack back on the demo side", !!(await use("slack", "demo", "slack_search_channels", { query: "" })));
});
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
    console.error(String(error?.stack ?? error));
    if (shots) await page.screenshot({ path: join(shots, `native-stopped-${name}.png`) }).catch(() => {});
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
