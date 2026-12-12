// The geometry gate (docs/design/DESIGN.md §14, "Laws"): every surface the shell can show, opened one after another at
// 390, 768, 1024 and 1440 px (the workbench forced, as narrow.mjs does; one page per width) and measured against the
// checkable rules of the Carbon rulebook (docs/design/carbon/) that a DOM measurement decides: carbon-rules.mjs, plus
// the geometry probe (geometry-probe.mjs) on each surface's pane. Every finding is filed under its rule id.
// The surfaces: the header, every view of the rail, the project, branch and layout menus and the workspace switcher,
// the palette, the notifications, the agent pane with a question card, the review screen, the review queue with an app's
// install consent card, a decision toast, Invite a person, the IDE Store and an app's page, the project switcher, Connect
// to a machine, Pair a phone, Set up a model, the Widgets gallery with a widget that builds, one that waits for an
// integration and one that fails to build, a widget in a tab, a project widget's consent pending at the control that
// asked (D103); then in Live tiles the start (launcher) screen, All apps, a full-screen tile and the Integrations widget
// full screen. The agents run on a replay script (no model).
// A ratchet like shell/law0: surfaces.baseline holds the violation count per rule, surface and width, and the run
// fails when a count rises or a surface does not open. Each surface's root is also run through IBM's Equal Access
// accessibility checker (accessibility-checker-engine, Apache-2.0, the IBM_Accessibility ruleset), whose violations
// per rule have their own ratchet, accessibility.baseline; its potential violations (each one a person must confirm,
// and a panel's timing moves them) are counted in the JSON only. `--lower` writes the counts of this run into the baseline (it
// refuses while one rose); a subset run keeps the other entries.
// Usage: node surfaces.mjs [build dir] [contact sheet dir] [--lower]. The contact sheet dir receives a jpg of every
// surface at each width and index.html, grouped by surface with its counts and top rule ids. SURFACES_ONLY=<name,...>
// a subset of the surfaces ("views" for the rail), SURFACES_WIDTHS=<w,...> other widths, SURFACES_ALL=1 every finding,
// SURFACES_JSON=<file> every surface's findings as JSON.
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start, widgetSource } from "./harness.mjs";
import { probe } from "./geometry-probe.mjs";
import { audit, probeRule, rules } from "./carbon-rules.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const [buildArg, sheet] = process.argv.slice(2).filter((arg) => !arg.startsWith("--"));
const build = resolve(buildArg || join(root, "_build/default"));
const lowering = process.argv.includes("--lower") ? "lower" : "check";
// A surface new to the sweep enters the accessibility baseline at its first counts, once: `--lower --admit=<name,...>`
// takes these surfaces' violations (Carbon's own shadow DOM, which a widget cannot reach) as their starting counts, and
// only while the baseline holds no line of theirs; the geometry baseline admits nothing
const admitted = new Set((process.argv.find((arg) => arg.startsWith("--admit=")) ?? "--admit=").slice("--admit=".length).split(",").filter(Boolean));
const baselineFile = join(here, "surfaces.baseline");
const aceSource = `${readFileSync(join(here, "node_modules/accessibility-checker-engine/ace.js"), "utf8")}\n;window.ace = ace;`;
if (sheet) mkdirSync(sheet, { recursive: true });
const only = (process.env.SURFACES_ONLY ?? "").split(",").filter(Boolean);
const widths = (process.env.SURFACES_WIDTHS ?? "390,768,1024,1440").split(",").map(Number);
const quoted = process.env.SURFACES_ALL === "1" ? Infinity : 4;
const wanted = (name) => only.length === 0 || only.includes(name);

