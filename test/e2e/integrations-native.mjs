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

  await cards();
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
    !!(await until(async () => ((await page.locator("#w-SlackChannel .cds--inline-notification--error", { hasText: "Not sent" }).count()) > 0 ? true : null))),
    await text("SlackChannel"),
  );
  check("slack: back on the demo side", !!(await use("slack", "demo", "slack_search_channels", { query: "" })));
});
// ── end Slack

// ── Sentry
// ── end Sentry

// ── Notion
// ── end Notion

// ── Confluence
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

  await cards();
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
  await cards();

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
    !!(await until(async () => ((await page.locator("#w-GoogleCalendarEvent .cds--inline-notification--error", { hasText: "Answer not sent" }).count()) > 0 ? true : null))),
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

  await cards();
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

  await cards();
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
  await cards();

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
    !!(await until(async () => ((await page.locator("#w-DiscordChannels .cds--inline-notification--error", { hasText: "Discord did not do it" }).count()) > 0 ? true : null))),
    await text("DiscordChannels"),
  );
  check("discord: back on the demo side", !!(await use("discord", "demo", "discord_list_servers", {})));
});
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
