// Records TeaIDE's promo video: dist/promo/teaide-promo.mp4 and its 30 s cut, dist/promo/teaide-promo-30s.mp4.
// A copy of sqlgg (git clone of its current branch plus its built cli.exe, no .teaide/) is opened from the start
// screen of a core started with no folder, in temporary TEAIDE_HOME and TEAIDE_CONFIG, on the replay provider (no
// tokens). Playwright drives the shell at 2x and a CDP screencast records it; the intro, the window frame, the
// captions and the outro are HTML pages rendered in the same browser; ffmpeg assembles the cuts.
// Usage: node scripts/promo/record.mjs [--build <dune build dir>] [--sqlgg <repository>] [--keep <work dir>]
//        node scripts/promo/record.mjs --extend <work dir> | --live <work dir> | --assemble <work dir>
import "../../test/e2e/lifetime.mjs";
import { execFileSync, spawn } from "node:child_process";
import { createRequire } from "node:module";
import { createInterface } from "node:readline";
import { cpSync, existsSync, symlinkSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { assemble } from "./assemble.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const option = (name, fallback) => {
  const at = process.argv.indexOf(`--${name}`);
  return at === -1 ? fallback : process.argv[at + 1];
};
const build = resolve(option("build", join(root, "_build/default")));
const source = resolve(option("sqlgg", "/Users/gleb/Work/sqlgg"));
const ffmpeg = existsSync("/opt/homebrew/bin/ffmpeg") ? "/opt/homebrew/bin/ffmpeg" : "ffmpeg";
const out = join(root, "dist/promo");
const { chromium } = createRequire(join(root, "test/e2e/package.json"))("playwright-core");

const finish = async (browser, work) => {
  const read = (name) => JSON.parse(readFileSync(join(work, name), "utf8"));
  const cuts = await assemble({ browser, work, out, recordings: [read("recording.json"), read("recording2.json"), read("recording3.json")], build, root, ffmpeg });
  for (const cut of cuts) console.log(`${cut.file} (${cut.length.toFixed(1)} s)`);
};
if (option("assemble", undefined) !== undefined) {
  mkdirSync(out, { recursive: true });
  const browser = await chromium.launch({ channel: "chrome", headless: true });
  await finish(browser, resolve(option("assemble")));
  await browser.close();
  process.exit(0);
}
const again = ["extend", "live"].find((name) => option(name, undefined) !== undefined);
const work = again ? resolve(option(again)) : (option("keep", undefined) ?? realpathSync(mkdtempSync(join(tmpdir(), "teaide-promo-"))));
if (!again) rmSync(work, { recursive: true, force: true });
for (const folder of again === "live" ? ["frames3"] : again === "extend" ? ["frames2"] : []) rmSync(join(work, folder), { recursive: true, force: true });
for (const folder of ["home", "config/widgets", "elsewhere", "frames", "frames2", "frames3", "media"]) mkdirSync(join(work, folder), { recursive: true });
for (const file of readdirSync(join(work, "config/widgets")).filter((name) => name === "TodoMVC.elm" || name.startsWith("Slack"))) rmSync(join(work, "config/widgets", file));
cpSync(join(root, "demo/widgets/120-SlackApp.elm"), join(work, "config/widgets/SlackApp.elm"));
mkdirSync(out, { recursive: true });
const project = join(work, "dev/Work/sqlgg");
const identity = { GIT_AUTHOR_NAME: "Dev", GIT_AUTHOR_EMAIL: "dev@example.com", GIT_COMMITTER_NAME: "Dev", GIT_COMMITTER_EMAIL: "dev@example.com" };
const git = (cwd, ...args) => execFileSync("git", args, { cwd, env: { ...process.env, ...identity }, stdio: ["ignore", "pipe", "pipe"] }).toString().trim();
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

if (!again) {
  mkdirSync(dirname(project), { recursive: true });
  execFileSync("git", ["clone", "-q", "--local", "--no-hardlinks", "--branch", git(source, "branch", "--show-current"), source, project]);
  rmSync(join(project, ".teaide"), { recursive: true, force: true });
  mkdirSync(join(project, "_build/default/src"), { recursive: true });
  cpSync(join(source, "_build/default/src/cli.exe"), join(project, "_build/default/src/cli.exe"));
  writeFileSync(join(project, ".git/info/exclude"), "/.teaide/\n", { flag: "a" });
  mkdirSync(join(work, "bin"));
  symlinkSync(join(project, "_build/default/src/cli.exe"), join(work, "bin/sqlgg"));
}
mkdirSync(join(work, "zsh"), { recursive: true });
writeFileSync(join(work, "zsh/.zshrc"), "PROMPT='%1~ $ '\nunsetopt PROMPT_SP\n");
writeFileSync(join(work, "bin/shell"), `#!/bin/sh\nunset TERM_PROGRAM TERM_SESSION_ID SHELL_SESSION_ID\nexport ZDOTDIR='${join(work, "zsh")}'\nexec /bin/zsh -i\n`, { mode: 0o755 });

const testSql = [
  "CREATE TABLE users (id INT PRIMARY KEY, name TEXT NOT NULL, email TEXT);",
  "",
  "-- @contact",
  "SELECT id, COALESCE(email, name) AS contact FROM users;",
  "",
  "-- @maybe_contact",
  "SELECT id, COALESCE(email, NULL) AS contact FROM users;",
  "",
].join("\n");
writeFileSync(join(work, "coalesce.sql"), testSql);
const testXml = execFileSync(join(project, "_build/default/src/cli.exe"), ["-no-header", "-params", "named", "-gen", "xml", join(work, "coalesce.sql")], { encoding: "utf8" });

