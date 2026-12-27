// A fresh install, the way a new person starts TeaIDE: the release build laid out as an installed tree (bin/teaide,
// bin/teaide-mcp, www, packs), a fresh config folder and home each time, nothing trusted by the test. Every case must
// reach a real Home (the prompt and the tiles) within a bound and show no error: (a) a git clone not trusted yet,
// (b) the same trusted, with a slow integration that takes 20 s to start beside git, (c) a folder that is not a git
// repository, (d) no git on the PATH at all, (e) the launcher (no folder), (f) an empty folder, (g) a tree without
// its packs folder (the built-in Home) and (h) a project whose own Home.elm does not compile (the built-in Home
// runs, the report is logged for Details); and the release build as dune leaves it, run (j) from its install folder,
// whose programs are links, and (k) straight from default/core/bin. In (c), (d) and (f) the Source control tile
// says it is not available instead of loading forever, and in every case Waiting for you lists no demo double's
// made-up items. Then (l) with no git on the PATH, in a development build where replay runs: a chat opens, the agent
// answers, calling it in for a lane says git is not installed, and the core and the chat go on; (m) the core killed
// outright leaves none of its teaide-mcp servers behind, and (n) neither does a teaide-mcp whose stdin another process
// still holds once its parent is gone; (o) with Home held back on its way to the page, after 10 s the shell says it is
// taking longer than it should, why, with Details, and Home replaces it when it comes. Replay only.
// Usage: node fresh-install.mjs [build dir, default _build_release] [screenshots dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { cpSync, existsSync, readFileSync, mkdirSync, mkdtempSync, readdirSync, realpathSync, rmSync, statSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { delimiter, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build_release"));
const shots = process.argv[3];
const bound = 15000;
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
for (const part of ["install/default/bin/teaide", "install/default/bin/teaide-mcp", "default/shell/www/index.html", "default/packs/home/Home.elm"])
  if (!existsSync(join(build, part))) {
    console.error(`${join(build, part)} is missing: dune build --root . --profile release --build-dir _build_release @default`);
    process.exit(2);
  }

const development = join(root, "_build/default/core/bin/main.exe");
if (!existsSync(development)) {
  console.error(`${development} is missing: dune build --root . @default`);
  process.exit(2);
}

const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-fresh-")));
const tree = (name, { packs }) => {
  const prefix = join(scratch, "tree-" + name);
  mkdirSync(join(prefix, "bin"), { recursive: true });
  for (const program of ["teaide", "teaide-mcp"]) cpSync(realpathSync(join(build, "install/default/bin", program)), join(prefix, "bin", program));
  cpSync(join(build, "default/shell/www"), join(prefix, "www"), { recursive: true, dereference: true });
  if (packs) cpSync(join(build, "default/packs"), join(prefix, "packs"), { recursive: true, dereference: true });
  return prefix;
};
const installed = tree("installed", { packs: true });
const packless = tree("packless", { packs: false });

const gitless = join(scratch, "gitless-bin");
mkdirSync(gitless);
for (const dir of process.env.PATH.split(delimiter))
  for (const name of existsSync(dir) ? readdirSync(dir) : [])
    if (name !== "git" && !existsSync(join(gitless, name)))
      try {
        if (statSync(join(dir, name)).isFile()) symlinkSync(join(dir, name), join(gitless, name));
      } catch {}
const gitlessShell = join(scratch, "gitless-login-shell");
writeFileSync(gitlessShell, '#!/bin/sh\n# A login shell on a computer without git: its PATH is the one it was started with.\nexec /bin/sh -c "$4"\n', { mode: 0o755 });

