// A worktree named by its folder takes the chat, on a person's own home folder (no scratch search roots): a repository
// and its worktrees are one project, so the access given to it covers them wherever they lie, and the chat lands in the worktree itself,
// not in the main folder. A chat already in the project goes on in the worktree it names. Replay only, a scratch home.
// Usage: node chat-move-worktree.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-move-worktree-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "state");
const work = join(scratch, "Work");
const env = {
  ...process.env,
  HOME: scratch,
  SHELL: "/bin/sh",
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: work,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
delete env.TEAIDE_PROJECT_SEARCH_ROOTS;
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
const repository = (path) => {
  mkdirSync(path, { recursive: true });
  const git = (...args) => execFileSync("git", ["-C", path, ...args], { stdio: "ignore" });
  git("init", "-b", "main");
  git("config", "user.name", "Fixture");
  git("config", "user.email", "fixture@example.invalid");
  writeFileSync(join(path, "README.md"), "sqlgg: a SQL code generatr\n");
  git("add", "README.md");
  git("commit", "-m", "Fixture");
  mkdirSync(join(path, ".teaide"), { recursive: true });
  return path;
};
const program = (lines) => ["```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "import Node", "", "", "main : Task String String", "main =", ...lines, "```"].join("\n");
const moves = (folder) => program([`    Node.moveChat { project = "${folder}" }`, '        |> mapErr (\\_ -> "it did not move")', '        |> map (\\_ -> "moved")']);

const alpha = repository(join(work, "alpha"));
const mono = repository(join(work, "mono"));
const inside = join(mono, ".worktrees", "no-ai");
const beside = join(work, "mono-beside");
for (const [path, branch] of [[inside, "no-ai"], [beside, "beside"]]) execFileSync("git", ["-C", mono, "worktree", "add", "-q", "-b", branch, path], { stdio: "ignore" });
// Work left in the worktree before the chat came: a changed file, a new one and a deleted one; the main folder stays clean.
const inThere = (...args) => execFileSync("git", ["-C", inside, ...args], { stdio: "ignore" });
writeFileSync(join(inside, "old.txt"), "gone soon\n");
inThere("add", "old.txt");
inThere("commit", "-m", "Old");
rmSync(join(inside, "old.txt"));
writeFileSync(join(inside, "README.md"), "sqlgg: a SQL code generator\nIt reads queries.\n");
writeFileSync(join(inside, "permit.ml"), "type permit = Permit of string\n");
const diffed = "Show me the diff";
const first = `Open the worktree ${inside}`;
const second = "Now go on in the beside branch";
const script = join(scratch, "window.json");
writeFileSync(script, JSON.stringify({
  questions: [
    { question: first, turns: [{ reply: moves(inside) }, { reply: "This is the no-ai worktree." }, { reply: "This is the no-ai worktree." }] },
    { question: diffed, turns: [
      { reply: program(["    Node.showDiff", '        |> mapErr (\\_ -> "no diff")', '        |> map (\\_ -> "shown")']) },
      { reply: "Three files are not committed." }, { reply: "Three files are not committed." },
    ] },
    { question: second, turns: [{ reply: moves("beside") }, { reply: "The chat is in mono-beside." }] },
  ],
}));

let browser;
let page;
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
try {
  invoke(["open", mono, "--json"]);
  const address = new URL(JSON.parse(invoke(["open", alpha, "--json"])).project.url);
  address.searchParams.set("workspace", "home");
  writeFileSync(join(alpha, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script }));
  browser = await chromium.launch({ channel: "chrome", headless: true });
  page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  const say = page.locator("#ch-say");
  const header = page.locator(".ch-title .ch-workspace");
  const reads = (locator, words, timeout = 30000) => locator.filter({ hasText: words }).first().waitFor({ timeout }).then(() => true, () => false);
  await page.locator("[data-chat-new]").click();
  await say.fill(first);
  await say.press("Enter");
  check("named by its folder, a worktree inside a known project takes the chat", await reads(header, /^mono · no-ai$/), await page.locator(".ch-main").innerText());
  check("with no question about access", (await page.getByText(/Allow TeaIDE to find/).count()) === 0);
  await page.waitForTimeout(1500);
  if (screenshots) await page.screenshot({ path: join(screenshots, "move-worktree-1440.png") });
  await say.fill(diffed);
  await say.press("Enter");
  const button = page.locator(".ch-changed").last();
  check("asked for the diff, the chat shows what the branch holds uncommitted", await reads(button, /Changed 3 files/), await page.locator(".ch-main").innerText());
  if (screenshots) await page.screenshot({ path: join(screenshots, "worktree-diff-button-1440.png") });
  await button.click();
  const rows = page.locator(".ed-cf-row");
  await rows.first().waitFor();
  assert.deepEqual((await rows.evaluateAll((all) => all.map((row) => row.dataset.file))).sort(), ["README.md", "old.txt", "permit.ml"]);
  check("they stand apart from the chat's own edits", await reads(page.getByText("Not committed · 3"), /./));
  await page.locator('.ed-cf-row[data-file="README.md"] .ed-cf').click();
  check("a file opens as a diff", await reads(page.getByText("sqlgg: a SQL code generator"), /./));
  if (screenshots) {
    await page.screenshot({ path: join(screenshots, "worktree-diff-1440.png") });
    await page.setViewportSize({ width: 390, height: 844 });
    await page.waitForTimeout(600);
    await page.screenshot({ path: join(screenshots, "worktree-diff-390.png") });
    await page.setViewportSize({ width: 1440, height: 900 });
  }
  await page.keyboard.press("Escape");
  if ((await say.count()) === 0 || !(await say.isVisible())) await page.keyboard.press("Escape");
  await say.fill(second);
  await say.press("Enter");
  check("a chat of the project goes on in another of its worktrees, named by its branch alone", await reads(header, /^mono · beside$/), await page.locator(".ch-main").innerText());
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
  if (page) console.log("thread: " + (await page.locator(".ch-main").innerText().catch(() => "")).slice(0, 1500));
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failed === 0 ? "chat-move-worktree: all passed" : `chat-move-worktree: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
