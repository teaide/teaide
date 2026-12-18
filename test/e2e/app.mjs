// TeaIDE.app, built by `make app`, end to end on a temporary TEAIDE_HOME and TEAIDE_CONFIG (never the person's).
// The bundle: its version, its parts in Contents/Helpers and Contents/Resources, only system libraries, a valid ad-hoc
// signature. The launcher's environment comes from the login shell when launchd starts it. Its core, started the way
// the launcher starts it (`TeaIDE --address`), draws General's Home in headless Chrome (the prompt and the dock) with no
// page errors; a copy of the taxonomy demo opens by words in a new chat, with a replay model, in the same window, and
// the chat moves into it; ending the launcher stops its core, the daemon it started, and the project's core. Then the real app, opened
// by LaunchServices as a double-click opens it (`open TeaIDE.app --args --smoke --open FOLDER`), checks its WKWebView
// window: the start screen, the folder opened in the same window, ⌘1 ⌘2 ⌘E ⌘J ⌘K ⌘P ⌘N ⌘/ reaching the page with no
// menu taking them, ⌘Q ⌘W, the Edit menu and full screen in the menus, no page errors; it quits as ⌘Q does, and its
// core and daemon are gone. The window shows for about half a minute; `--no-window` skips it.
// Usage: node test/e2e/app.mjs [dist/TeaIDE.app] [--no-window]
import { chromium } from "playwright-core";
import { execFileSync, spawnSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const app = resolve(process.argv.slice(2).find((given) => !given.startsWith("--")) ?? join(root, "dist/TeaIDE.app"));
const windowed = !process.argv.includes("--no-window");
const launcher = join(app, "Contents/MacOS/TeaIDE");
const core = join(app, "Contents/Helpers/teaide");
if (!existsSync(launcher) || !existsSync(core)) {
  console.error(`${app} is not built: run make app`);
  process.exit(2);
}
const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}

const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
const version = readFileSync(join(root, "VERSION"), "utf8").trim();
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-app-")));
const work = join(scratch, "work");
mkdirSync(work);
const project = join(work, "taxonomy");
execFileSync("git", ["clone", "-q", source, project]);
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\nnode_modules\n", { flag: "a" });
const isolated = (name) => {
  const home = join(scratch, name);
  mkdirSync(home);
  return { ...process.env, TEAIDE_HOME: home, GIT_CEILING_DIRECTORIES: scratch };
};
const daemonUp = (env) => spawnSync(core, ["daemon", "status"], { env, encoding: "utf8", timeout: 10000 }).status === 0;
const alive = (pid) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
};
const eventually = async (test, seconds) => {
  for (let waited = 0; waited < seconds * 10; waited++) {
    if (await test()) return true;
    await new Promise((done) => setTimeout(done, 100));
  }
  return false;
};