const origin = join(scratch, "origin");
mkdirSync(origin);
writeFileSync(join(origin, "README.md"), "# A small project\n");
execFileSync("git", ["init", "-q", "-b", "main"], { cwd: origin });
execFileSync("git", ["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-q", "--allow-empty", "-m", "First"], { cwd: origin });
execFileSync("git", ["add", "README.md"], { cwd: origin });
execFileSync("git", ["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-q", "-m", "Readme"], { cwd: origin });
const clone = (name) => {
  const folder = join(scratch, name);
  execFileSync("git", ["clone", "-q", origin, folder]);
  return folder;
};
const plain = (name, files) => {
  const folder = join(scratch, name);
  mkdirSync(folder);
  for (const [path, text] of Object.entries(files)) {
    mkdirSync(dirname(join(folder, path)), { recursive: true });
    writeFileSync(join(folder, path), text);
  }
  return folder;
};

const slow = join(scratch, "slow-mcp.mjs");
writeFileSync(slow, `setTimeout(() => {
  let buffer = "";
  process.stdin.on("data", (chunk) => {
    buffer += chunk;
    for (let at; (at = buffer.indexOf("\\n")) >= 0; ) {
      const line = buffer.slice(0, at);
      buffer = buffer.slice(at + 1);
      const message = JSON.parse(line);
      if (message.id === undefined) continue;
      const result = message.method === "initialize" ? { protocolVersion: "2025-03-26", capabilities: { tools: {} }, serverInfo: { name: "slow", version: "1" } } : { tools: [] };
      process.stdout.write(JSON.stringify({ jsonrpc: "2.0", id: message.id, result }) + "\\n");
    }
  });
}, 20000);
`);

const broken = `module Home exposing (main)

import Layer

main =
    Layer.program starter [] (
`;

const demo = ["Payment failed", "MOB-35", "MOB-31", "Stripe, Linear"];
const errors = ["did not build", "MODULE NOT FOUND", "NAMING ERROR", "TYPE MISMATCH", "Home could not start", "taking longer than it should", "has no layout"];
const browser = await chromium.launch({ channel: "chrome", headless: true });

const run = async ({ label, program = join(installed, "bin/teaide"), folder, trusted = false, path = process.env.PATH, unavailable = false, kept = false, integrations, after, profile = "release" }) => {
  const state = join(scratch, "state-" + label.split(" ")[0].replace(/\W/g, ""));
  const env = { ...process.env, PATH: path, TEAIDE_CONFIG: join(state, "config"), TEAIDE_HOME: join(state, "home"), TEAIDE_KEYCHAIN: "memory" };
  if (path === gitless) env.SHELL = gitlessShell;
  delete env.TEAIDE_TRUST;
  if (trusted) env.TEAIDE_TRUST = "yes";
  if (integrations !== undefined) {
    mkdirSync(join(folder, ".teaide"), { recursive: true });
    writeFileSync(join(folder, ".teaide/integrations.json"), JSON.stringify({ integrations }));
  }
  const began = Date.now();
  const core = start(program, ["core", ...(folder === undefined ? [] : [folder])], { cwd: folder ?? scratch, env, stdio: ["ignore", "pipe", "pipe"] });
  let printed = "";
  core.stdout.on("data", (chunk) => (printed += chunk));
  core.stderr.on("data", (chunk) => (printed += chunk));
  const address = await new Promise((done, failed) => {
    const timer = setInterval(() => {
      const found = printed.match(/TeaIDE: (http\S+)/);
      if (found) {
        clearInterval(timer);
        done(found[1]);
      } else if (Date.now() - began > 20000 || core.exitCode !== null) {
        clearInterval(timer);
        failed(new Error(`${label}: the core printed no address: ${printed}`));
      }
    }, 50);
  });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  const problems = [];
  page.on("pageerror", (error) => problems.push(error.message));
  await page.goto(address);
  const opened = Date.now();
  let home = false;
  let text = "";
  while (Date.now() - opened < bound && !home) {
    await page.waitForTimeout(200);
    text = await page.locator("body").innerText();
    home = (await page.locator(".hs-ask").count()) > 0 && (await page.locator(".hs-widget").count()) > 0;
  }
  const took = Date.now() - opened;
  check(`${label}: a real Home (the prompt and the tiles)`, home, `${(took / 1000).toFixed(1)} s from the page opening, ${((opened - began) / 1000).toFixed(1)} s to the address`);
  await page.waitForTimeout(1500);
  text = await page.locator("body").innerText();
  const shown = errors.filter((error) => text.includes(error));
  check(`${label}: no error on the screen`, shown.length === 0, shown.join(", "));
  check(`${label}: no page errors`, problems.length === 0, problems.join(" | "));
  const times = await page.locator("x-clock, x-overdue, time").evaluateAll((labels) => labels.filter((label) => label.checkVisibility()).map((label) => label.textContent.trim()));
  check(`${label}: no time on the screen reads NaN or is blank`, !text.includes("NaN") && times.every((time) => time !== "" && !time.includes("NaN")), times.join(", "));
  await page.waitForTimeout(3000);
  text = await page.locator("body").innerText();
  if (profile === "release") {
    const made = (await page.locator(".hs-wait-item").count()) + demo.filter((item) => text.includes(item)).length;
    check(`${label}: Waiting for you holds nothing made-up (demo doubles are off in a release)`, made === 0, `${made} found`);
  }
  if (unavailable) {
    const said = await page.getByText("Not available here").count().then(async (count) => {
      for (let i = 0; count === 0 && i < 120; i++) {
        await page.waitForTimeout(250);
        count = await page.getByText("Not available here").count();
      }
      return count > 0;
    });
    check(`${label}: the Source control tile says it is not available`, said);
  }
  if (kept) {
    const log = readFileSync(join(folder, ".teaide/log/events.jsonl"), "utf8");
    check(`${label}: the broken Home.elm is reported and the built-in Home runs`, log.includes('"workspace.failed"') && log.includes('"workspace.fell_back"'));
  }
  if (after) await after(page, core, label);
  if (shots) {
    mkdirSync(shots, { recursive: true });
    await page.screenshot({ path: join(shots, `fresh-${label.split(" ")[0].replace(/\W/g, "")}.png`) });
  }
  await page.close();
  const ended = new Promise((done) => core.once("exit", done));
  process.kill(-core.pid, "SIGTERM");
  await ended;
  return took;
};

