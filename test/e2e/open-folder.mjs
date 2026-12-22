// Open a folder by words (board O, folder and open-wide): in a project's Home prompt, "open ~/dev/sqlgg" opens the
// Open a folder sheet at once under the prompt, the path in its field, the folders it names as matches and one line
// from the agent; the sheet ends above the dock with its actions in view. ⌘↩ switches to the roomy view: places,
// ~/dev's folders with git and when each changed, and a preview of real data (languages, last commit, files, chats,
// the README's first lines); ⌘↩ goes back. Esc closes it and keeps the words; Enter opens the folder as a project.
// At 1440×900, 1280×720 and 390×844, in a scratch HOME with one git repository with changes and one plain folder.
// Usage: node open-folder.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { start } from "./harness.mjs";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { createInterface } from "node:readline";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-open-folder-")));
const home = join(scratch, "home");
const git = (path, ...args) => execFileSync("git", ["-C", path, ...args], { encoding: "utf8" });
const repository = (path, files, subject) => {
  mkdirSync(path, { recursive: true });
  git(path, "init", "-q", "-b", "main");
  git(path, "config", "user.name", "Fixture");
  git(path, "config", "user.email", "fixture@example.invalid");
  for (const [name, text] of Object.entries(files)) {
    mkdirSync(join(path, name, ".."), { recursive: true });
    writeFileSync(join(path, name), text);
  }
  git(path, "add", ".");
  git(path, "commit", "-q", "-m", subject);
};
const sqlgg = join(home, "dev/sqlgg");
repository(
  sqlgg,
  {
    "README.md": "sqlgg: SQL Guided (code) Generator\n\nConverts SQL queries to type-safe code\nin OCaml, C++, Java and more.\n",
    "src/sqlgg.ml": "let () = print_endline \"sqlgg\"\n".repeat(40),
    "src/parser.ml": "let parse text = String.trim text\n".repeat(20),
    "test/cases.sql": "SELECT 1;\n".repeat(10),
    "build.sh": "dune build\n",
  },
  "Fix CTE with UNION",
);
writeFileSync(join(sqlgg, "build.sh"), "dune build\ndune runtest\n");
writeFileSync(join(sqlgg, "NOTES.txt"), "an untracked file\n");
mkdirSync(join(home, "dev/sqlgg-bench"), { recursive: true });
writeFileSync(join(home, "dev/sqlgg-bench/bench.ml"), "let () = ()\n");
const project = join(home, "work/current");
repository(project, { "README.md": "current\n" }, "First");

const tracked = git(sqlgg, "ls-files").trim().split("\n").length;
const changed = git(sqlgg, "status", "--porcelain").trim().split("\n").length;