const project = mkdtempSync(join(tmpdir(), "teaide-surfaces-"));
const git = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
git("init", "-q", "-b", "main");
git("config", "user.name", "Tester");
git("config", "user.email", "tester@example.com");
writeFileSync(join(project, ".git/info/exclude"), "widgets/Flip.elm\n", { flag: "a" });
writeFileSync(join(project, "README.md"), "# Report\n\nExports the monthly report as CSV.\n");
mkdirSync(join(project, "src"));
writeFileSync(join(project, "src/report.ml"), 'let rows = [ ("January", 12); ("February", 9) ]\n');
mkdirSync(join(project, "widgets"));
writeFileSync(join(project, "widgets/Sprint.elm"), widgetSource(root, "10-Sprint.elm"));
writeFileSync(join(project, "widgets/JiraBoard.elm"), widgetSource(root, "101-JiraBoard.elm"));
writeFileSync(join(project, "widgets/Broken.elm"), "module Broken exposing (widget)\n\nwidget = this is not Elm\n");
for (const fixture of ["Primitives.elm", "Generator.elm"]) cpSync(join(here, "widgets", fixture), join(project, "widgets", fixture));
git("add", "-A");
git("commit", "-qm", "Start");
writeFileSync(join(project, "src/report.ml"), 'let rows = [ ("January", 12); ("February", 9); ("March", 14) ]\n');
mkdirSync(join(project, ".teaide"), { recursive: true });
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
const program = (lines, imports) => ["```elm", "module Main exposing (main)", "", "import Agent exposing (..)", ...imports.map((name) => `import ${name}`), "", "", "main : Task String String", "main =", ...lines, "```"];
const turns = {
  goals: [
    {
      goal: "tidy the report",
      planner: [
        { reply: ["Reading the README first.", "", ...program(['    read "README.md"', '        |> mapErr (\\_ -> "no file")', '        |> map (\\_ -> "read")'], [])], input: 600, output: 50 },
        {
          reply: ["Two parts.", "", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Tidy the report", brief: "Tidy src/report.ml" }, { title: "Note the schedule", brief: "Add a line about the schedule to README.md" }], split: "The report and the README are separate files; neither waits for the other." }), "```"],
          input: 700,
          output: 60,
        },
      ],
      parts: [
        {
          part: "src/report.ml",
          turns: [
            { reply: ["Asking first.", "", ...program(['    Person.ask "Should the report keep the months in calendar order?"', '        [ "Calendar order", "By count" ]', '        |> mapErr (\\_ -> "nobody answered")'], ["Person"])], input: 1200, output: 160 },
            { reply: ["Done."], input: 1400, output: 40 },
          ],
        },
        {
          part: "README.md",
          turns: [
            { reply: ["Adding the line.", "", ...program([`    shell ${JSON.stringify("printf '\\nRuns on the first day of each month.\\n' >> README.md")}`, '        |> map (\\_ -> "changed")'], [])], input: 1200, output: 160 },
            { reply: ["README.md says when the report runs."], input: 1400, output: 40 },
          ],
        },
      ],
    },
  ],
  questions: [],
  threads: [],
  widgets: [],
};
writeFileSync(join(project, ".teaide/turns.json"), JSON.stringify(turns));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(project, ".teaide/turns.json") }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ edits: "ask_before_changes" }));
const store = join(project, ".teaide/store");
cpSync(join(root, "examples/store"), store, { recursive: true });
mkdirSync(join(process.env.TEAIDE_CONFIG, "workspace"), { recursive: true });
// A person's layer with one layout, "Sweep dock": the widget sweep (Primitives) alone in a 20 rem left dock, the narrowest that holds a Carbon date picker (18 rem) and its gutters
writeFileSync(
  join(process.env.TEAIDE_CONFIG, "workspace/SweepDock.elm"),
  `module SweepDock exposing (layer)

import Desktop exposing (Center(..), Mark(..), Shows(..))
import Layer
import Widget


layer : Layer.Layer msg
layer =
    Layer.make "SweepDock"
        (\\_ desktop ->
            Layer.withLayout
                { name = "Sweep dock", frame = { rail = [ "sweep-dock" ], foot = [], left = Desktop.dock 320 [ "sweep-dock" ], right = Desktop.dock 400 [], bottom = Desktop.dock 280 [], center = Documents [] } }
                { desktop | views = desktop.views ++ [ { id = "sweep-dock", title = "Primitives", icon = Widget.DashboardIcon, mark = Unmarked, shows = WidgetNamed "Primitives" } ] }
        )
`,
);
writeFileSync(join(process.env.TEAIDE_CONFIG, "workspace/settings.json"), JSON.stringify({ "store.sources": [{ name: "examples", at: store, key: "ed25519:JyZrqD5aPk5J3uDj_6msy-yIv0B-XYOGtxCD0PL8794" }] }));

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_NAME: "Dev", TEAIDE_KEY_STORE: "file" },
});
process.on("uncaughtException", (error) => {
  console.error(error);
  child.kill("SIGTERM");
  process.exit(1);
});
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
const address = (workspace, layout = "Code") => {
  const at = new URL(url);
  at.searchParams.set("workspace", workspace);
  if (workspace === "classic-ide") at.searchParams.set("layout", layout);
  at.searchParams.set("arrangement", "workbench");
  return at.toString();
};
const browser = await chromium.launch({ channel: "chrome", headless: true });

const frames = (page) => page.evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))));
const settled = (page, fn, arg, timeout = 10000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const visible = (page, selector) => page.locator(selector).first().isVisible().catch(() => false);
const hush = async (page) => {
  for (let tries = 0; tries < 10; tries++) {
    const closes = await page.locator("#notices cds-actionable-notification .cds--actionable-notification__close-button").all();
    if (closes.length === 0) break;
    for (const close of closes) await close.click({ timeout: 2000 }).catch(() => null);
    await frames(page);
  }
};
const escape = async (page) => {
  await page.mouse.move(page.viewportSize().width / 2, page.viewportSize().height / 2);
  if (await visible(page, ".st-apps")) await page.locator("[data-apps-close]").click();
  for (let tries = 0; tries < 3 && (await page.evaluate(() => [...document.querySelectorAll("cds-modal[open], #finder, cds-header-menu[expanded], .invite-modal[open], cds-menu-button[open], .st-apps")].some((open) => open.checkVisibility()))); tries++) {
    await page.keyboard.press("Escape");
    await frames(page);
  }
  if (await page.evaluate(() => !!document.querySelector("#notifications-panel")?.hasAttribute("open"))) {
    await page.locator("#notifications-action").click();
    await page.waitForSelector("#notifications-panel:not([open])", { state: "attached", timeout: 2000 }).catch(() => null);
    await frames(page);
  }
};
const palette = async (page) => {
  if (await visible(page, "#command-centre")) await page.locator("#command-centre").click();
  else await page.keyboard.press(process.platform === "darwin" ? "Meta+p" : "Control+p");
  await page.waitForSelector("#finder", { timeout: 5000 });
};
const command = async (page, name) => {
  await escape(page);
  await palette(page);
  await page.locator("#file-search input").fill(`>${name}`);
  const option = page.locator("#finder [role=option]").filter({ has: page.locator(".palette-name", { hasText: name }) }).first();
  await option.waitFor({ timeout: 5000 });
  await option.click();
  await page.waitForSelector("#finder", { state: "detached", timeout: 5000 });
};
const front = async (page, region) => {
  const item = page.locator(`cds-content-switcher-item[value="${region}"]`).first();
  if (await item.isVisible().catch(() => false)) await item.click();
};
const agentPane = async (page) => {
  await escape(page);
  await front(page, "right");
  if (!(await settled(page, () => !!document.querySelector('.wb-view[data-view="agent"]')?.checkVisibility(), null, 3000))) await command(page, "Toggle the agent pane");
  await page.waitForSelector('.wb-view[data-view="agent"] .w-spotlight', { timeout: 20000 });
};
const queue = async (page) => {
  await escape(page);
  if (await visible(page, "#queue-action:visible")) await page.locator("#queue-action:visible").first().click();
  else {
    const footer = page.locator("#notifications-panel cds-notification-footer").getByRole("button", { name: "Open the review queue" });
    for (let tries = 0; tries < 3 && !(await page.evaluate(() => !!document.querySelector("#notifications-panel")?.hasAttribute("open"))); tries++) {
      await page.locator("#notifications-action").click();
      await page.waitForSelector("#notifications-panel[open]", { timeout: 2000 }).catch(() => null);
    }
    await footer.click();
  }
};
const headerMenu = (selector) => async (page) => {
  const menu = page.locator(selector).first();
  if (!(await menu.isVisible().catch(() => false))) return "absent";
  await menu.click();
  await page.waitForSelector("cds-header-menu[expanded]", { timeout: 5000 });
};

// A project widget (untrusted) whose button asks for consent at the control (D103), written when its surface first
// opens so the widgets gallery measures the same cards as its baseline; a declined call leaves it as it was.
const flip = () =>
  existsSync(join(project, "widgets/Flip.elm")) ||
  writeFileSync(
    join(project, "widgets/Flip.elm"),
    [
      "module Flip exposing (main)",
      "",
      "import Git",
      "import Json.Decode as Decode",
      "import Json.Encode as Encode",
      "import Live",
      "import Widget",
      "",
      "",
      "type Msg",
      "    = Make",
      "    | Made (Result String Decode.Value)",
      "",
      "",
      "main : Live.Program Bool Msg (Widget.Widget Msg)",
      "main =",
      "    Live.program",
      "        { init = ( False, Cmd.none )",
      "        , update =",
      "            \\msg _ ->",
      "                case msg of",
      "                    Make ->",
      '                        ( True, Live.attempt Made (Git.gitCreateBranch (Encode.object [ ( "name", Encode.string "flip" ) ])) )',
      "",
      "                    Made _ ->",
      "                        ( False, Cmd.none )",
      '        , view = \\busy -> Widget.panel "Flip" (Widget.button "Make the branch flip" Make :: (if busy then [ Widget.calling "Make the branch flip" ] else []))',
      "        , subscriptions = \\_ -> Sub.none",
      "        }",
      "",
    ].join("\n"),
  );
const widgetTab = (name) => async (page) => {
  await escape(page);
  await front(page, "left");
  await page.locator('#rail cds-side-nav-link[data-view="widgets"]').evaluate((link) => link.click());
  const row = page.locator('.wb-view[data-view="widgets"] .w-row', { has: page.locator(".w-row-title", { hasText: new RegExp(`^${name}$`) }) }).first();
  await row.waitFor({ state: "attached", timeout: 30000 });
  await row.evaluate((element) => element.click());
  await front(page, "editors");
  await page.waitForSelector(`#code-tabs[value="doc:widget:${name}"]`, { state: "attached", timeout: 15000 });
  await page.waitForSelector(".wb-layer .wb-document:not([hidden]) #screen.wb-document-page .w-page", { timeout: 15000 });
};
const inTab = ".wb-layer .wb-document:not([hidden]):has(#screen.wb-document-page)";

// Each surface: how to open it, its root (what the rules measure), the pane the probe measures (none for a menu),
// whether it is left open for the next surface (`leave: "open"`) rather than closed, and what undoes it once measured.
const classic = [
  { name: "header", open: async () => {}, root: "cds-header, .wb-header", pane: null },
  { name: "palette", open: palette, root: "#finder", pane: "#finder cds-modal-body" },
  { name: "project menu", open: headerMenu("cds-header-menu:has(cds-header-menu-item:has-text('Projects and hosts'))"), root: "cds-header-menu[expanded]", pane: null },
  { name: "branch menu", open: headerMenu("cds-header-menu:has(cds-header-menu-item:has-text('Show branches'))"), root: "cds-header-menu[expanded]", pane: null },
  { name: "layout menu", open: headerMenu("#layout-menu"), root: "#layout-menu", pane: null },
  {
    name: "workspace switcher",
    open: async (page) => {
      if (!(await visible(page, "#presets"))) return "absent";
      await page.locator("#presets").click();
      await settled(page, () => document.querySelector("#presets cds-menu")?.open || document.querySelector("#presets")?.hasAttribute("open") || document.querySelector("#presets-panel")?.hasAttribute("expanded"), null, 5000);
    },
    root: "#presets-panel[expanded], #presets",
    pane: null,
  },
  { name: "notifications", open: async (page) => (await page.locator("#notifications-action").click(), await page.waitForSelector("#notifications-panel[open], #notifications-panel-loading", { state: "attached", timeout: 5000 })), root: "#notifications-panel", pane: "#notifications-panel" },
  { name: "agent pane", open: agentPane, root: '.wb-view[data-view="agent"]', pane: '.wb-view[data-view="agent"]', leave: "open" },
  { name: "question card", open: agentPane, root: '.wb-view[data-view="agent"] .w-spotlight', pane: '.wb-view[data-view="agent"] .w-spotlight', leave: "open" },
  {
    name: "review screen",
    open: async (page) => {
      await agentPane(page);
      await page.locator('.wb-view[data-view="agent"] cds-button[kind="ghost"][size="sm"]', { hasText: "Review the change" }).first().evaluate((button) => button.click());
      await front(page, "editors");
      await page.waitForSelector(".wb-layer .wb-document:not([hidden]) .wb-review .wb-review-file", { timeout: 10000 });
    },
    root: ".wb-layer .wb-document:not([hidden]) .wb-review",
    pane: ".wb-layer .wb-document:not([hidden]) .wb-review",
    leave: "open",
  },
  { name: "review queue", open: async (page) => (await queue(page), await page.waitForSelector("#queue[open] .cds--modal-container, #queue[open]", { timeout: 10000 })), root: "#queue", pane: "#queue cds-modal-body" },
  {
    name: "decision toast",
    open: async (page) => {
      await escape(page);
      if (await visible(page, 'cds-content-switcher-item[value="editors"]')) await front(page, "editors");
      else if (await visible(page, '.wb-view[data-view="agent"]')) await command(page, "Toggle the agent pane");
      if (!(await settled(page, () => !!document.querySelector('#notices [data-toast^="decision:"], #notices [data-toast^="consent:"], #notices [data-toast^="access:"]')?.checkVisibility(), null, 10000))) return "absent";
    },
    root: "#notices",
    pane: null,
    leave: "open",
  },
  {
    name: "invite",
    open: async (page) => {
      if (await visible(page, "#invite-action")) {
        await page.locator("#invite-action").click();
        await page.mouse.move(page.viewportSize().width / 2, page.viewportSize().height / 2);
      }
      const invite = page.locator("x-people .invite");
      if (!(await invite.count()) || !(await invite.first().isVisible())) return "absent";
      await invite.first().click();
      await page.waitForSelector(".invite-modal[open]", { timeout: 5000 });
    },
    root: ".invite-modal",
    pane: ".invite-modal cds-modal-body",
  },
  { name: "store", open: async (page) => (await command(page, "Open the IDE Store"), await front(page, "editors"), await page.waitForSelector("#store .store-row[data-app]", { timeout: 20000 })), root: "#store", pane: "#store", leave: "open" },
  {
    name: "store app page",
    open: async (page) => {
      await page.locator('#store .store-row[data-app="snake"] .store-row-main').evaluate((row) => row.click());
      await page.waitForSelector('#store-page[data-app="snake"] .store-rights', { timeout: 10000 });
    },
    root: "#store-page",
    pane: "#store-page",
    leave: "open",
  },
  {
    name: "install consent card",
    open: async (page) => {
      await queue(page);
      await page.waitForSelector("#queue[open]", { timeout: 10000 });
      for (let tries = 0; tries < 4 && !(await visible(page, "#queue .consent-rights")); tries++) {
        await page.keyboard.press("j");
        await frames(page);
      }
      await page.waitForSelector("#queue .consent-rights", { timeout: 5000 });
    },
    root: "#queue",
    pane: "#queue cds-modal-body",
  },
  { name: "project switcher", open: async (page) => (await command(page, "Show Projects"), await front(page, "editors"), await page.waitForSelector(".wb-document:not([hidden]) .wb-projects", { timeout: 10000 })), root: ".wb-document:not([hidden]) .wb-projects", pane: ".wb-document:not([hidden]) .wb-projects", leave: "open" },
  { name: "machine connect", open: async (page) => (await command(page, "Connect to a machine over SSH"), await front(page, "editors"), await page.waitForSelector("#hosts cds-text-input, .wb-document:not([hidden]) cds-text-input", { timeout: 10000 })), root: ".wb-document:not([hidden]) .wb-document-page:has(cds-text-input), #hosts", pane: ".wb-document:not([hidden]) .wb-document-page:has(cds-text-input)" },
  { name: "phones", open: async (page) => (await command(page, "Pair a phone or a tablet"), await page.waitForSelector("#devices, #devices-loading", { timeout: 10000 })), root: "#devices", pane: "#devices cds-modal-body" },
  { name: "model setup", open: async (page) => (await command(page, "Set up a model"), await front(page, "editors"), await frames(page)), root: "cds-modal[open], .wb-document:not([hidden]) .wb-document-page", pane: "cds-modal[open] cds-modal-body" },
  { name: "widgets gallery", open: async (page) => (await command(page, "Show Widgets"), await front(page, "editors"), await page.waitForSelector(".wb-document:not([hidden]) .wb-gallery .hosted, .wb-document:not([hidden]) .wb-gallery x-lazy", { timeout: 20000 })), root: ".wb-document:not([hidden]) .wb-gallery", pane: ".wb-document:not([hidden]) .wb-gallery", leave: "open" },
  {
    name: "widget in a tab",
    open: async (page) => {
      await escape(page);
      await front(page, "left");
      await page.locator('#rail cds-side-nav-link[data-view="widgets"]').evaluate((link) => link.click());
      const row = page.locator('.wb-view[data-view="widgets"] .w-row', { has: page.locator(".w-row-title", { hasText: /^Sprint$/ }) }).first();
      await row.waitFor({ timeout: 20000 });
      await row.evaluate((element) => element.click());
      await front(page, "editors");
      await page.waitForSelector(".wb-layer .wb-document:not([hidden]) #screen.wb-document-page", { timeout: 15000 });
    },
    root: ".wb-layer .wb-document:not([hidden]):has(#screen.wb-document-page)",
    pane: ".wb-layer .wb-document:not([hidden]):has(#screen.wb-document-page)",
    leave: "open",
  },
  {
    name: "pending consent at the control",
    open: async (page) => {
      flip();
      await command(page, "Show Widgets");
      await front(page, "editors");
      const card = ".wb-document:not([hidden]) #w-Flip";
      await page.waitForSelector(card, { state: "attached", timeout: 60000 });
      await page.locator(card).scrollIntoViewIfNeeded();
      await page.waitForSelector(`${card} cds-button`, { timeout: 30000 });
      if (!(await visible(page, `${card} [data-asking]`))) await page.locator(`${card} cds-button`, { hasText: "Make the branch flip" }).first().click();
      await page.waitForSelector(`${card} [data-asking]`, { timeout: 15000 });
    },
    root: ".wb-document:not([hidden]) #w-Flip",
    pane: ".wb-document:not([hidden]) #w-Flip",
    undo: async (page) => await page.locator(".wb-document:not([hidden]) #w-Flip [data-asking] cds-button", { hasText: "Deny" }).first().click(),
  },
  // The widget sweep: every layout primitive and control of Widget in the combinations people use (test/e2e/widgets/)
  { name: "widget sweep", open: widgetTab("Primitives"), root: inTab, pane: inTab, leave: "open" },
  // The maintainer's toolbar: two labelled selects in a toolbar over two columns, a lone action in the pane bar
  { name: "toolbar of selects", open: widgetTab("Generator"), root: inTab, pane: inTab, leave: "open" },
  {
    name: "widget sweep in a dock",
    open: async (page) => {
      await page.goto(address("classic-ide", "Sweep dock"));
      await page.waitForSelector("main.ui-ide", { state: "attached", timeout: 60000 });
      await hush(page);
      await front(page, "left");
      await page.waitForSelector('.wb-view[data-view="sweep-dock"][data-placed="here"] cds-table', { timeout: 30000 });
    },
    root: '.wb-view[data-view="sweep-dock"][data-placed="here"]',
    pane: '.wb-view[data-view="sweep-dock"][data-placed="here"]',
    leave: "open",
  },
];
const tiles = [
  { name: "start screen", open: async (page) => await page.waitForSelector(".st-screen[data-start] .st-tile", { timeout: 30000 }), root: ".wb.st", pane: ".st-screen[data-start]" },
  { name: "all apps", open: async (page) => (await page.locator("[data-start-all]").click(), await page.waitForSelector(".st-apps .st-entry", { timeout: 10000 })), root: ".st-apps", pane: ".st-apps-list" },
  {
    name: "full-screen tile",
    open: async (page) => {
      await escape(page);
      await hush(page);
      await page.locator('.st-groups .st-tile[data-tile="view:explorer"]').click();
      await page.waitForSelector('.wb-layer > [data-surface="view:explorer"] cds-tree-node', { timeout: 20000 });
    },
    root: ".wb.st",
    pane: '.wb-layer > [data-surface="view:explorer"]',
  },
  {
    name: "integrations full screen",
    open: async (page) => {
      await hush(page);
      await page.locator("[data-start-home]").click();
      await page.locator("[data-start-all]").click();
      await page.locator('.st-apps .st-entry[data-entry="view:integrations"] .st-entry-open').click();
      await page.waitForSelector('.wb-layer > [data-surface="view:integrations"] cds-table', { timeout: 20000 });
      await settled(page, () => !document.querySelector('.wb-layer > [data-surface="view:integrations"] .cds--skeleton'), null, 5000);
    },
    root: ".wb.st",
    pane: '.wb-layer > [data-surface="view:integrations"]',
  },
];

const measured = [];
const failures = [];
const rest = async (page) => {
  for (let tries = 0; tries < 10; tries++) {
    const moving = await page.evaluate(() => [document, ...[...document.querySelectorAll("*")].flatMap(function roots(element) { return element.shadowRoot ? [element.shadowRoot, ...[...element.shadowRoot.querySelectorAll("*")].flatMap(roots)] : []; })].flatMap((root) => root.getAnimations()).filter((animation) => animation.playState === "running" && animation.effect?.getComputedTiming().endTime !== Infinity).map((animation) => animation.finish()).length);
    await frames(page);
    if (moving === 0) break;
  }
};
const measure = async (page, width, name, surface) => {
  await page.mouse.move(2, 2);
  await frames(page);
  await rest(page);
  const counts = {};
  const findings = {};
  const add = (rule, finding) => (findings[rule] ??= []).push(finding);
  if (surface.pane) {
    const shape = await page.evaluate(probe, { pane: surface.pane, inset: width < 672 ? 12 : 16, top: 8 });
    for (const kind of ["inset", "edge", "words", "rhythm", "clipped", "gaps", "fields", "sideways"]) for (const finding of shape[kind]) add(probeRule(kind, finding), `${kind}: ${finding}`);
  }
  await page.keyboard.press("Shift");
  for (const [rule, list] of Object.entries(await page.evaluate(audit, surface.root))) for (const finding of list) add(rule, finding);
  for (const [rule, list] of Object.entries(findings)) findings[rule] = [...new Set(list)];
  for (const [rule, list] of Object.entries(findings)) counts[rule] = list.length;
  await rest(page);
  const { access, potential } = await page.evaluate(async (selector) => {
    const root = [...document.querySelectorAll(selector)].find((element) => element.checkVisibility());
    if (!root || !window.ace) return { access: {}, potential: {} };
    const report = await new window.ace.Checker().check(root, ["IBM_Accessibility"]);
    const found = { FAIL: {}, POTENTIAL: {} };
    for (const result of report.results)
      if (result.value[0] === "VIOLATION" && result.value[1] in found) (found[result.value[1]][result.ruleId] ??= new Set()).add(`${result.path.dom}: ${result.message}`.slice(0, 240));
    const listed = (rules) => Object.fromEntries(Object.entries(rules).map(([rule, set]) => [rule, [...set]]));
    return { access: listed(found.FAIL), potential: listed(found.POTENTIAL) };
  }, surface.root);
  const total = Object.values(counts).reduce((sum, count) => sum + count, 0);
  const shot = sheet ? `${name.replace(/[^a-z0-9]+/gi, "-").toLowerCase()}-${width}.jpg` : null;
  if (shot) await page.screenshot({ path: join(sheet, shot), type: "jpeg", quality: 62 });
  measured.push({ name, width, counts, findings, access, potential, shot });
  console.log(`      ${width}, ${name}: ${total} violation${total === 1 ? "" : "s"}${total ? " (" + Object.entries(counts).sort((a, b) => b[1] - a[1]).map(([rule, count]) => `${rule} ${count}`).join(", ") + ")" : ""}`);
};
const sweep = async (page, width, list) => {
  for (const surface of list.filter((each) => wanted(each.name))) {
    const opened = await surface.open(page).then((said) => (said === "absent" ? "absent" : "open"), (error) => `failed: ${[String(error).split("\n")[0], ...String(error).split("\n").filter((line) => /intercepts pointer events/.test(line)).slice(-1).map((line) => line.trim().slice(0, 200))].join(" — ")}`);
    if (opened === "absent") {
      measured.push({ name: surface.name, width, absent: true });
      console.log(`      ${width}, ${surface.name}: not on this width`);
      continue;
    }
    if (opened !== "open") {
      failures.push(`${width}, ${surface.name}: does not open — ${opened}`);
      console.log(`FAIL  ${width}, ${surface.name}: does not open — ${opened}`);
      if (sheet) await page.screenshot({ path: join(sheet, `${surface.name.replace(/[^a-z0-9]+/gi, "-").toLowerCase()}-${width}.jpg`), type: "jpeg", quality: 62 });
      measured.push({ name: surface.name, width, failed: opened, shot: sheet ? `${surface.name.replace(/[^a-z0-9]+/gi, "-").toLowerCase()}-${width}.jpg` : null });
      await escape(page);
      continue;
    }
    await frames(page);
    await measure(page, width, surface.name, surface);
    if (surface.undo) await surface.undo(page).catch((error) => failures.push(`${width}, ${surface.name}: does not undo — ${String(error).split("\n")[0]}`));
    if (surface.leave !== "open") await escape(page);
  }
};

// Once, before the sweep: the agents' goal, whose one part asks the person a question and the other stages a change,
// and an app's install, so that every width finds the same queue.
{
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.goto(address("classic-ide"));
  await page.waitForSelector("main.ui-ide", { state: "attached", timeout: 120000 });
  await page.locator(".wb-composer-field").first().click();
  await page.keyboard.type("Please tidy the report and note when it runs");
  await page.keyboard.press("Enter");
  const asked = await page.locator('.wb-view[data-view="agent"] .w-spotlight').first().waitFor({ timeout: 60000 }).then(() => true, () => false);
  const staged = await page.locator('.wb-view[data-view="agent"] cds-button[kind="ghost"][size="sm"]', { hasText: "Review the change" }).first().waitFor({ timeout: 60000 }).then(() => true, () => false);
  if (!asked || !staged) failures.push(`the replayed goal ${asked ? "" : "asks no question"}${!asked && !staged ? " and " : ""}${staged ? "" : "stages no change"}`);
  const install = await command(page, "Open the IDE Store")
    .then(() => page.locator('#store .store-row[data-app="snake"] .store-row-main').click({ timeout: 20000 }))
    .then(() => page.locator('#store-page [data-store="install"]').click({ timeout: 10000 }))
    .then(() => page.waitForFunction(() => /: [3-9]/.test(document.querySelector("#queue-action")?.getAttribute("aria-label") ?? ""), null, { timeout: 10000 }))
    .then(() => "asked", (error) => String(error).split("\n")[0]);
  if (install !== "asked") failures.push(`installing Snake asks no consent — ${install}`);
  await page.close();
}

for (const width of widths) {
  const page = await browser.newPage({ viewport: { width, height: 900 } });
  await page.addInitScript({ content: aceSource });
  page.setDefaultTimeout(8000);
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address("classic-ide"));
  if (!(await page.waitForSelector("main.ui-ide", { state: "attached", timeout: 120000 }).then(() => true, () => false))) {
    failures.push(`${width}: the workbench does not draw — ${(await page.evaluate(() => document.body.innerText)).replace(/\s+/g, " ").slice(0, 300)}`);
    await page.close();
    continue;
  }
  await settled(page, () => document.querySelectorAll(".wb-view[data-view='explorer'] cds-tree-node, .wb-view[data-view='explorer'] .cds--tree-node").length > 0, null, 20000);
  await frames(page);
  if (wanted("views")) {
    const views = await page.evaluate(() => [...document.querySelectorAll("#rail cds-side-nav-link[data-view]")].map((item) => item.dataset.view));
    for (const view of views) {
      await escape(page);
      await front(page, "left");
      const placed = `.wb-layer > .wb-view[data-view="${view}"][data-placed="here"]`;
      const tab = await page.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value") ?? "");
      if (!(await settled(page, (placed) => !!document.querySelector(placed)?.checkVisibility(), placed, 1000))) await page.locator(`#rail cds-side-nav-link[data-view="${view}"]`).evaluate((link) => link.click());
      const shows = await settled(page, ({ placed, tab, view }) => !!document.querySelector(placed)?.checkVisibility() || [tab, ""].every((before) => (document.querySelector("#code-tabs")?.getAttribute("value") ?? "") !== before) || document.querySelector("#code-tabs")?.getAttribute("value") === `doc:${view}` || !!document.querySelector(`.wb-layer > [data-surface="tab:doc:${view}"]`)?.checkVisibility(), { placed, tab, view }, 5000);
      if (!shows) {
        failures.push(`${width}, the ${view} view: does not show`);
        console.log(`FAIL  ${width}, the ${view} view: does not show`);
        continue;
      }
      const selector = (await visible(page, placed)) ? placed : (await front(page, "editors"), ".wb-layer > .wb-document:not([hidden])");
      await settled(page, (selector) => !document.querySelector(`${selector} .cds--skeleton, ${selector} cds-skeleton-text`), selector, 5000);
      await measure(page, width, `the ${view} view`, { root: selector, pane: selector });
    }
  }
  await sweep(page, width, classic);
  if (tiles.some((surface) => wanted(surface.name))) {
    // Live tiles read in reduced motion, so each tile holds its first frame and the counts do not depend on which frame
    // the clock shows; Start's motion is held by its tokens (carbon-tokens.mjs) and start.css
    await page.emulateMedia({ reducedMotion: "reduce" });
    await page.goto(address("tiles"));
    await sweep(page, width, tiles);
  }
  if (errors.length) failures.push(`${width}: page errors — ${errors.join(" | ")}`);
  await page.close();
}
await browser.close();
child.kill("SIGTERM");

if (process.env.SURFACES_JSON) writeFileSync(process.env.SURFACES_JSON, JSON.stringify(measured, null, 1));

const ratchet = (file, field, describe, header, admits = new Set()) => {
  const key = (rule, width, name) => `${rule} ${width} ${name}`;
  const baseline = new Map(
    existsSync(file)
      ? readFileSync(file, "utf8")
          .split("\n")
          .filter((line) => line.trim() !== "" && !line.startsWith("#"))
          .map((line) => line.match(/^(\S+) (\d+) (\d+) (.+)$/))
          .map(([, rule, width, count, name]) => [key(rule, width, name), Number(count)])
      : [],
  );
  const current = new Map(measured.filter((each) => each[field]).flatMap((each) => Object.entries(each[field]).map(([rule, list]) => [key(rule, each.width, each.name), list.length])));
  const covered = new Set(measured.filter((each) => each[field]).map((each) => `${each.width} ${each.name}`));
  const known = new Set([...baseline.keys()].map((at) => at.split(" ").slice(2).join(" ")));
  const entering = (at) => lowering === "lower" && admits.has(at.split(" ").slice(2).join(" ")) && !known.has(at.split(" ").slice(2).join(" "));
  const risen = [...current].filter(([at, count]) => count > (baseline.get(at) ?? 0) && !entering(at));
  const fallen = [...baseline].filter(([at, count]) => covered.has(at.split(" ").slice(1).join(" ")) && (current.get(at) ?? 0) < count);
  const name = file.split("/").at(-1);
  for (const [at, count] of risen) {
    const [rule, width, ...surface] = at.split(" ");
    const findings = measured.find((each) => each.width === Number(width) && each.name === surface.join(" "))[field][rule];
    console.log(`FAIL  ${width}, ${surface.join(" ")}: ${rule} (${describe(rule)}) rose from ${baseline.get(at) ?? 0} to ${count} — ${findings.slice(0, quoted).join("; ")}`);
  }
  if (lowering === "lower") {
    if (risen.length && baseline.size) console.log(`${name}: refusing to write a baseline that lets ${risen.length} count${risen.length === 1 ? "" : "s"} rise`);
    else {
      const kept = [...baseline].filter(([at]) => !covered.has(at.split(" ").slice(1).join(" ")));
      const lines = [...kept, ...current].filter(([, count]) => count > 0).map(([at, count]) => {
        const [rule, width, ...surface] = at.split(" ");
        return `${rule} ${width} ${count} ${surface.join(" ")}`;
      });
      lines.sort((a, b) => a.localeCompare(b, "en", { numeric: true }));
      writeFileSync(file, `${header}\n${lines.join("\n")}\n`);
      console.log(`${name}: wrote ${lines.length} counts`);
    }
  } else if (fallen.length) console.log(`${name}: ${fallen.length} count${fallen.length === 1 ? "" : "s"} fell below the baseline; lower it with \`node surfaces.mjs --lower\``);
  return lowering === "lower" && baseline.size === 0 ? [] : risen;
};
const risenRules = ratchet(baselineFile, "findings", (rule) => rules[rule], "# The geometry gate's ratchet (test/e2e/surfaces.mjs, docs/design/DESIGN.md §14): violations per Carbon rule, width and\n# surface, as <rule> <width> <count> <surface>. Every count may only fall. Lower it with `node surfaces.mjs --lower`.");
const risenAccess = ratchet(join(here, "accessibility.baseline"), "access", () => "IBM Equal Access, a violation", "# IBM Equal Access Accessibility Checker's ratchet (test/e2e/surfaces.mjs, accessibility-checker-engine, the IBM_Accessibility\n# ruleset): violations per rule, width and surface, as <rule> <width> <count> <surface>. Every count may only fall.", admitted);

if (sheet) {
  const escapeHtml = (text) => String(text).replace(/[&<>"]/g, (char) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[char]);
  const totalOf = (each) => Object.values(each.counts ?? {}).reduce((sum, count) => sum + count, 0);
  const names = [...new Set(measured.map((each) => each.name))];
  const perRule = {};
  for (const each of measured) for (const [rule, count] of Object.entries(each.counts ?? {})) perRule[rule] = (perRule[rule] ?? 0) + count;
  const ranked = names.map((name) => ({ name, total: measured.filter((each) => each.name === name).reduce((sum, each) => sum + totalOf(each), 0) })).sort((a, b) => b.total - a.total);
  const figure = (each) => {
    const top = Object.entries(each.counts ?? {}).sort((a, b) => b[1] - a[1]).slice(0, 3);
    const state = each.absent ? "not on this width" : each.failed ? `does not open: ${each.failed}` : `${totalOf(each)} violation${totalOf(each) === 1 ? "" : "s"}`;
    const details = Object.entries(each.findings ?? {}).sort((a, b) => b[1].length - a[1].length).map(([rule, list]) => `<li><b>${rule}</b> ${escapeHtml(rules[rule] ?? "")}<ul>${list.slice(0, 8).map((finding) => `<li>${escapeHtml(finding)}</li>`).join("")}${list.length > 8 ? `<li>… ${list.length - 8} more</li>` : ""}</ul></li>`).join("");
    return `<figure>${each.shot ? `<a href="${each.shot}"><img loading="lazy" src="${each.shot}" alt="${escapeHtml(each.name)} at ${each.width} px"></a>` : `<div class="none">${escapeHtml(state)}</div>`}<figcaption><b>${each.width} px</b> · ${escapeHtml(state)}${top.length ? `<br>${top.map(([rule, count]) => `${rule} ×${count}`).join(", ")}` : ""}${details ? `<details><summary>Findings</summary><ul>${details}</ul></details>` : ""}</figcaption></figure>`;
  };
  const html = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>TeaIDE surfaces: contact sheet</title>
<style>
body{margin:0;padding:24px 32px;background:#161616;color:#f4f4f4;font:14px/20px "IBM Plex Sans",system-ui,sans-serif}
h1{font-size:28px;line-height:36px;font-weight:400;margin:0 0 8px}h2{font-size:20px;line-height:28px;font-weight:400;margin:40px 0 16px}
p{color:#c6c6c6;margin:0 0 16px;max-width:80ch}table{border-collapse:collapse;margin:0 0 16px}td,th{padding:4px 16px 4px 0;text-align:left;vertical-align:top}th{color:#c6c6c6;font-weight:400}
.row{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:16px;align-items:start}figure{margin:0;background:#262626}figure img{display:block;width:100%;height:auto;max-height:560px;object-fit:cover;object-position:top}
figcaption{padding:8px 12px 12px;color:#c6c6c6}figcaption b{color:#f4f4f4}.none{padding:48px 12px;color:#8d8d8d}details{margin-top:8px}summary{cursor:pointer;color:#78a9ff}details ul{padding-left:16px;margin:4px 0;font-size:12px;line-height:16px;word-break:break-word}
.count{color:#ff8389}a{color:#78a9ff}nav a{margin-right:16px;white-space:nowrap;display:inline-block}
</style></head><body>
<h1>TeaIDE surfaces: contact sheet</h1>
<p>Every surface at ${widths.join(", ")} px, measured against the checkable rules of the Carbon rulebook (docs/design/carbon/) by test/e2e/surfaces.mjs. ${measured.reduce((sum, each) => sum + totalOf(each), 0)} violations in ${measured.filter((each) => each.counts).length} screens.</p>
<h2>Worst surfaces</h2><table><tr><th>Surface</th><th>Violations, all widths</th></tr>${ranked.slice(0, 8).map((each) => `<tr><td><a href="#${encodeURIComponent(each.name)}">${escapeHtml(each.name)}</a></td><td class="count">${each.total}</td></tr>`).join("")}</table>
<h2>Violations per rule</h2><table><tr><th>Rule</th><th>Count</th><th>What it measures</th></tr>${Object.entries(perRule).sort((a, b) => b[1] - a[1]).map(([rule, count]) => `<tr><td>${rule}</td><td class="count">${count}</td><td>${escapeHtml(rules[rule] ?? "")}</td></tr>`).join("")}</table>
<nav>${names.map((name) => `<a href="#${encodeURIComponent(name)}">${escapeHtml(name)}</a>`).join("")}</nav>
${names.map((name) => `<section id="${encodeURIComponent(name)}"><h2>${escapeHtml(name)} <span class="count">${ranked.find((each) => each.name === name).total}</span></h2><div class="row">${measured.filter((each) => each.name === name).map(figure).join("")}</div></section>`).join("\n")}
</body></html>
`;
  writeFileSync(join(sheet, "index.html"), html);
  console.log(`surfaces: the contact sheet is ${join(sheet, "index.html")}`);
}

for (const failure of failures) console.log(`FAIL  ${failure}`);
const total = measured.reduce((sum, each) => sum + Object.values(each.counts ?? {}).reduce((all, count) => all + count, 0), 0);
const accessTotal = measured.reduce((sum, each) => sum + Object.values(each.access ?? {}).reduce((all, list) => all + list.length, 0), 0);
console.log(`${total} violations on ${measured.filter((each) => each.counts).length} screens, ${accessTotal} accessibility violations; ${risenRules.length + risenAccess.length ? `${risenRules.length + risenAccess.length} counts above a baseline` : "no count above a baseline"}; ${failures.length} surface${failures.length === 1 ? "" : "s"} failed`);
process.exit(risenRules.length + risenAccess.length + failures.length > 0 ? 1 : 0);
