// The Share button is there as soon as Home is, on a fresh project, and the core keeps answering while it starts. Two
// fresh projects in one scratch home. On the first start the home has compiled nothing yet; the pack's apps (Share,
// Devices, Waiting for you) build first, without waiting for integrations, so Share shows within a second of Home. The
// second project's core starts cold with every widget already compiled in the home and compiles nothing: Share shows
// within a second of Home. The core's slowest answer while each starts is printed; it stays under a second (synchronous
// git reads at start still hold it for a few hundred ms). No page errors.
// Usage: node widgets-fast.mjs [build dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readdirSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-widgets-fast-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "state");
const env = {
  ...process.env,
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
  TEAIDE_TEAM_STORE: "file",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 25000 });
setTimeout(() => {
  console.log("FAIL  the run took more than four minutes");
  process.exit(1);
}, 240000).unref();

const fresh = (name) => {
  const repo = join(scratch, name);
  mkdirSync(repo);
  const git = (...args) => execFileSync("git", ["-C", repo, ...args], { stdio: "ignore" });
  git("init", "-b", "main");
  git("config", "user.name", "Fixture");
  git("config", "user.email", "fixture@example.invalid");
  writeFileSync(join(repo, "README.md"), `${name}: a SQL code generator\n`);
  git("add", "README.md");
  git("commit", "-m", "Fixture");
  return repo;
};

let browser;
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const started = async (repo) => {
  const url = new URL(JSON.parse(invoke(["open", repo, "--json"])).project.url);
  url.searchParams.set("workspace", "home");
  const slowest = { took: 0, sampling: true };
  const sampled = (async () => {
    while (slowest.sampling) {
      const from = performance.now();
      await fetch(new URL(`/sw.js?at=${from}`, url), { cache: "no-store" }).then((answer) => answer.arrayBuffer(), () => undefined);
      slowest.took = Math.max(slowest.took, performance.now() - from);
      await new Promise((settle) => setTimeout(settle, 50));
    }
  })();
  const errors = [];
  const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" })).newPage();
  page.on("pageerror", (error) => errors.push(`${error}`));
  await page.goto(url.href);
  await page.locator(".hs-dock").waitFor({ timeout: 30000 });
  const shown = Date.now();
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.locator(".hs-appbar [data-share]").waitFor({ timeout: 30000 });
  const share = Date.now() - shown;
  await page.waitForTimeout(3000);
  slowest.sampling = false;
  await sampled;
  await page.context().close();
  return { share, slowest: Math.round(slowest.took), errors };
};
try {
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const first = await started(fresh("first"));
  check("on the home's first start, Share shows within a second of Home", first.share < 1000, `${first.share} ms`);
  console.log(`info  the home's first start: the core's slowest answer took ${first.slowest} ms`);
  const kept = await (async () => {
    let held = 0;
    let steady = 0;
    for (let waited = 0; waited < 180 && steady < 8; waited++) {
      await new Promise((settle) => setTimeout(settle, 500));
      const now = readdirSync(join(home, "compiled")).length;
      steady = now === held ? steady + 1 : 0;
      held = now;
    }
    return steady >= 8 && held > 5;
  })();
  check("the home keeps what it compiled", kept, readdirSync(join(home, "compiled")).length);
  const second = await started(fresh("second"));
  check("on a fresh project in that home, Share shows within a second of Home", second.share < 1000, `${second.share} ms`);
  check("and the core's slowest answer while it starts stays under a second", second.slowest < 1000, `${second.slowest} ms`);
  console.log(`info  a fresh project's start: the core's slowest answer took ${second.slowest} ms`);
  check("no page errors", [...first.errors, ...second.errors].length === 0, [...first.errors, ...second.errors].join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failed === 0 ? "widgets-fast: all passed" : `widgets-fast: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