const began = Date.now();
await run({ label: "(a) an untrusted git clone", folder: clone("untrusted") });
await run({
  label: "(b) a trusted git clone with a slow integration",
  folder: clone("trusted"),
  trusted: true,
  integrations: [
    { name: "git", title: "Git", category: "Code", use: "demo", demo: { command: "teaide-mcp", args: ["git"] } },
    { name: "slow", title: "Slow", category: "Other", use: "demo", demo: { command: process.execPath, args: [slow] } },
  ],
});
await run({ label: "(c) a folder that is not a git repository", folder: plain("not-git", { "notes.txt": "Plain notes.\n" }), trusted: true, unavailable: true });
await run({ label: "(d) no git on the PATH", folder: clone("no-git"), trusted: true, path: gitless, unavailable: true });
await run({ label: "(e) the launcher, no folder" });
await run({ label: "(f) an empty folder", folder: plain("empty", {}), trusted: true, unavailable: true });
await run({ label: "(g) an installed tree without its packs", program: join(packless, "bin/teaide"), folder: clone("packless") });
await run({ label: "(j) dune's install folder as built, its programs links", program: join(build, "install/default/bin/teaide"), folder: clone("dune-install") });
await run({ label: "(k) the core straight from the build folder", program: join(build, "default/core/bin/main.exe"), folder: clone("dune-default") });
await run({ label: "(h) a project whose Home.elm does not compile", folder: plain("broken-home", { "packs/home/Home.elm": broken }), trusted: true, kept: true });
const talked = clone("no-git-chat");
mkdirSync(join(talked, ".teaide"), { recursive: true });
const script = join(talked, ".teaide", "claude.json");
const replies = (words) => Array.from({ length: 6 }, () => ({ reply: words }));
writeFileSync(script, JSON.stringify({
  agent: { name: "Claude", brand: "claude", model: "Claude Sonnet 5.5" },
  questions: [
    { question: "what is in this project", turns: replies("A readme and nothing else yet.") },
    { question: "plan the readme", turns: replies("Planned.") },
  ],
  goals: [],
}));
writeFileSync(join(talked, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script, profiles: [["replay_model", { script }]] }));
await run({
  label: "(l) no git on the PATH: a chat, a replay turn and a lane (a development build, where replay runs)",
  program: development,
  profile: "development",
  folder: talked,
  trusted: true,
  path: gitless,
  unavailable: true,
  after: async (page, core, label) => {
    const said = (words, timeout = 30000) =>
      page.waitForFunction((words) => (document.querySelector(".ch-thread")?.textContent ?? "").includes(words), words, { timeout }).then(() => true, () => false);
    const say = async (words) => {
      await page.locator("#ch-say").fill(words);
      await page.locator("#ch-say").press("Enter");
    };
    await page.locator('.hs-dock [data-dock="view:threads"]').click();
    await page.getByRole("button", { name: "New chat in no-git-chat", exact: true }).click();
    check(`${label}: a new chat opens`, await page.locator("#ch-say").isVisible({ timeout: 15000 }).catch(() => false));
    await say("What is in this project?");
    check(`${label}: the agent answers a turn`, await said("A readme and nothing else yet.", 60000));
    await say("@Claude plan the readme");
    check(`${label}: starting a lane says git is not installed`, await said("git is not installed", 60000), await page.locator(".ch-thread").innerText().catch(() => ""));
    check(`${label}: the core is still up`, core.exitCode === null && core.signalCode === null);
    await say("What is in this project, again?");
    check(
      `${label}: the chat still answers after the lane was refused`,
      await page
        .waitForFunction((words) => (document.querySelector(".ch-thread")?.textContent ?? "").split(words).length > 2, "A readme and nothing else yet.", { timeout: 30000 })
        .then(() => true, () => false),
      await page.locator(".ch-thread").innerText().catch(() => ""),
    );
  },
});