// The bundle
const plist = (key) => execFileSync("/usr/libexec/PlistBuddy", ["-c", `Print :${key}`, join(app, "Contents/Info.plist")], { encoding: "utf8" }).trim();
check(`the bundle is TeaIDE ${version}`, plist("CFBundleShortVersionString") === version && plist("CFBundleExecutable") === "TeaIDE", plist("CFBundleIdentifier"));
const said = JSON.parse(execFileSync(core, ["version", "--json"], { encoding: "utf8" }));
check("its core says the same version and builds its manifest from the bundle's own parts", said.version === version && /^[0-9a-f]{64}$/.test(said.build), said.build.slice(0, 12));
check(
  "the helpers, the shell, the packs and the skills are in place",
  ["Contents/Helpers/teaide-mcp", "Contents/Resources/www/index.html", "Contents/Resources/www/main.js", "Contents/Resources/www/kit.js", "Contents/Resources/packs/home/Home.elm", "Contents/Resources/skills/ui-ux-pro-max/data", "Contents/Resources/AppIcon.icns"].every((part) => existsSync(join(app, part))),
);
const libraries = ["Contents/MacOS/TeaIDE", "Contents/Helpers/teaide", "Contents/Helpers/teaide-mcp"].flatMap((program) =>
  execFileSync("otool", ["-L", join(app, program)], { encoding: "utf8" })
    .split("\n")
    .slice(1)
    .map((line) => line.trim().split(" ")[0])
    .filter(Boolean),
);
check("its programs link only libraries every Mac has", libraries.every((library) => /^\/(usr\/lib|System)\//.test(library)), [...new Set(libraries)].join(" "));
check("its ad-hoc signature verifies", spawnSync("codesign", ["--verify", "--strict", "--deep", app]).status === 0);

// The environment, from the login shell as when Finder starts the app
const environment = JSON.parse(execFileSync(launcher, ["--environment"], { encoding: "utf8", timeout: 20000 }));
check("started by launchd, the core gets the login shell's environment", /^the login shell /.test(environment.source) && environment.PATH.split(":").includes("/usr/bin"), environment.source);

// The core as the launcher starts it, in headless Chrome: General's Home, and a project opened by words in Chats
const headless = isolated("home-headless");
headless.TEAIDE_PROJECT_SEARCH_ROOTS = work;
const asked = "Open the taxonomy project";
const program = (said, call) =>
  [said, "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "import Node", "", "", "main : Task String String", "main =", `    ${call}`, '        |> mapErr (\\_ -> "it failed")', "```"].join("\n");
const replay = join(scratch, "replay.json");
writeFileSync(
  replay,
  JSON.stringify({
    goals: [
      {
        goal: asked,
        planner: [
          { reply: program("Looking for taxonomy.", 'Node.findProject { name = "taxonomy" } Node.findProjectOptions') },
          { reply: program("", `Node.openProject { path = "${project}" }`) },
          { reply: ["```json", JSON.stringify({ target: "project", no_work: "taxonomy is open." }), "```"].join("\n") },
        ],
      },
    ],
  }),
);
mkdirSync(join(headless.TEAIDE_HOME, "launcher", ".teaide"), { recursive: true, mode: 0o700 });
writeFileSync(join(headless.TEAIDE_HOME, "launcher", ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));
const running = start(launcher, ["--address"], { cwd: scratch, env: headless, stdio: ["pipe", "pipe", "inherit"] });
const printed = await new Promise((found) => {
  const lines = {};
  createInterface({ input: running.stdout }).on("line", (line) => {
    if (line.startsWith("core: ")) lines.core = Number(line.slice("core: ".length));
    if (line.startsWith("TeaIDE: ")) found({ ...lines, url: line.slice("TeaIDE: ".length) });
  });
  setTimeout(() => found(lines), 60000);
});
check("the launcher starts its core and reads its address", /^http:\/\/127\.0\.0\.1:\d+\/\?token=[0-9a-f]+&launcher=1$/.test(printed.url ?? "") && alive(printed.core ?? 0), `core ${printed.core}`);
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
page.on("pageerror", (error) => errors.push(String(error)));
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
await page.goto(printed.url);
check("the launcher draws General's Home with its prompt", await settled(() => document.querySelector(".hs-at-home #hs-ask-top")?.checkVisibility(), null, 60000));
check("and its four dock icons, with nothing of the old workbench", await page.evaluate(() => [...document.querySelectorAll(".hs-at-home .hs-dock [data-dock]")].filter(icon => icon.checkVisibility()).map(icon => icon.getAttribute("aria-label")).join() === "Chats,Editor,Terminal,Store" && !document.querySelector("#layout-menu, .wb-status, #rail")));
await page.locator('.hs-dock [data-dock="view:threads"]').click();
await page.locator("[data-chat-new]").click();
await page.locator("#ch-say").fill(asked);
await page.locator("#ch-say").press("Enter");
const moved = await page.locator(".ch-thread").getByText(/^Moved to taxonomy/).first().waitFor({ timeout: 60000 }).then(() => true, () => false);
check(
  "the taxonomy copy opens by words in the same window, and the chat moves into it",
  moved && new URL(page.url()).origin === new URL(printed.url).origin && (await page.locator(".ch-list section h2 strong").filter({ hasText: /^taxonomy$/ }).count()) === 1,
  await page.locator(".ch-thread").innerText().catch(() => ""),
);
const listed = JSON.parse(spawnSync(core, ["open", project, "--json"], { env: headless, encoding: "utf8", timeout: 20000 }).stdout || "{}");
const projectPort = listed.project?.url ? new URL(listed.project.url).port : "";
check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
await browser.close();
running.stdin.end();
check("ending the launcher stops its core", await eventually(() => !alive(printed.core), 10), `core ${printed.core}`);
check("and the daemon the start screen started", await eventually(() => !daemonUp(headless), 10));
check(
  "and the project's core",
  await eventually(async () => !(await fetch(`http://127.0.0.1:${projectPort}/`).then(() => true, () => false)), 15),
  `port ${projectPort}`,
);

// The real window, opened by LaunchServices as a double-click opens it
if (windowed) {
  const windowHome = isolated("home-window");
  const printedTo = join(scratch, "smoke.json");
  const passed = Object.entries(windowHome)
    .filter(([name]) => name.startsWith("TEAIDE_") || name === "GIT_CEILING_DIRECTORIES")
    .flatMap(([name, value]) => ["--env", `${name}=${value}`]);
  const smoke = spawnSync("open", ["-n", "-W", ...passed, "--stdout", printedTo, "--stderr", join(scratch, "smoke.err"), app, "--args", "--smoke", "--open", project], { encoding: "utf8", timeout: 400000 });
  const line = existsSync(printedTo) ? readFileSync(printedTo, "utf8").split("\n").find((text) => text.startsWith("{")) : undefined;
  const report = line ? JSON.parse(line) : { ok: false, checks: [], core: 0 };
  check("the app, opened as a double-click opens it, ran its checks and quit", line !== undefined && smoke.status === 0, `open ${smoke.status}${smoke.error ? ", " + smoke.error.message : ""}`);
  check("its core got the login shell's environment", /with the environment of the login shell /.test(readFileSync(join(windowHome.TEAIDE_HOME, "logs/app.log"), "utf8")));
  for (const found of report.checks) check(`window: ${found.name}`, found.ok, found.detail);
  check("quitting the app stops its core", report.core > 0 && (await eventually(() => !alive(report.core), 10)), `core ${report.core}`);
  check("and the daemon it started", await eventually(() => !daemonUp(windowHome), 10));
}

const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed${failed.length === 0 ? "" : `; the logs are in ${scratch}`}`);
if (failed.length === 0) rmSync(scratch, { recursive: true, force: true });
process.exit(failed.length === 0 ? 0 : 1);
