// A fresh install, the way a new person starts TeaIDE: the release build laid out as an installed tree (bin/teaide,
// bin/teaide-mcp, www, packs), a fresh config folder and home each time, nothing trusted by the test. Every case must
// reach a real Home (the prompt and the tiles) within a bound and show no error: (a) a git clone not trusted yet,
// (b) the same trusted, with a slow integration that takes 20 s to start beside git, (c) a folder that is not a git
// repository, (d) no git on the PATH at all, (e) the launcher (no folder), (f) an empty folder, (g) a tree without
// its packs folder (the built-in Home) and (h) a project whose own Home.elm does not compile (the built-in Home
// runs, the report is logged for Details); and the release build as dune leaves it, run (j) from its install folder,
// whose programs are links, and (k) straight from default/core/bin. In (c), (d) and (f) the Source control tile
// says it is not available instead of loading forever, and in every case Waiting for you lists no demo double's
// made-up items. Replay only: no model is asked anything.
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

const run = async ({ label, program = join(installed, "bin/teaide"), folder, trusted = false, path = process.env.PATH, unavailable = false, kept = false, integrations }) => {
  const state = join(scratch, "state-" + label.split(" ")[0].replace(/\W/g, ""));
  const env = { ...process.env, PATH: path, TEAIDE_CONFIG: join(state, "config"), TEAIDE_HOME: join(state, "home"), TEAIDE_KEYCHAIN: "memory" };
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
  await page.waitForTimeout(3000);
  text = await page.locator("body").innerText();
  const made = (await page.locator(".hs-wait-item").count()) + demo.filter((item) => text.includes(item)).length;
  check(`${label}: Waiting for you holds nothing made-up (demo doubles are off in a release)`, made === 0, `${made} found`);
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
await browser.close();
rmSync(scratch, { recursive: true, force: true });
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed in ${((Date.now() - began) / 1000).toFixed(0)} s`);
process.exit(failed.length === 0 ? 0 : 1);