const alive = (pid) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
};
const children = (pid) => {
  try {
    return execFileSync("pgrep", ["-P", String(pid)], { encoding: "utf8" }).split("\n").filter(Boolean).map(Number);
  } catch {
    return [];
  }
};
const named = (pid) => {
  try {
    return execFileSync("ps", ["-o", "command=", "-p", String(pid)], { encoding: "utf8" }).trim();
  } catch {
    return "";
  }
};
const gone = async (pids, within) => {
  const until = Date.now() + within;
  while (pids.some(alive) && Date.now() < until) await new Promise((done) => setTimeout(done, 200));
  return pids.filter(alive);
};
{
  const label = "(m) the core killed outright";
  const folder = clone("killed");
  const state = join(scratch, "state-m");
  const env = { ...process.env, TEAIDE_CONFIG: join(state, "config"), TEAIDE_HOME: join(state, "home"), TEAIDE_KEYCHAIN: "memory", TEAIDE_TRUST: "yes" };
  const core = start(join(installed, "bin/teaide"), ["core", folder], { cwd: folder, env, stdio: "ignore" });
  let servers = [];
  for (let until = Date.now() + 30000, settled = 0; settled < 8 && Date.now() < until; await new Promise((done) => setTimeout(done, 250))) {
    const now = children(core.pid).filter((pid) => named(pid).includes("teaide-mcp"));
    settled = now.length > 0 && now.length === servers.length ? settled + 1 : 0;
    servers = now;
  }
  check(`${label}: the core started its teaide-mcp servers`, servers.length > 0, `${servers.length} of them`);
  process.kill(core.pid, "SIGKILL");
  const left = await gone(servers, 10000);
  check(`${label}: no teaide-mcp it started outlives it`, left.length === 0, left.map(named).join(", "));
  for (const pid of left) process.kill(pid, "SIGKILL");
}
{
  const label = "(n) a teaide-mcp whose stdin another process still holds";
  const shell = start("/bin/sh", ["-c", 'sleep 600 | "$0" git & wait', join(installed, "bin/teaide-mcp")], { cwd: clone("held"), stdio: "ignore" });
  let server;
  for (const until = Date.now() + 10000; server === undefined && Date.now() < until; await new Promise((done) => setTimeout(done, 100)))
    server = children(shell.pid).find((pid) => named(pid).includes("teaide-mcp"));
  const holder = children(shell.pid).filter((pid) => pid !== server);
  process.kill(shell.pid, "SIGKILL");
  const left = await gone([server], 10000);
  check(`${label}: it ends once its parent is gone, though its stdin never closes`, server !== undefined && left.length === 0, server === undefined ? "it never started" : left.map(named).join(", "));
  for (const pid of [...left, ...holder]) if (alive(pid)) process.kill(pid, "SIGKILL");
}
{
  const label = "(o) Home held back past 10 s on its way to the page";
  const folder = clone("held-home");
  const state = join(scratch, "state-o");
  const env = { ...process.env, TEAIDE_CONFIG: join(state, "config"), TEAIDE_HOME: join(state, "home"), TEAIDE_KEYCHAIN: "memory", TEAIDE_TRUST: "yes" };
  const core = start(join(installed, "bin/teaide"), ["core", folder], { cwd: folder, env, stdio: ["ignore", "pipe", "pipe"] });
  let printed = "";
  core.stdout.on("data", (chunk) => (printed += chunk));
  core.stderr.on("data", (chunk) => (printed += chunk));
  for (const until = Date.now() + 20000; !/TeaIDE: (http\S+)/.test(printed) && Date.now() < until; ) await new Promise((done) => setTimeout(done, 50));
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  const held = [];
  let holding = true;
  let socket;
  await page.routeWebSocket(/\/ws\?/, (opened) => {
    socket = opened;
    const server = opened.connectToServer();
    server.onMessage((message) => {
      if (holding && /"kind":"display\.frame","payload":\{"surface":"Home(Workspace)?"/.test(message.toString())) held.push(message);
      else opened.send(message);
    });
  });
  const says = (words, timeout) => page.waitForFunction((words) => document.body.innerText.includes(words), words, { timeout }).then(() => true, () => false);
  await page.goto(printed.match(/TeaIDE: (http\S+)/)[1]);
  check(`${label}: it says Starting home at first`, (await says("Starting home", 5000)) && !(await page.locator("body").innerText()).includes("taking longer"));
  check(`${label}: after 10 s it says Home is taking longer than it should`, await says("Home is taking longer than it should", 16000));
  const overdue = await page.locator("body").innerText();
  check(`${label}: it says how long and why`, /The core has not sent Home in \d+ s\. Home runs, and the core has not drawn it yet\./.test(overdue), overdue.slice(0, 300));
  await page.getByText("Details", { exact: true }).click();
  check(`${label}: Details opens on what is still happening`, await page.locator(".wb-waiting").getByText("Home runs, and the core has not drawn it yet.").nth(1).isVisible({ timeout: 3000 }).catch(() => false));
  if (shots) {
    mkdirSync(shots, { recursive: true });
    await page.screenshot({ path: join(shots, "fresh-o-overdue.png") });
  }
  holding = false;
  for (const message of held.splice(0)) socket.send(message);
  const home = await page.waitForFunction(() => document.querySelector(".hs-ask") && document.querySelector(".hs-widget"), null, { timeout: 10000 }).then(() => true, () => false);
  check(`${label}: once Home arrives it replaces the message`, home && !(await page.locator("body").innerText()).includes("taking longer"));
  await page.close();
  const ended = new Promise((done) => core.once("exit", done));
  process.kill(-core.pid, "SIGTERM");
  await ended;
}

await browser.close();
rmSync(scratch, { recursive: true, force: true, maxRetries: 20, retryDelay: 250 });
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed in ${((Date.now() - began) / 1000).toFixed(0)} s`);
process.exit(failed.length === 0 ? 0 : 1);
