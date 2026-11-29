// Records TeaIDE's promo video: dist/promo/teaide-promo.mp4 and its 30 s cut, dist/promo/teaide-promo-30s.mp4.
// A copy of sqlgg (git clone of its current branch plus its built cli.exe, no .teaide/) is opened from the start
// screen of a core started with no folder, in temporary TEAIDE_HOME and TEAIDE_CONFIG, on the replay provider (no
// tokens). Playwright drives the shell at 2x and a CDP screencast records it; the intro, the window frame, the
// captions and the outro are HTML pages rendered in the same browser; ffmpeg assembles the cuts.
// Usage: node scripts/promo/record.mjs [--build <dune build dir>] [--sqlgg <repository>] [--keep <work dir>]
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
  const { full, short } = await assemble({ browser, work, out, recording: JSON.parse(readFileSync(join(work, "recording.json"), "utf8")), build, root, ffmpeg });
  console.log(`${full.file} (${full.length.toFixed(1)} s)\n${short.file} (${short.length.toFixed(1)} s)`);
};
if (option("assemble", undefined) !== undefined) {
  mkdirSync(out, { recursive: true });
  const browser = await chromium.launch({ channel: "chrome", headless: true });
  await finish(browser, resolve(option("assemble")));
  await browser.close();
  process.exit(0);
}
const work = option("keep", undefined) ?? realpathSync(mkdtempSync(join(tmpdir(), "teaide-promo-")));
rmSync(work, { recursive: true, force: true });
for (const folder of ["home", "config", "elsewhere", "frames", "media"]) mkdirSync(join(work, folder), { recursive: true });
mkdirSync(out, { recursive: true });
const project = join(work, "dev/Work/sqlgg");
const identity = { GIT_AUTHOR_NAME: "Dev", GIT_AUTHOR_EMAIL: "dev@example.com", GIT_COMMITTER_NAME: "Dev", GIT_COMMITTER_EMAIL: "dev@example.com" };
const git = (cwd, ...args) => execFileSync("git", args, { cwd, env: { ...process.env, ...identity }, stdio: ["ignore", "pipe", "pipe"] }).toString().trim();
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

const branch = git(source, "branch", "--show-current");
mkdirSync(dirname(project), { recursive: true });
execFileSync("git", ["clone", "-q", "--local", "--no-hardlinks", "--branch", branch, source, project]);
rmSync(join(project, ".teaide"), { recursive: true, force: true });
mkdirSync(join(project, "_build/default/src"), { recursive: true });
cpSync(join(source, "_build/default/src/cli.exe"), join(project, "_build/default/src/cli.exe"));
writeFileSync(join(project, ".git/info/exclude"), "/.teaide/\n", { flag: "a" });
mkdirSync(join(work, "bin"));
symlinkSync(join(project, "_build/default/src/cli.exe"), join(work, "bin/sqlgg"));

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
  test: "Add a test for the COALESCE function",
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
  ],
  widgets: [
    { widget: "query lab", turns: [widgetTurn("A Query Lab: the SQL left, cli.exe's answer right, with each query's signature, parameters and row type, and errors at their line.", "QueryLab.elm", 2.4), widgetTurn("The same Query Lab, tightened.", "QueryLab.elm", 1.2)] },
    { widget: "regression board", turns: [widgetTurn("A Regression Board: every test's SQL through cli.exe -gen xml, compared with its expected output.", "RegressionBoard.elm", 1.4), widgetTurn("The same board, tightened.", "RegressionBoard.elm", 1)] },
  ],
  critiques: [critique("QueryLab"), critique("RegressionBoard")],
  arrangements: [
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
mkdirSync(join(project, ".teaide"));
writeFileSync(join(work, "replay.json"), JSON.stringify(replay, null, 2));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(work, "replay.json") }));
const catalog = JSON.parse(execFileSync(join(build, "integrations/teaide_mcp.exe"), ["catalog"], { encoding: "utf8" }));
for (const entry of catalog.integrations) entry.use = entry.name === "terminal" ? "live" : ["workspace", "git"].includes(entry.name) ? entry.use : "off";
writeFileSync(join(project, ".teaide/integrations.json"), JSON.stringify(catalog, null, 2));
const entry = { id: "p1", path: project, device: statSync(project).dev, inode: statSync(project).ino };
writeFileSync(join(work, "home/projects.json"), JSON.stringify({ next: 2, projects: [entry] }));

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
};
const core = spawn(join(build, "core/bin/main.exe"), ["--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { cwd: join(work, "elsewhere"), env, detached: true, stdio: ["ignore", "pipe", "inherit"] });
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
const frames = [];
const cdp = await context.newCDPSession(page);
cdp.on("Page.screencastFrame", ({ data, metadata, sessionId }) => {
  const file = join(work, "frames", `${String(frames.length).padStart(6, "0")}.jpg`);
  writeFileSync(file, Buffer.from(data, "base64"));
  frames.push({ file, at: metadata.timestamp });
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

const start = new URL(url);
start.searchParams.set("theme", "g100");
await page.goto(start.toString());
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
  for (const asked of events().filter((event) => event.kind === "consent.asked" && !answered.has(event.payload.consent)))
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
const granting = setInterval(() => grant().catch(() => {}), 150);

await made("lab", asks.lab, 0.32);
await sleep(900);
await click(page.getByText("Open QueryLab", { exact: true }));
await sleep(1700);
mark("lab-open");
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

const composer = async () => click(visible("#canvas .wb-composer-field, #canvas .sp-field"), { hold: 120 });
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

clearInterval(granting);
await cdp.send("Page.stopScreencast");
await sleep(300);
writeFileSync(join(work, "recording.json"), JSON.stringify({ marks, frames, errors }, null, 2));
await page.close();
stopAll();
await finish(browser, work);
await browser.close();
process.exit(0);
