// D99 and D100 on a real core, on a scratch project whose journal another config folder wrote into, as a live run with a
// scratch config once did on the maintainer's sqlgg: a widget made in another config says "Made in another TeaIDE setup"
// (its path in the text, and in a tooltip in the Widgets list) with Copy here and Remove; one of this config whose file
// is gone says "File is gone: <path>" with Restore and Remove,
// and Restore brings it back from the journal; the Widgets list shows neither as running. A widget whose integration is
// off says "Waiting for Slack", why, with Turn on and Hide, and Turn on builds it.
// Usage: node widget-standing.mjs [build dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync, realpathSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-widget-standing-")));
const project = join(scratch, "project");
const config = join(scratch, "config");
mkdirSync(join(project, ".teaide/log"), { recursive: true });
mkdirSync(join(project, "widgets"), { recursive: true });
mkdirSync(config, { recursive: true });
writeFileSync(join(config, "config-id"), "mine-0001\n");
writeFileSync(join(project, "README.md"), "# project\n");
for (const args of [["init", "-q", "-b", "main"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "init"]]) execFileSync("git", args, { cwd: project });
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
writeFileSync(
  join(project, ".teaide/integrations.json"),
  JSON.stringify({ integrations: [{ name: "slack", title: "Slack", category: "Chat", use: "off", demo: { command: "teaide-mcp", args: ["slack"] }, needs: [] }] }),
);
const module = (name, words, imports = []) =>
  [
    `module ${name} exposing (main)`,
    "",
    "import Live",
    ...imports.map((imported) => `import ${imported}`),
    "import Widget",
    "",
    "",
    "main : Live.Program () () (Widget.Widget ())",
    "main =",
    `    Live.program { init = ( (), Cmd.none ), update = \\_ model -> ( model, Cmd.none ), view = \\_ -> Widget.text "${words}", subscriptions = \\_ -> Sub.none }`,
    "",
  ].join("\n");
writeFileSync(join(project, "widgets/SlackChannels.elm"), module("SlackChannels", "channels", ["Slack"]));
const elsewhere = join(scratch, "acc/config/widgets/Game2048.elm");
mkdirSync(dirname(elsewhere), { recursive: true });
writeFileSync(elsewhere, module("Game2048", "the other config's game"));
const lost = join(config, "widgets/Lost.elm");
const seeded = [
  ["goal.created", { goal: "g1", text: "Make a 2048 game widget" }],
  ["widget.made", { goal: "g1", widget: "Game2048", path: elsewhere, previous: null, source: null, config: "acc-0002" }],
  ["widget.installed", { widget: "Game2048", title: "Game2048", source: "", path: elsewhere, config: "acc-0002" }],
  ["widget.live", { widget: "Game2048", shape: { tag: "card" }, parts: [] }],
  ["goal.created", { goal: "g2", text: "A widget that says it was lost" }],
  ["widget.made", { goal: "g2", widget: "Lost", path: lost, previous: null, source: module("Lost", "found again"), config: "mine-0001" }],
  ["widget.live", { widget: "Lost", shape: { tag: "card" }, parts: [] }],
];
writeFileSync(
  join(project, ".teaide/log/events.jsonl"),
  seeded.map(([kind, payload], at) => JSON.stringify({ seq: at + 1, ts: Date.now() / 1000 - 3600 + at, session: "s_seed", kind, payload })).join("\n") + "\n",
);

const env = { ...process.env, TEAIDE_CONFIG: config, TEAIDE_TRUST: "yes", TEAIDE_KEYCHAIN: "off" };
const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"], env });
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
const journal = () =>
  readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8")
    .split("\n")
    .filter((line) => line.trim())
    .map((line) => JSON.parse(line));

