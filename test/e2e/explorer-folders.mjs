// The Explorer reads a folder when it is opened, never the whole project: a trusted scratch project shows its root,
// a folder deep inside opens level by level down to a file, a file made beside it appears, and with no window open the
// core asks its integrations nothing more.
// Usage: node explorer-folders.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const core = join(resolve(process.argv[2] ?? "../../_build/default"), "core/bin/main.exe");
const shots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-explorer-")));
const project = join(scratch, "project");
for (const folder of ["src/deep/inner", "docs"]) mkdirSync(join(project, folder), { recursive: true });
for (const file of ["README.md", "docs/a.md", "src/main.ml", "src/deep/inner/last.ml"]) writeFileSync(join(project, file), file + "\n");
execFileSync("git", ["-C", project, "init", "-q", "-b", "main"]);
const env = { ...process.env, TEAIDE_HOME: join(scratch, "state"), TEAIDE_CONFIG: join(scratch, "config"), XDG_CONFIG_HOME: join(scratch, "xdg"), TEAIDE_TRUST: "yes", TEAIDE_KEYCHAIN: "off" };
const teaide = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 60000 });
const wait = (ms) => new Promise((done) => setTimeout(done, ms));
const calls = () => (readFileSync(join(project, ".teaide/telemetry/spans.jsonl"), "utf8").match(/"integration\.call [a-z_.]+"/g) ?? []).length;

let failed = 0;
let browser;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${ok ? "" : " — " + detail}`);
};
try {
  const { url } = JSON.parse(teaide(["open", project, "--json"])).project;
  browser = await chromium.launch({ channel: "chrome", headless: true });
  for (const width of [1440, 390]) {
    const page = await browser.newPage({ viewport: { width, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
    await page.goto(url);
    await page.locator('[data-dock="view:explorer"]:visible').first().click();
    await page.locator('.ed-rail [data-rail="Files"]').click();
    const node = (path) => page.locator(`[data-surface="view:explorer"] [data-branch="${path}"]`);
    await node("src").first().waitFor({ timeout: 30000 });
    const known = await page.locator('[data-surface="view:explorer"] [data-branch]').evaluateAll((all) => all.map((one) => one.dataset.branch));
    if (width === 1440) check("the root shows, and nothing two folders down", known.includes("README.md") && known.includes("docs") && !known.some((path) => path.split("/").length > 2), known.join(" "));
    for (const folder of ["src", "src/deep", "src/deep/inner"]) {
      if ((await node(folder).first().getAttribute("data-fold")) === "collapsed") await node(folder).first().getByText(folder.split("/").pop(), { exact: true }).first().click();
      await page.waitForFunction((path) => document.querySelector(`[data-surface="view:explorer"] [data-branch="${path}"]`)?.dataset.fold === "expanded", folder, { timeout: 15000 });
    }
    await node("src/deep/inner/last.ml").first().waitFor({ state: "visible", timeout: 15000 });
    check(`${width}: a file three folders down is reached by opening them`, true);
    writeFileSync(join(project, `src/deep/inner/made-${width}.ml`), "\n");
    await node(`src/deep/inner/made-${width}.ml`).first().waitFor({ state: "visible", timeout: 20000 });
    check(`${width}: a file made outside TeaIDE appears in an open folder`, true);
    if (shots) await page.screenshot({ path: join(shots, `explorer-folders-${width}.png`) });
    await page.close();
  }
  await browser.close();
  await wait(5000);
  const before = calls();
  await wait(12000);
  check("with no window open nothing is read again", calls() === before, `${before} calls, then ${calls()}`);
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
} finally {
  await browser?.close().catch(() => {});
  try { teaide(["daemon", "stop"]); } catch {}
}
process.exit(failed ? 1 : 0);