const env = {
  ...process.env,
  HOME: home,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: home,
  TEAIDE_PROJECTS: join(home, "work"),
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env,
});
const url = await new Promise((done) => createInterface({ input: child.stdout }).once("line", (line) => done(line.replace(/^TeaIDE: /, ""))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];

const clear = (tab) =>
  tab.evaluate(() => {
    const dock = [...document.querySelectorAll(".hs-dock, .hs-tray")].filter((element) => element.getClientRects().length > 0 && getComputedStyle(element).display !== "none");
    const actions = [...document.querySelectorAll(".cs-sheet .cs-foot button")].map((button) => button.getBoundingClientRect());
    const overlaps = actions.filter((box) => dock.some((bar) => {
      const other = bar.getBoundingClientRect();
      return box.left < other.right && other.left < box.right && box.top < other.bottom && other.top < box.bottom;
    }));
    const inside = actions.every((box) => box.top >= 0 && box.bottom <= innerHeight + 0.5 && box.left >= 0 && box.right <= innerWidth + 0.5);
    return { actions: actions.length, overlaps: overlaps.length, inside };
  });

const opened = async (tab) => {
  const ask = tab.locator("#hs-ask-top");
  await ask.click();
  await ask.fill("open ~/dev/sqlgg");
  await ask.press("Enter");
  return tab
    .waitForFunction(() => [...document.querySelectorAll(".cs-sheet .cs-row b")].map((b) => b.textContent).join(",") === "sqlgg,sqlgg-bench", null, { timeout: 15000 })
    .then(() => true, () => false);
};

for (const [width, height, label] of [[1440, 900, "1440"], [1280, 720, "1280×720"], [390, 844, "390"]]) {
  const context = await browser.newContext({ viewport: { width, height }, ...(width < 600 ? { isMobile: true, hasTouch: true, deviceScaleFactor: 2 } : {}) });
  const tab = await context.newPage();
  tab.on("pageerror", (error) => errors.push(`${label}: ${error}`));
  await tab.goto(`${url}&workspace=home`);
  const ready = await tab.waitForFunction(() => !!document.querySelector(".wb-home #hs-ask-top"), null, { timeout: 120000 }).then(() => true, () => false);
  check(`${label}: the project's Home shows its prompt`, ready);
  check(`${label}: "open ~/dev/sqlgg" in the prompt opens Open a folder with the path and its matches`, await opened(tab));
  const sheet = await tab.evaluate(() => ({
    title: document.querySelector(".cs-sheet h2")?.textContent,
    field: document.querySelector("#cs-folder")?.value,
    focused: document.activeElement?.id,
    said: document.querySelector(".cs-say")?.textContent,
    details: [...document.querySelectorAll(".cs-sheet .cs-row small")].map((small) => small.textContent),
    chosen: document.querySelector(".cs-row.cs-on b")?.textContent,
    aside: document.querySelector(".cs-row.cs-on .cs-row-x")?.textContent,
    help: document.querySelector(".cs-sheet .cs-help")?.textContent,
    buttons: [...document.querySelectorAll(".cs-sheet .cs-foot button")].map((button) => button.textContent),
  }));
  check(
    `${label}: the sheet reads as the board: the field filled, sqlgg chosen with Enter, git and folder details, the agent's line, the help and the actions`,
    sheet.title === "Open a folder" &&
      sheet.field === "~/dev/sqlgg" &&
      sheet.focused === "cs-folder" &&
      sheet.said === "~/dev/sqlgg is a git repository on main. Enter opens it." &&
      sheet.details.join("|") === "~/dev/sqlgg · git repository · main|~/dev/sqlgg-bench · folder" &&
      sheet.chosen === "sqlgg" &&
      sheet.aside === "Enter" &&
      sheet.help.startsWith("Tab completes a folder, Enter opens it.") &&
      sheet.buttons.join(",") === "Ask an agent instead,Cancel,Open",
    JSON.stringify(sheet),
  );
  const compact = await clear(tab);
  check(`${label}: no action of the sheet meets the dock, and all are in the window`, compact.actions === 3 && compact.overlaps === 0 && compact.inside, JSON.stringify(compact));
  if (shots) await tab.screenshot({ path: join(shots, `folder-${label}.png`) });

  await tab.keyboard.press("Escape");
  const kept = await tab
    .waitForFunction(() => !document.querySelector(".cs-sheet") && document.querySelector("#hs-ask-top")?.value === "open ~/dev/sqlgg", null, { timeout: 5000 })
    .then(() => true, () => false);
  check(`${label}: Esc closes the sheet and keeps the words in the prompt`, kept);

  check(`${label}: Enter on the kept words opens the sheet again`, await opened(tab));
  await tab.keyboard.press("Meta+Enter");
  const roomy = await tab
    .waitForFunction(
      () => !!document.querySelector(".cs-roomy") && /SQL/.test(document.querySelector(".cs-preview")?.textContent ?? "") && /changed/.test(document.querySelector(".cs-list")?.textContent ?? ""),
      null,
      { timeout: 15000 },
    )
    .then(() => true, () => false);
  check(`${label}: ⌘↩ switches to the roomy view`, roomy);
  const wide = await tab.evaluate(() => ({
    rows: [...document.querySelectorAll(".cs-entry:not(.cs-entry-head)")].map((row) => [...row.querySelectorAll("[role=cell]")].map((cell) => cell.textContent)),
    chosen: document.querySelector(".cs-entry.cs-on .cs-name")?.textContent,
    places: [...document.querySelectorAll(".cs-place")].map((place) => place.textContent),
    title: document.querySelector(".cs-preview-title")?.textContent,
    line: document.querySelector(".cs-preview-line")?.textContent,
    languages: document.querySelector(".cs-lang-names")?.textContent,
    facts: [...document.querySelectorAll(".cs-facts dt")].map((dt) => dt.textContent + ": " + dt.nextElementSibling.textContent),
    readme: document.querySelector(".cs-readme pre")?.textContent,
  }));
  const facts = wide.facts.join("|");
  check(
    `${label}: the roomy list shows ~/dev with git state and when each changed`,
    JSON.stringify(wide.rows.map((row) => row.slice(0, 2))) === JSON.stringify([["sqlgg", `repository · main · ${changed} changed`], ["sqlgg-bench", "folder, no git"]]) &&
      wide.rows.every((row) => width < 600 || row[2] === "today") &&
      wide.chosen === "sqlgg" &&
      wide.places.includes("Home") &&
      wide.places.includes("dev"),
    JSON.stringify(wide),
  );
  check(
    `${label}: the preview shows real data: git, languages, last commit, files, chats and the README`,
    wide.title === "sqlgg" &&
      wide.line === `~/dev/sqlgg · git repository · main · ${changed} changed` &&
      /^OCaml \d+%SQL \d+%Shell \d+%$/.test(wide.languages ?? "") &&
      facts.includes("Last commit: Fix CTE with UNION · today") &&
      facts.includes(`Size: ${tracked} files · `) &&
      facts.includes("Chats: None in TeaIDE yet") &&
      wide.readme?.startsWith("sqlgg: SQL Guided (code) Generator\n\nConverts SQL queries"),
    JSON.stringify(wide),
  );
  const roomyClear = await clear(tab);
  check(`${label}: the roomy view's actions stay in view and off the dock`, roomyClear.actions === 3 && roomyClear.overlaps === 0 && roomyClear.inside, JSON.stringify(roomyClear));
  if (shots) await tab.screenshot({ path: join(shots, `open-wide-${label}.png`) });
  await tab.keyboard.press("Meta+Enter");
  check(
    `${label}: ⌘↩ goes back to the small sheet, its field focused`,
    await tab.waitForFunction(() => !document.querySelector(".cs-roomy") && !!document.querySelector(".cs-sheet .cs-row") && document.activeElement?.id === "cs-folder", null, { timeout: 10000 }).then(() => true, () => false),
  );
  if (width === 1440) {
    const before = new URL(tab.url()).port;
    await tab.keyboard.press("Enter");
    const went = await tab
      .waitForURL((address) => address.port !== before, { timeout: 120000 })
      .then(() => tab.waitForFunction(() => /sqlgg/.test(document.querySelector(".hs-place")?.textContent ?? ""), null, { timeout: 60000 }))
      .then(() => true, () => false);
    check(`${label}: Enter opens ~/dev/sqlgg as a project`, went, await tab.evaluate(() => (document.querySelector(".hs-place")?.textContent ?? "") + " | " + (document.querySelector(".cs-say")?.textContent ?? "")));
  }
  await context.close();
}

check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