const failing = readdirSync(join(project, "test"))
  .filter((name) => name.endsWith(".sql"))
  .map((name) => name.slice(0, -4))
  .map((name) => {
    const made = execFileSync("sh", ["-c", `_build/default/src/cli.exe -no-header -params named -gen xml test/${name}.sql 2>&1 || true`], { cwd: project, encoding: "utf8" }).split("\n");
    const wanted = readFileSync(join(project, `test/out/${name}.xml`), "utf8").split("\n");
    return { name, at: made.findIndex((line, index) => line !== wanted[index]) };
  })
  .filter((test) => test.at !== -1)
  .sort((a, b) => a.at - b.at)[0].name;
const program = (lines) => ["```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task String String", "main =", ...lines, "```"];
const widgetTurn = (words, file, wait) => ({
  reply: [words, "```elm", ...readFileSync(join(here, file), "utf8").trimEnd().split("\n"), "```"],
  input: 52000,
  output: 2600,
  wait,
});
const looking = (wait) => ({
  reply: ["What sqlgg is first.", "", ...program(['    read "README.md"', '        |> mapErr (\\_ -> "the project has no README")'])],
  input: 8000,
  output: 80,
  wait,
});
const planned = (plan, words, wait) => ({ reply: [words, "", "```json", ...JSON.stringify(plan, null, 2).split("\n"), "```"], input: 9000, output: 220, wait });
const critique = (subject) => ({ subject, turns: [0, 1, 2].map(() => ({ reply: ["```json", JSON.stringify({ items: [], claims: [] }), "```"], input: 7200, output: 60, wait: 0.8 })) });
const asks = {
  lab: "Query Lab widget — SQL on the left, the CLI's output on the right with -gen and -dialect: signature, parameters, row type; errors with line numbers",
  board: "Regression Board widget — every test/*.sql through cli.exe -gen xml against test/out/*.xml, pass or fail, and the diff of a failing one",
  show: "show Regression Board",
  layout: "make a review layout: Query Lab on the left, regressions on the right",
  terminal: "show the terminal",
  widgets: "show widgets",
  tiles: "switch to live tiles",
  tiled: "switch to the tiling window manager",
  back: "switch back to the Agents layout",
  budget: "Count the regression tests per dialect",
  commit: "README: how to run the regression tests",
  test: "Add a test for the COALESCE function",
  todo: "TodoMVC widget — add, check off and delete todos, filter all / active / done; Carbon look",
  channel: "#teadide",
  post: "Hello from TeaIDE 👋",
  todos: ["Post the demo to the team", "Add a Query Lab test for ON CONFLICT"],
};
const replay = {
  goals: [
    {
      goal: "Query Lab widget",
      planner: [
        looking(0.6),
        planned(
          {
            target: "workspace",
            surface: "widget",
            tasks: [{ title: "Query Lab", brief: "A Query Lab widget for sqlgg: SQL on the left; on the right, _build/default/src/cli.exe's answer with -gen caml|cxx|java|xml and -dialect mysql|postgresql|sqlite|tidb: each query's signature, parameters, row type, and errors with their line numbers." }],
          },
          "This asks for a view of the project in the person's TeaIDE, not for a change to sqlgg's code: a widget.",
          0.6,
        ),
      ],
      parts: [],
    },
    {
      goal: "Regression Board widget",
      planner: [
        looking(0.4),
        planned(
          {
            target: "workspace",
            surface: "widget",
            tasks: [{ title: "Regression Board", brief: "A Regression Board widget for sqlgg: every test/*.sql through _build/default/src/cli.exe -no-header -params named -gen xml, compared with test/out/<name>.xml, each with pass or fail, and the diff of a failing one." }],
          },
          "A view of the project's regression tests in the person's TeaIDE: a widget.",
          0.4,
        ),
      ],
      parts: [],
    },
    {
      goal: "COALESCE",
      planner: [
        {
          reply: ["How sqlgg's regression tests are laid out.", "", ...program(['    read "run_test"', '        |> mapErr (\\_ -> "no run_test")'])],
          input: 6000,
          output: 70,
          wait: 0.8,
        },
        planned(
          { target: "project", tasks: [{ title: "COALESCE test", brief: "Add a regression test for COALESCE: test/coalesce.sql and its expected test/out/coalesce.xml, checked against the built cli.exe as run_test does" }] },
          "One regression test, next to the others in test/.",
          0.8,
        ),
      ],
      parts: [
        {
          part: "test/coalesce.sql",
          turns: [
            {
              reply: ["Reading a test that already checks nullability, to match its style.", "", ...program(['    read "test/null.sql"', '        |> mapErr (\\_ -> "test/null.sql is missing")'])],
              input: 7000,
              output: 90,
              wait: 1.6,
            },
            {
              reply: [
                "Writing test/coalesce.sql with its expected output, then running it through the built cli.exe as run_test does.",
                "",
                ...program([
                  `    write "test/coalesce.sql" ${JSON.stringify(testSql)}`,
                  `        |> andThen (\\_ -> write "test/out/coalesce.xml" ${JSON.stringify(testXml)})`,
                  '        |> mapErr (\\_ -> "test/ is not writable")',
                  "        |> andThen (\\_ -> shell \"out=$(sqlgg -no-header -params named -gen xml test/coalesce.sql) && [ \\\"$out\\\" = \\\"$(cat test/out/coalesce.xml)\\\" ] && echo 'test/coalesce.sql: sqlgg output matches test/out/coalesce.xml'\")",
                  "        |> andThen",
                  "            (\\result ->",
                  "                if result.code == 0 then",
                  '                    succeed "test/coalesce.sql passes: COALESCE(email, name) is Text, COALESCE(email, NULL) stays nullable"',
                  "",
                  "                else",
                  '                    fail ("sqlgg disagrees with test/out/coalesce.xml:\\n" ++ result.out)',
                  "            )",
                ]),
              ],
              input: 8200,
              output: 640,
              wait: 2.2,
            },
            {
              reply: ["test/coalesce.sql checks that COALESCE(email, name) is a non-null Text and that COALESCE(email, NULL) stays nullable; sqlgg's output matches test/out/coalesce.xml."],
              input: 9100,
              output: 90,
              wait: 0.8,
            },
          ],
        },
      ],
    },
    {
      goal: "TodoMVC widget",
      planner: [
        planned(
          { target: "workspace", surface: "widget", tasks: [{ title: "TodoMVC", brief: "A TodoMVC widget in Carbon: add a todo, check it off, delete it, and filter all, active or done." }] },
          "A widget for the person's TeaIDE.",
          0.5,
        ),
      ],
      parts: [],
    },
    {
      goal: "per dialect",
      planner: [
        {
          reply: ["Where the regression tests live.", "", ...program(['    read "run_test"', '        |> mapErr (\\_ -> "no run_test")'])],
          input: 6000,
          output: 70,
          wait: 0.5,
        },
        planned(
          { target: "project", tasks: [{ title: "Tests per dialect", brief: "Count the regression tests in test/ per dialect, from the dialect-only syntax each one uses, and report the numbers" }] },
          "One look over test/, no change to the code.",
          0.6,
        ),
      ],
      parts: [
        {
          part: "per dialect",
          turns: [
            {
              reply: ["Listing the regression tests and the dialect-only syntax they use.", "", ...program(['    shell "ls test/*.sql | wc -l"', '        |> map (\\result -> String.trim result.out ++ " regression tests")'])],
              input: 430000,
              output: 120,
              wait: 1.2,
            },
            { reply: ["test/ holds 41 regression tests; most are dialect-neutral, and the ones with ON CONFLICT, RETURNING or window functions need postgresql or sqlite."], input: 6000, output: 60, wait: 0.4 },
            { reply: ["test/ holds 41 regression tests; most are dialect-neutral, and the ones with ON CONFLICT, RETURNING or window functions need postgresql or sqlite."], input: 6000, output: 60, wait: 0.4 },
          ],
        },
      ],
    },
  ],
  widgets: [
    { widget: "query lab", turns: [widgetTurn("A Query Lab: the SQL left, cli.exe's answer right, with each query's signature, parameters and row type, and errors at their line.", "QueryLab.elm", 2.4), widgetTurn("The same Query Lab, tightened.", "QueryLab.elm", 1.2)] },
    { widget: "regression board", turns: [widgetTurn("A Regression Board: every test's SQL through cli.exe -gen xml, compared with its expected output.", "RegressionBoard.elm", 1.4), widgetTurn("The same board, tightened.", "RegressionBoard.elm", 1)] },
    { widget: "todomvc", turns: [widgetTurn("A TodoMVC in Carbon: a field to add, a checkbox and a delete per todo, and All, Active and Done tabs.", "TodoMVC.elm", 1.8), widgetTurn("The same TodoMVC, tightened.", "TodoMVC.elm", 1)] },
  ],
  critiques: [critique("QueryLab"), critique("RegressionBoard"), critique("TodoMVC")],
  arrangements: [
    ...[
      ["live tiles", "Live tiles it is.", [{ op: "workspace", pack: "tiles" }]],
      ["tiling window manager", "The Tiling WM it is.", [{ op: "workspace", pack: "tiled" }]],
      ["agents layout", "Back on Agents.", [{ op: "workspace", pack: "classic-ide" }, { op: "switch", layout: "Agents" }]],
    ].map(([words, say, ops]) => ({ words, turns: [{ reply: ["```json", JSON.stringify({ say, ops }), "```"], input: 1800, output: 50, wait: 0.5 }] })),
    {
      words: "review layout",
      turns: [
        {
          reply: [
            "```json",
            JSON.stringify({
              say: "Review: Query Lab on the left, the Regression Board on the right.",
              ops: [
                { op: "save", name: "Review" },
                { op: "hide", dock: "left" },
                { op: "place", view: "widget:RegressionBoard", dock: "right" },
              ],
            }),
            "```",
          ],
          input: 1900,
          output: 90,
          wait: 0.9,
        },
      ],
    },
  ],
};
mkdirSync(join(project, ".teaide"), { recursive: true });
writeFileSync(join(work, "replay.json"), JSON.stringify(replay, null, 2));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(work, "replay.json") }));
const catalog = JSON.parse(execFileSync(join(build, "integrations/teaide_mcp.exe"), ["catalog"], { encoding: "utf8" }));
// Slack is the person's own workspace, as their sqlgg has it: teaide-mcp slack --live reads its bot token from the Keychain.
for (const entry of catalog.integrations) entry.use = entry.name === "terminal" ? "live" : ["workspace", "git", "slack"].includes(entry.name) ? entry.use : "off";
catalog.integrations.find((entry) => entry.name === "slack").demo = { command: "teaide-mcp", args: ["slack", "--live"] };
writeFileSync(join(project, ".teaide/integrations.json"), JSON.stringify(catalog, null, 2));
if (!again) writeFileSync(join(work, "home/projects.json"), JSON.stringify({ next: 2, projects: [{ id: "p1", path: project, device: statSync(project).dev, inode: statSync(project).ino }] }));