const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const opened = async (query) => {
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  page.on("pageerror", (error) => errors.push(String(error)));
  const target = new URL(url);
  target.searchParams.set("workspace", "classic-ide");
  for (const [key, value] of Object.entries(query)) target.searchParams.set(key, value);
  await page.goto(target.toString());
  return page;
};
const text = (page) =>
  page.evaluate(() => [document.body.innerText, ...[...document.querySelectorAll("clabs-empty-state")].map((empty) => `${empty.title} ${empty.getAttribute("subtitle") ?? ""}`)].join("\n"));
const says = async (page, pattern) => {
  const deadline = Date.now() + 30000;
  while (Date.now() < deadline) {
    if (pattern.test(await text(page))) return true;
    await page.waitForTimeout(250);
  }
  return false;
};
const pressable = (page, name) => page.getByRole("button", { name, exact: true }).or(page.getByRole("link", { name, exact: true }));

try {
  const other = await opened({ alone: "Game2048" });
  check("D99: a widget made in another config says so with its path", await says(other, /Made in another TeaIDE setup[\s\S]*acc\/config\/widgets\/Game2048\.elm/), (await text(other)).slice(0, 300));
  check("D99: it offers Copy here and Remove, and no skeleton stands in for it", (await pressable(other, "Copy here").count()) === 1 && (await pressable(other, "Remove").count()) === 1 && (await other.locator("cds-skeleton-text").count()) === 0);

  const gone = await opened({ alone: "Lost" });
  check("D99: a widget of this config whose file is gone says so with its path", await says(gone, /File is gone: .*config\/widgets\/Lost\.elm/), (await text(gone)).slice(0, 300));
  check("D99: it offers Restore, since the journal kept its source, and Remove", (await pressable(gone, "Restore").count()) === 1 && (await pressable(gone, "Remove").count()) === 1);

  const list = await opened({ alone: "IdeWidgets" });
  await says(list, /SlackChannels/);
  const listed = await text(list);
  check("D99: the Widgets list says made in another TeaIDE setup and file is gone", /Made in another TeaIDE setup/.test(listed) && /File is gone/.test(listed), listed.slice(0, 400));
  check("D99: the other setup's path is in a tooltip, not in the row", !/acc\/config\/widgets/.test(listed) && (await list.locator("cds-definition-tooltip", { hasText: "Made in another TeaIDE setup" }).count()) === 1, listed.slice(0, 400));
  check("D100: the Widgets list says Waiting for Slack, and nothing says Building", /Waiting for Slack/.test(listed) && !/Building/.test(listed), listed.slice(0, 400));

  await pressable(gone, "Restore").click();
  check("D99: Restore writes the kept source into this config's widgets", await new Promise((done) => setTimeout(() => done(existsSync(lost) && readFileSync(lost, "utf8").includes("found again")), 1500)));
  check("D99: the restored widget runs again", await says(gone, /found again/), (await text(gone)).slice(0, 300));

  await pressable(other, "Remove").click();
  await other.waitForTimeout(800);
  check("D99: Remove is journaled for this config only, and the other setup's file stays", existsSync(elsewhere) && journal().some((event) => event.kind === "widget.dropped" && event.payload.widget === "Game2048" && event.payload.config === "mine-0001"));
  await list.reload();
  await says(list, /SlackChannels/);
  check("D99: after a reload the dropped widget is not listed", !/Game2048/.test(await text(list)), (await text(list)).slice(0, 300));

  const slack = await opened({ alone: "SlackChannels" });
  check("D100: a widget whose integration is off says Waiting for Slack and why", await says(slack, /Waiting for Slack[\s\S]*Slack is off in this project/), (await text(slack)).slice(0, 300));
  check("D100: it offers Turn on and Hide", (await pressable(slack, "Turn on").count()) === 1 && (await pressable(slack, "Hide").count()) === 1);
  await pressable(slack, "Turn on").click();
  check("D100: Turn on switches Slack on and the widget builds", await says(slack, /channels/), (await text(slack)).slice(0, 300));
} finally {
  check("no page errors", errors.length === 0, errors.join("\n"));
  await browser.close();
  stop(child);
}
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
