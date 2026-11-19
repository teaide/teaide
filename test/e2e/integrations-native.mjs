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
// ── end Sentry

// ── Notion
// ── end Notion

// ── Confluence
// ── end Confluence

// ── Vercel
// A live changing call from a card: triggers it until its consent card is up (a widget rebuilt by the switch to live
// loses the first press), denies every card of that tool, and waits for the widget to show the refusal.
// A switch of an integration rebuilds every widget, one after another, which resets their state: the rebuild has
// passed when the core's log has installed no widget for a while.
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
// Does a navigation until the screen shows its result and keeps showing it, so a late rebuild cannot undo it.
const steady = async (act, pattern) => {
  for (let attempt = 0; attempt < 4; attempt++) {
    await act();
    if (!(await screenShows(pattern, 8000))) continue;
    if (!(await until(async () => (pattern.test(await screenText()) ? null : true), 4000))) return true;
  }
  return false;
};
const refused = async (name, integration, toolName, press, pattern) => {
  const heading = new RegExp(`^Allow ${integration}\\.${toolName}\\?`);
  const asking = async () => {
    if (!(await page.locator("#queue").count())) await page.click("#queue-action").catch(() => {});
    return heading.test(await queueHeading()) ? true : null;
  };
  await rebuilt();
  for (let attempt = 0; attempt < 4; attempt++) {
    await page.keyboard.press("Escape");
    await reveal(name);
    await press();
    if (!(await until(asking, 8000))) continue;
    await consent(integration, toolName, "Deny");
    for (let more = 0; more < 8 && (await until(asking, 1500)); more++) {
      await footer("Deny").click();
      await page.keyboard.press("Escape");
    }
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
  check("vercel: STRIPE_PRO_PRICE_ID is set for preview only", !!(await screenShows(/STRIPE_PRO_PRICE_ID\s*No Production\s*Preview/)), (await screenText()).match(/STRIPE_PRO_PRICE_ID.{0,60}/s)?.[0]);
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
    !!(await screenShows(/STRIPE_PRO_PRICE_ID\s*Production\s*Preview/)),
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

  await cards();
  for (const [name, pattern] of [
    ["VercelProjects", /taxonomy-storybook[\s\S]*ui\.taxonomy\.dev/],
    ["VercelDeployments", /dpl_9Kx2mT[\s\S]*Release 1\.4\.0-rc2/],
    ["VercelDeployment", /Build failed[\s\S]*STRIPE_PRO_PRICE_ID/],
    ["VercelEnv", /STRIPE_PRO_PRICE_ID/],
    ["VercelDomains", /staging\.taxonomy\.dev/],
  ]) {
    await reveal(name);
    check(`vercel: the ${name} card draws`, !!(await shows(name, pattern)), (await text(name)).slice(0, 1500));
    await shoot(name);
  }
  await screen("Deploys");
  check("vercel: the Deploys screen lists Vercel deployments", !!(await screenShows(/taxonomy: Release 1\.4\.0-rc2/)), (await screenText()).slice(0, 600));

  check("vercel: live switch answers", !!(await use("vercel", "live", "list_teams")));
  await cards();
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
// ── end Datadog

// ── PagerDuty
// ── end PagerDuty

// ── Grafana
// ── end Grafana

// ── Stripe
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

  await cards();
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
  await cards();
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
  check("kubernetes: the pod log names the missing variable", !!(await screenShows(/Invalid environment variables: \{ STRIPE_PRO_PRICE_ID/)));
  await inScreen("cds-tab", /^\s*Events\s*$/).click();
  check("kubernetes: the pod's events are its own", !!(await screenShows(/Scheduled[\s\S]*Successfully assigned taxonomy-prod\/stripe-sync/)));
  if (shots) await page.screenshot({ path: join(shots, "native-kubernetes-pod.png") });
  await inScreen("cds-button", /^\s*Delete pod\s*$/).click();
  await page.waitForSelector("#screen cds-modal[open]", { timeout: 10000 });
  await modalButton("Delete").click();
  check("kubernetes: deleting a pod returns to the namespace", !!(await screenShows(/The cluster accepted the change/)), (await screenText()).slice(0, 400));
  await inScreen("cds-tab", /^\s*Pods\s*$/).click();
  check("kubernetes: a fresh pod replaces the deleted one", !!(await until(async () => (/stripe-sync-7f6e5d4c3-(?!x7k2p)\w+\s*0\/1/.test(await screenText()) && !/stripe-sync-7f6e5d4c3-x7k2p/.test(await screenText()) ? true : null))), (await screenText()).slice(0, 900));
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

  await cards();
  for (const [name, pattern] of [
    ["KubernetesPods", /stripe-sync-7f6e5d4c3[\s\S]*CrashLoopBackOff/],
    ["KubernetesPod", /CrashLoopBackOff[\s\S]*STRIPE_PRO_PRICE_ID/],
    ["KubernetesWorkloads", /og-cache[\s\S]*3\/3/],
  ]) {
    await reveal(name);
    check(`kubernetes: the ${name} card draws`, !!(await shows(name, pattern)), (await text(name)).slice(0, 900));
    await shoot(name);
  }
  await screen("Cloud");
  check("kubernetes: the Cloud screen lists deployments", !!(await screenShows(/og-cache[\s\S]*taxonomy-prod/)), (await screenText()).slice(0, 400));

  check("kubernetes: live switch answers", !!(await use("kubernetes", "live", "namespaces_list")));
  await cards();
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
  check("docker: containers show state and ports", !!(await screenShows(/taxonomy-web\s*taxonomy\/web:dev[\s\S]*exited \(1\)[\s\S]*postgres\s*postgres:16[\s\S]*running\s*0\.0\.0\.0:5432->5432\/tcp/)), (await screenText()).slice(0, 700));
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
  check("docker: start brings the container up", !!(await screenShows(/Start taxonomy-web[\s\S]*Stop[\s\S]*Restart/)), (await screenText()).slice(0, 500));
  const up = await result("docker", "list_containers", {});
  check("docker: list_containers without all lists the six running", up?.result?.length === 6 && up.result[0].state.Running === true, JSON.stringify(up)?.slice(0, 200));
  await inScreen("cds-button", /^\s*Restart\s*$/).click();
  check("docker: restart stops and starts it", !!(await screenShows(/Restart taxonomy-web\s*Docker did it/)), (await screenText()).slice(0, 500));
  await inScreen("cds-button", /^\s*Stop\s*$/).click();
  check("docker: stop exits it", !!(await screenShows(/Stop taxonomy-web[\s\S]*Start/)));

  await cards();
  for (const [name, pattern] of [
    ["DockerContainers", /taxonomy-web[\s\S]*exited[\s\S]*mailpit/],
    ["DockerLogs", /stripe-cli|taxonomy-web/],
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
  check("aws: EC2 lists instances with state", !!(await screenShows(/taxonomy-eks-node-1[\s\S]*t3\.large[\s\S]*running[\s\S]*taxonomy-meilisearch-standby[\s\S]*stopped/)), (await screenText()).slice(0, 900));
  check(
    "aws: starting an instance runs it",
    await steady(async () => {
      if (await page.locator("#screen cds-modal[open]").count()) return;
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

  await cards();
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
  await rebuilt();
  await cards();
  await reveal("AwsInstances");
  check("aws: on a live account even the inventory script waits for consent", await consent("aws", "aws___run_script", "Deny"));
  for (let more = 0; more < 8 && /^Allow aws\.aws___run_script\?/.test(await queueHeading()); more++) {
    await footer("Deny").click();
    await page.keyboard.press("Escape");
  }
  check("aws: a denied script shows the refusal", !!(await shows("AwsInstances", /script was refused/)), (await text("AwsInstances")).slice(0, 300));
  check("aws: demo switch answers", !!(await use("aws", "demo", "aws___list_regions")));
});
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