const env = {
  ...Object.fromEntries(Object.entries(process.env).filter(([key]) => key !== "TEAIDE_TRUST")),
  ...identity,
  TEAIDE_HOME: join(work, "home"),
  TEAIDE_CONFIG: join(work, "config"),
  TEAIDE_KEYCHAIN: "off",
  TEAIDE_VAPID_STORE: "file",
  TEAIDE_TEAM_STORE: "file",
  GIT_CEILING_DIRECTORIES: work,
  PATH: `${join(work, "bin")}:${process.env.PATH}`,
  SHELL: join(work, "bin/shell"),
};
const core = spawn(join(build, "core/bin/main.exe"), [...(again ? [project] : []), "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { cwd: join(work, "elsewhere"), env, detached: true, stdio: ["ignore", "pipe", "inherit"] });
const stopAll = () => {
  try {
    process.kill(-core.pid, "SIGTERM");
  } catch {}
  try {
    execFileSync(join(build, "core/bin/main.exe"), ["daemon", "stop"], { env, stdio: "ignore", timeout: 30000 });
  } catch {}
};
process.on("exit", stopAll);
for (const signal of ["SIGINT", "SIGTERM"]) process.once(signal, () => process.exit(130));
const url = await new Promise((found) => createInterface({ input: core.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));

const events = () =>
  existsSync(join(project, ".teaide/log/events.jsonl"))
    ? readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];

const browser = await chromium.launch({ channel: "chrome", headless: true });
const viewport = { width: 1600, height: 900 };
const context = await browser.newContext({ viewport, deviceScaleFactor: 1.8 });
await context.addInitScript(() => {
  const style = `
    .sp-group[data-label="In your folders"] { display: none !important; }
    #promo-cursor { position: fixed; left: 0; top: 0; z-index: 2147483647; pointer-events: none; opacity: 0; transition: opacity .25s ease; will-change: transform; }
    #promo-cursor svg { display: block; transition: transform .12s ease; filter: drop-shadow(0 1px 1.5px rgba(0,0,0,.55)); }
    #promo-cursor.down svg { transform: scale(.86); }
    #promo-keys { position: fixed; left: 50%; bottom: 28px; z-index: 2147483646; pointer-events: none; display: flex; gap: 6px; transform: translateX(-50%) translateY(8px); opacity: 0; transition: opacity .2s ease, transform .2s ease; }
    #promo-keys.shown { opacity: 1; transform: translateX(-50%) translateY(0); }
    #promo-keys kbd { font: 500 18px/1 "IBM Plex Sans", system-ui, sans-serif; color: #f4f4f4; background: rgba(57,57,57,.92); border: 1px solid #6f6f6f; border-radius: 6px; padding: 10px 14px; min-width: 20px; text-align: center; box-shadow: 0 4px 16px rgba(0,0,0,.35); }
  `;
  const install = () => {
    if (document.getElementById("promo-cursor") || !document.body) return;
    const sheet = document.createElement("style");
    sheet.textContent = style;
    document.head.appendChild(sheet);
    const cursor = document.createElement("div");
    cursor.id = "promo-cursor";
    cursor.innerHTML = '<svg width="20" height="26" viewBox="0 0 20 26"><path d="M2 1.5 L2 20.5 L6.6 16.4 L9.8 23.6 L13 22.2 L9.9 15.2 L16.2 15.2 Z" fill="#ffffff" stroke="#161616" stroke-width="1.4" stroke-linejoin="round"/></svg>';
    document.documentElement.appendChild(cursor);
    const keys = document.createElement("div");
    keys.id = "promo-keys";
    document.documentElement.appendChild(keys);
  };
  let hiding = 0;
  addEventListener(
    "mousemove",
    (event) => {
      install();
      const cursor = document.getElementById("promo-cursor");
      if (!cursor) return;
      cursor.style.transform = `translate(${event.clientX - 2}px, ${event.clientY - 1}px)`;
      cursor.style.opacity = "1";
      clearTimeout(hiding);
      hiding = setTimeout(() => (cursor.style.opacity = "0"), 1600);
    },
    true,
  );
  addEventListener("mousedown", () => document.getElementById("promo-cursor")?.classList.add("down"), true);
  addEventListener("mouseup", () => document.getElementById("promo-cursor")?.classList.remove("down"), true);
  window.__promoKeys = (labels) => {
    install();
    const keys = document.getElementById("promo-keys");
    keys.innerHTML = labels.map((label) => `<kbd>${label}</kbd>`).join("");
    keys.classList.add("shown");
    clearTimeout(window.__promoKeysTimer);
    window.__promoKeysTimer = setTimeout(() => keys.classList.remove("shown"), 900);
  };
  document.addEventListener("DOMContentLoaded", install);
});
const page = await context.newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
const reel = { folder: "frames", frames: [] };
const cdp = await context.newCDPSession(page);
cdp.on("Page.screencastFrame", ({ data, metadata, sessionId }) => {
  const file = join(work, reel.folder, `${String(reel.frames.length).padStart(6, "0")}.jpg`);
  writeFileSync(file, Buffer.from(data, "base64"));
  reel.frames.push({ file, at: metadata.timestamp });
  cdp.send("Page.screencastFrameAck", { sessionId }).catch(() => {});
});
const marks = {};
const mark = (name) => {
  marks[name] = Date.now() / 1000;
  console.log(`mark ${name}`);
};
const failed = async (what) => {
  await page.screenshot({ path: join(work, "failed.png") }).catch(() => {});
  writeFileSync(join(work, "failed.txt"), (await page.evaluate(() => document.body.innerText).catch(() => "")) + "\n\n" + JSON.stringify(events().slice(-30), null, 1));
  throw new Error(`${what} did not happen; see ${join(work, "failed.png")}`);
};
const until = async (what, fn, arg, timeout = 30000) => {
  const ok = await page.waitForFunction(fn, arg, { timeout, polling: 100 }).then(() => true, () => false);
  if (!ok) await failed(what);
};
const pointer = { x: viewport.width / 2, y: viewport.height + 40 };
const glide = async (x, y, ms = 650) => {
  const from = { ...pointer };
  const steps = Math.max(8, Math.round(ms / 16));
  for (let step = 1; step <= steps; step++) {
    const t = step / steps;
    const eased = t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
    await page.mouse.move(from.x + (x - from.x) * eased, from.y + (y - from.y) * eased);
    await sleep(16);
  }
  pointer.x = x;
  pointer.y = y;
};
const click = async (selector, { hold = 220, ms } = {}) => {
  const target = (typeof selector === "string" ? page.locator(selector) : selector).first();
  await target.waitFor({ state: "visible", timeout: 30000 }).catch(() => failed(String(selector)));
  const box = await target.boundingBox();
  await glide(box.x + box.width / 2, box.y + box.height / 2, ms);
  await sleep(hold);
  await target.click({ delay: 90 });
};
const type = async (text, { pace = 1 } = {}) => {
  for (const character of text) {
    await page.keyboard.type(character);
    const base = character === " " ? 95 : /[,.:;—]/.test(character) ? 140 : 55;
    await sleep((base + Math.random() * 45) * pace);
  }
};
const keys = async (labels, chord) => {
  await page.evaluate((labels) => window.__promoKeys?.(labels), labels);
  await sleep(160);
  await page.keyboard.press(chord);
};

const made = async (name, words, pace) => {
  const before = events().filter((event) => event.kind === "goal.created").length;
  const field = (await page.locator("#canvas .sp-field").count()) > 0 ? "#canvas .sp-field" : "#canvas .wb-composer-field";
  await click(field, { hold: 120 });
  mark(`${name}-typing`);
  await type(words, { pace });
  await sleep(350);
  await page.keyboard.press("Enter");
  mark(`${name}-sent`);
  await until(`the Keep of ${name}`, () => !!document.querySelector('#canvas .wb-ruling[data-ruling="Keep"]'), null, 240000);
  mark(`${name}-asked`);
  await sleep(1000);
  await click('#canvas .wb-ruling[data-ruling="Keep"]');
  const goal = events().filter((event) => event.kind === "goal.created")[before]?.payload.goal;
  const deadline = Date.now() + 30000;
  while (!events().some((event) => event.kind === "goal.ended" && event.payload.goal === goal) && Date.now() < deadline) await sleep(200);
  mark(`${name}-kept`);
};

const grant = async () => {
  const answered = new Set(events().filter((event) => event.kind === "consent.answered").map((event) => event.payload.consent));
  for (const asked of events().filter((event) => event.kind === "consent.asked" && !answered.has(event.payload.consent) && event.payload.call[1].integration !== "slack"))
    await page.evaluate(
      async ({ consent }) => {
        const token = new URL(location.href).searchParams.get("token");
        const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
        await new Promise((opened) => (socket.onopen = opened));
        socket.send(JSON.stringify({ kind: "consent.answer", payload: { consent, grant: "always" } }));
        await new Promise((later) => setTimeout(later, 200));
        socket.close();
      },
      { consent: asked.payload.consent },
    );
};
const visible = (selector) => page.locator(selector).filter({ visible: true });
const pick = async (index, value) => {
  const select = visible("cds-select").nth(index);
  const box = await select.boundingBox();
  await glide(box.x + box.width / 2, box.y + box.height / 2);
  await sleep(200);
  await page.mouse.down();
  await sleep(110);
  await page.mouse.up();
  await sleep(450);
  await select.evaluate((node, value) => {
    node.value = value;
    node.dispatchEvent(new CustomEvent("cds-select-selected", { detail: { value }, bubbles: true, composed: true }));
  }, value);
};
const shows = (what, pattern, timeout = 30000) => until(what, (source) => new RegExp(source).test(document.body.innerText), pattern.source, timeout);

const composer = async () => click(visible("#canvas .wb-composer-field, #canvas .sp-field"), { hold: 120 });

const granting = setInterval(() => grant().catch(() => {}), 150);
const start = new URL(url);
start.searchParams.set("theme", "g100");
await page.goto(start.toString());
if (!again) {
await until("the start prompt", () => document.activeElement?.id === "start-prompt", null, 60000);
await page.evaluate(() => document.fonts.ready);
await sleep(800);
await cdp.send("Page.startScreencast", { format: "jpeg", quality: 88, maxWidth: 2880, maxHeight: 1620, everyNthFrame: 1 });
await sleep(300);
mark("start");
await sleep(1200);
await type("open sqlgg");
await until("sqlgg among the completions", () => [...document.querySelectorAll(".sp-option .sp-option-title")].some((node) => node.textContent === "sqlgg"));
await sleep(700);
await page.keyboard.press("Enter");
await until("the trust prompt", () => !!document.querySelector("#trust-folder[open]"), null, 60000);
await sleep(400);
mark("trust");
await sleep(2400);
await click("#trust-folder-grant", { hold: 350 });
await until("the empty Agents canvas", () => !!document.querySelector('#canvas[data-view="start"] .sp-field') && !document.querySelector("#trust-folder[open]"), null, 60000);
await sleep(300);
mark("empty");
await sleep(1300);



await made("lab", asks.lab, 0.32);
await sleep(900);
await click(page.getByText("Open QueryLab", { exact: true }));
await sleep(1700);
mark("lab-open");

await click(visible(".cm-content").last(), { hold: 150 });
await page.keyboard.press("Meta+ArrowDown");
await sleep(300);
mark("lab-query");
await type("\n-- @add_user\nINSERT INTO users\n(id, name, email)\nVALUES\n(@id, @name, @email)\nON CONFLICT (id)\nDO NOTHING;", { pace: 0.42 });
await sleep(500);
await keys(["⌘", "S"], "Meta+s");
await shows("the dialect error", /OnConflict is not supported/);
mark("lab-error");
await sleep(2400);
await pick(1, "postgresql");
await shows("add_user on postgresql", /add_user[\s\S]*id : Int/);
mark("lab-dialect");
await sleep(2100);
await pick(0, "java");
await shows("the java signature", /public int add_user/);
mark("lab-language");
await sleep(1800);

await composer();
await keys(["⌘", "N"], "Meta+n");
await sleep(500);
await made("board", asks.board, 0.25);
await sleep(700);
await composer();
await keys(["⌘", "N"], "Meta+n");
await sleep(500);
await composer();
mark("show-typing");
await type(asks.show, { pace: 0.6 });
await sleep(300);
await page.keyboard.press("Enter");
await shows("the board's results", /\d+ passed · \d+ failed/, 60000);
mark("board-open");
await sleep(1800);
await click(page.getByText(failing, { exact: true }).filter({ visible: true }));
await shows("the diff of a failing test", new RegExp(`Diff of ${failing}\\.xml`));
mark("board-diff");
await sleep(2400);

await composer();
mark("layout-typing");
await type(asks.layout, { pace: 0.5 });
await sleep(300);
await page.keyboard.press("Enter");
mark("layout-sent");
await sleep(3400);
await page.screenshot({ path: join(work, "after-layout.png") });
mark("layout-done");

await keys(["⌘", "1"], "Meta+1");
await until("the Agents canvas", () => !!document.querySelector("#canvas .wb-composer-field, #canvas .sp-field"), null, 30000);
await sleep(700);
await keys(["⌘", "E"], "Meta+e");
await sleep(800);
await composer();
await keys(["⌘", "N"], "Meta+n");
await sleep(500);
await composer();
mark("agent-typing");
await type(asks.test, { pace: 0.6 });
await sleep(300);
await page.keyboard.press("Enter");
mark("agent-sent");
await until("the agent's diff", () => Number(document.querySelector('#modes [data-mode="Diff"] .wb-mode-count')?.textContent ?? "0") >= 1, null, 120000);
mark("agent-done");
await sleep(1000);
await keys(["⌘", "2"], "Meta+2");
await until("the review", () => !!document.querySelector("#canvas x-review x-diff") && !!document.querySelector('#canvas [data-ruling^="Accept"]'), null, 30000);
mark("review");
await sleep(3000);
await page.screenshot({ path: join(work, "review.png") });
await click('#canvas [data-ruling^="Accept"]');
await until("the bring-in row", () => !!document.querySelector('#canvas .wb-awaiting-row[data-waiting^="bring:teaide/"]'), null, 60000);
mark("accepted");
await sleep(1500);
await click('#canvas .wb-awaiting-row[data-waiting^="bring:teaide/"]');
await until("the bring-in preview", () => !!document.querySelector("#bring-in"), null, 30000);
mark("bring-preview");
await sleep(2400);
await page.screenshot({ path: join(work, "bring.png") });
await click("#bring-in");
await until("the merge", () => !document.querySelector('#canvas .wb-awaiting-row[data-waiting^="bring:"]'), null, 60000);
mark("brought");
await sleep(1500);
mark("end");
await cdp.send("Page.stopScreencast");
await sleep(300);
writeFileSync(join(work, "recording.json"), JSON.stringify({ marks, frames: reel.frames, errors }, null, 2));
}

const agents = async () => {
  const composing = () => page.locator("#canvas .wb-composer-field, #canvas .sp-field").count();
  await click('#modes [data-mode="Agents"]');
  const deadline = Date.now() + 2500;
  while (!(await composing()) && Date.now() < deadline) await sleep(150);
  if (await composing()) return;
  await keys(["⌘", "K"], "Meta+k");
  await until("the palette", () => /Part of a path/.test(document.body.innerHTML), null, 10000);
  await type(">Switch to Agents", { pace: 0.5 });
  await click(page.locator("#finder [role=option]").filter({ hasText: /Switch to Agents/ }));
};
const begin = async (folder, tidy = async () => {}) => {
  for (const name of Object.keys(marks)) delete marks[name];
  reel.folder = folder;
  reel.frames = [];
  await until("the workbench", () => !!document.querySelector("#canvas, #modes"), null, 60000);
  await page.evaluate(() => document.fonts.ready);
  await sleep(1500);
  if (await page.locator("#trust-folder[open]").count()) {
    await page.locator("#trust-folder-grant").click();
    await until("the trust prompt to close", () => !document.querySelector("#trust-folder[open]"), null, 30000);
  }
  if (!(await page.locator("#canvas .wb-composer-field, #canvas .sp-field").count())) await agents();
  await until("the Agents canvas", () => !!document.querySelector("#canvas .wb-composer-field, #canvas .sp-field"), null, 30000);
  await tidy();
  await sleep(1200);
  await cdp.send("Page.startScreencast", { format: "jpeg", quality: 88, maxWidth: 2880, maxHeight: 1620, everyNthFrame: 1 });
  await sleep(300);
  mark("start");
};
const end = async (name) => {
  mark("end");
  await cdp.send("Page.stopScreencast");
  await sleep(300);
  writeFileSync(join(work, name), JSON.stringify({ marks, frames: reel.frames, errors }, null, 2));
};
const ask = async (name, words, { fresh = false, pace = 0.55 } = {}) => {
  await composer();
  if (fresh) {
    await keys(["⌘", "N"], "Meta+n");
    await sleep(400);
    await composer();
  }
  mark(`${name}-typing`);
  await type(words, { pace });
  await sleep(250);
  await page.keyboard.press("Enter");
  mark(`${name}-sent`);
};

const command = async (name, words) => {
  await keys(["⌘", "K"], "Meta+k");
  await until("the palette", () => /Part of a path/.test(document.body.innerHTML), null, 10000);
  await sleep(650);
  await type(`>${words}`, { pace: 0.5 });
  await sleep(350);
  mark(`${name}-picked`);
  await page.keyboard.press("Enter");
};

if (again !== "live") {
await begin("frames2");
writeFileSync(join(project, "README.md"), readFileSync(join(project, "README.md"), "utf8").trimEnd() + "\n\n## Regression tests\n\nRun `./run_test` after a build: it compares every test/*.sql with its test/out/*.xml.\n");
await ask("terminal", asks.terminal, { fresh: true });
await until("the terminal", () => [...document.querySelectorAll('.wb-view[data-view="terminal"], .wb-view[data-view="terminals"]')].some((view) => view.checkVisibility()), null, 20000);
mark("terminal-shown");
await sleep(1600);
await ask("widgets", asks.widgets);
await until("the widgets list", () => [...document.querySelectorAll('.wb-view[data-view="widgets"]')].some((view) => view.checkVisibility()), null, 20000);
mark("widgets-shown");
await sleep(2000);

await ask("tiles", asks.tiles, { fresh: true });
await until("Live tiles", () => /workspace=tiles/.test(location.href) || !!document.querySelector(".tiles, .wb-tiles, x-tiles, [data-workspace='tiles']"), null, 30000);
mark("tiles-shown");
await sleep(2500);
await command("tiled", "tiling wm");
await until("the Tiling WM", () => /workspace=tiled/.test(location.href) || !!document.querySelector("[data-workspace='tiled'], .tiled, x-tiled"), null, 30000);
mark("tiled-shown");
await sleep(2300);
await page.screenshot({ path: join(work, "probe-tiled.png") });
await command("classic", "classic ide");
await sleep(1200);
await keys(["⌘", "1"], "Meta+1");
await until("the Agents canvas again", () => !!document.querySelector("#canvas .wb-composer-field, #canvas .sp-field"), null, 30000);
mark("back");
await sleep(1500);

await keys(["⌘", "2"], "Meta+2");
await sleep(700);
await click(visible("#canvas [role=tab], #canvas button, #canvas cds-tab, #canvas a").filter({ hasText: "Your changes" }));
await until("README.md among your changes", () => !!document.querySelector('#canvas .wb-review-file[data-file="README.md"]'), null, 20000);
mark("changes");
await sleep(900);
await click('#canvas .wb-review-file[data-file="README.md"] .wb-review-file-header [data-action="Stage"]');
await until("the staged group", () => !!document.querySelector('#canvas .wb-review-group[data-group="Staged for the next commit"]'), null, 20000);
await sleep(400);
await click("#canvas .wb-changes-message", { hold: 120 });
await type(asks.commit, { pace: 0.3 });
await sleep(300);
await click("#changes-commit-button");
await until("the commit", () => /Committed/.test(document.querySelector("#canvas .wb-changes-said")?.textContent ?? "") || /No changes of yours/.test(document.querySelector("#canvas")?.innerText ?? ""), null, 30000);
mark("committed");
await sleep(1200);

await click('[data-menu="branch"]');
await until("the branch picker", () => [...document.querySelectorAll('[data-menu="branch"] > *')].some((item) => /Agents' branches/.test(item.textContent)), null, 10000);
mark("branches");
await sleep(2200);
await click(page.locator('[data-menu="branch"] cds-header-menu-item', { hasText: "Show branches" }));
await until("the branches view", () => [...document.querySelectorAll('.wb-view[data-view="branches"]')].some((view) => view.checkVisibility()), null, 20000);
mark("branches-shown");
await sleep(2200);

await keys(["⌘", "1"], "Meta+1");
await sleep(600);
await ask("budget", asks.budget, { fresh: true });
await until("the budget stop", () => /Raise budget and continue/.test(document.querySelector("#canvas")?.innerText ?? ""), null, 60000);
mark("budget-stopped");
await sleep(1200);
await click(visible("#canvas cds-button, #canvas button, #canvas .wb-ruling").filter({ hasText: "Raise budget and continue" }));
await sleep(1100);
await click(page.getByText(/^Continue with/).filter({ visible: true }));
await until("the goal to finish", () => /41 regression tests/.test(document.querySelector("#canvas")?.innerText ?? ""), null, 60000);
mark("budget-done");
await sleep(1800);
await end("recording2.json");
}

if (again !== "extend") {
await begin("frames3", async () => {
  console.log("open panes", await page.evaluate(() => [...document.querySelectorAll('[data-pane][data-fold="open"]')].map((pane) => pane.dataset.pane).join(" ")));
  for (const [pane, chord] of [["right", "Meta+Alt+b"], ["bottom", "Meta+j"]])
    if (await page.locator(`[data-pane="${pane}"][data-fold="open"]`).count()) {
      await page.keyboard.press(chord);
      await sleep(500);
    }
});
await ask("widgets", asks.widgets, { fresh: true });
await until("the widgets list", () => [...document.querySelectorAll('.wb-view[data-view="widgets"]')].some((view) => view.checkVisibility()), null, 20000);
mark("widgets-shown");
await sleep(900);
const listed = (name) => page.locator('.wb-view[data-view="widgets"]').filter({ visible: true }).getByText(name, { exact: true });

await composer();
await keys(["⌘", "N"], "Meta+n");
await sleep(400);
await composer();
mark("todo-typing");
await type(asks.todo, { pace: 0.3 });
await sleep(350);
await page.keyboard.press("Enter");
mark("todo-sent");
await until("the Keep of TodoMVC", () => !!document.querySelector('#canvas .wb-ruling[data-ruling="Keep"]'), null, 240000);
mark("todo-asked");
await sleep(1300);
await click(listed("TodoMVC"));
const field = 'cds-text-input[placeholder="What needs to be done?"]';
await until("TodoMVC", () => [...document.querySelectorAll('cds-text-input[placeholder="What needs to be done?"]')].some((node) => node.checkVisibility()), null, 30000);
mark("todo-open");
await sleep(900);
const blur = () => page.evaluate(() => document.activeElement?.blur());
for (const todo of asks.todos) {
  await click(visible(field), { hold: 120 });
  await type(todo, { pace: 0.32 });
  await sleep(250);
  await page.keyboard.press("Enter");
  await until(`the todo ${todo}`, (todo) => [...document.querySelectorAll("cds-checkbox")].some((box) => box.getAttribute("label-text") === todo), todo);
  await sleep(500);
}
mark("todo-added");
await click(visible(`cds-checkbox[label-text="${asks.todos[0]}"]`).getByText(asks.todos[0]));
await blur();
await shows("one todo done", /1 item left · 1 done/);
mark("todo-checked");
await sleep(1300);
await click(visible("cds-tab").filter({ hasText: /^\s*Active\s*$/ }));
await blur();
await sleep(300);
mark("todo-filtered");
await sleep(1600);
const goal = events().filter((event) => event.kind === "goal.created").at(-1)?.payload.goal;
await click('#canvas .wb-ruling[data-ruling="Keep"]');
const deadline = Date.now() + 30000;
while (!events().some((event) => event.kind === "goal.ended" && event.payload.goal === goal) && Date.now() < deadline) await sleep(200);
mark("todo-kept");
await sleep(1600);

mark("slack-picking");
await click(listed("SlackApp"));
await until("the Slack screen", (channel) => document.body.innerText.includes(channel), asks.channel, 60000);
mark("slack-open");
await sleep(700);
await click(visible('[aria-label="Screens layout"], [title="Screens layout"]'));
await glide(1180, 560, 500);
await sleep(700);
if (!(await page.evaluate(() => [...document.querySelectorAll('cds-search[placeholder^="Search messages"]')].some((search) => search.checkVisibility() && search.getBoundingClientRect().left < 150))))
  await keys(["⌘", "B"], "Meta+b");
await sleep(900);
mark("slack-wide");
await sleep(1800);
const opened = () => page.evaluate((channel) => [...document.querySelectorAll(`cds-text-input[placeholder="Message ${channel}"]`)].some((node) => node.checkVisibility()), asks.channel);
const historyPause = 61000;
if (!(await opened())) {
  mark("slack-cooling");
  await sleep(historyPause);
  mark("slack-cooled");
  await click(visible("cds-link").filter({ hasText: new RegExp(`^\\s*${asks.channel}\\s*$`) }));
}
await until("the channel's message field", (channel) => [...document.querySelectorAll(`cds-text-input[placeholder="Message ${channel}"]`)].some((node) => node.checkVisibility()), asks.channel, 30000);
await sleep(3000);
if (await page.evaluate(() => /Slack refused/.test(document.body.innerText))) await failed("the channel's history");
mark("slack-channel");
await sleep(2400);
const dry = process.argv.includes("--dry");
if (!dry) await sleep(historyPause);
await click(visible(`cds-text-input[placeholder="Message ${asks.channel}"]`), { hold: 150 });
mark("slack-typing");
await type(asks.post, { pace: 0.6 });
await sleep(400);
if (dry) {
  mark("slack-typed");
  await sleep(1800);
  await end("recording3.json");
  clearInterval(granting);
  await page.close();
  stopAll();
  await finish(browser, work);
  await browser.close();
  process.exit(0);
}
await page.keyboard.press("Enter");
mark("slack-sent");
const settled = async (probe, arg, timeout) => {
  const stop = Date.now() + timeout;
  while (Date.now() < stop) {
    if (await page.evaluate(probe, arg).catch(() => false)) return true;
    await sleep(150);
  }
  return false;
};
const asking = () => !!document.querySelector('#notices [data-pending^="consent:"]');
const posted = (post) => document.body.innerText.includes(post) && !document.body.innerText.includes(`Sending: ${post}`);
await settled((post) => !!document.querySelector('#notices [data-pending^="consent:"]') || (document.body.innerText.includes(post) && !document.body.innerText.includes(`Sending: ${post}`)), asks.post, 30000);
if (await page.evaluate(asking)) {
  mark("consent-asked");
  await sleep(1300);
  await click(visible('#notices [data-pending^="consent:"] cds-actionable-notification-button')).catch(() => {});
  if (await settled(() => /^Allow slack/.test(document.querySelector("#queue cds-modal-heading")?.innerText ?? ""), null, 20000)) {
    mark("consent-card");
    await sleep(2600);
    await click(page.locator("#queue cds-modal-footer-button", { hasText: /^\s*Allow once\s*$/ })).catch(() => {});
    await settled(() => !/^Allow slack/.test(document.querySelector("#queue cds-modal-heading")?.innerText ?? ""), null, 20000);
    await sleep(150);
    await page.keyboard.press("Escape");
  }
}
await settled(posted, asks.post, 30000);
mark("slack-posted");
await sleep(2600);
await end("recording3.json");
}

clearInterval(granting);
await page.close();
stopAll();
await finish(browser, work);
await browser.close();
process.exit(0);
