// A person's whole path at work, in one go: connect to a host over SSH, open its project, ask for a branch that is not
// there, then for the one that is, by its name; ask for the diff and open every file of it; go on after new edits and
// after the window is loaded again. The branch's worktree held uncommitted work before the chat came, and the main
// folder holds other edits that must never show. Replay on the host, behind a stand-in for ssh (fixtures/fake-ssh.mjs).
// Usage: node ssh-worktree-diff.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const here = dirname(fileURLToPath(import.meta.url));
const build = resolve(process.argv[2] ?? join(here, "../../_build/default"));
const shots = process.argv[3];
const core = join(build, "core/bin/main.exe");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-ssh-worktree-")));
const written = (path, text, mode) => {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, text, { mode });
};
const repository = (path) => {
  const git = (...args) => execFileSync("git", ["-C", path, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", ...args], { stdio: "ignore" });
  written(join(path, "README.md"), "sqlgg: a SQL code generatr\n");
  written(join(path, "old.txt"), "gone soon\n");
  written(join(path, "main.ml"), "let () = ()\n");
  written(join(path, ".gitignore"), ".teaide/\n.worktrees/\n");
  git("init", "-b", "main");
  git("add", ".");
  git("commit", "-m", "Fixture");
  return git;
};
const program = (lines) => ["```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "import Node", "", "", "main : Task String String", "main =", ...lines, "```"].join("\n");
const turned = (question, call, answer) => ({ question, turns: [{ reply: program(call) }, { reply: answer }, { reply: answer }] });
const moves = (name) => [`    Node.moveChat { project = "${name}" }`, '        |> mapErr (\\_ -> "it did not move")', '        |> map (\\_ -> "moved")'];
const shows = ["    Node.showDiff", '        |> mapErr (\\_ -> "no diff")', '        |> map (\\_ -> "shown")'];

const mac = join(scratch, "mac");
const host = join(scratch, "host");
repository(join(mac, "api"));
const mono = join(host, "mono");
const branch = "aa/billing-no-ai";
const worktree = join(mono, ".worktrees", "billing-no-ai");
const asks = {
  missing: "Go on in the biling branch",
  named: `Go on in the ${branch} branch`,
  diff: "Show me the diff",
  again: "And the diff now",
  reloaded: "The diff once more",
};
repository(mono)("worktree", "add", "-q", "-b", branch, worktree);
writeFileSync(join(mono, "main.ml"), 'let () = print_endline "main folder only"\n');
writeFileSync(join(worktree, "README.md"), "sqlgg: a SQL code generator\nIt reads queries.\n");
writeFileSync(join(worktree, "permit.ml"), "type permit = Permit of string\nlet short = 1\n" + `let long = { ${"country = None; ".repeat(30)}language }\n`);
rmSync(join(worktree, "old.txt"));
const script = join(host, "answers.json");
written(script, JSON.stringify({
  questions: [
    turned(asks.missing, moves("biling"), "There is no branch called biling."),
    turned(asks.named, moves(branch), "Done, this chat is in the worktree now."),
    turned(asks.diff, shows, "Three files are not committed."),
    turned(asks.again, shows, "Four files now."),
    turned(asks.reloaded, shows, "Still four files."),
  ],
}));
written(join(mono, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script }));
written(join(host, "bin", "claude"), "#!/bin/sh\n[ \"$1\" = auth ] && exec echo '{\"loggedIn\":true,\"email\":\"host@example.invalid\"}'\nexit 1\n", 0o755);
written(join(host, ".profile"), `export PATH="${host}/bin:$PATH"\n`);
written(join(mac, ".ssh", "config"), "Host devbox\n  HostName devbox.lan\n  User dev\n");
const ssh = join(scratch, "ssh");
written(
  ssh,
  `#!/bin/sh\nfor given in "$@"; do [ "$given" = "-G" ] && exec /usr/bin/ssh "$@"; done\nunset TEAIDE_HOME TEAIDE_PROJECTS TEAIDE_PROJECT_SEARCH_ROOTS\nexport HOME='${host}' SHELL=/bin/sh TEAIDE_CONFIG='${host}/.config/teaide' XDG_CONFIG_HOME='${host}/.config' PATH='${dirname(process.execPath)}:/usr/bin:/bin:/usr/sbin:/sbin'\nexec '${process.execPath}' '${join(here, "fixtures/fake-ssh.mjs")}' "$@"\n`,
  0o755,
);
const env = {
  ...process.env,
  HOME: mac,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_SSH: ssh,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "memory",
};
delete env.TEAIDE_PROJECT_SEARCH_ROOTS;
const teaide = (...args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 90000 });
const said = (words) => console.log("ok    " + words);

let browser;
let page;
try {
  const local = JSON.parse(teaide("open", join(mac, "api"), "--json")).project.url;
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
  page = await context.newPage();
  await page.goto(local);
  const top = page.locator("#hs-ask-top");
  await top.fill("connect ssh", { timeout: 40000 });
  await top.press("Enter");
  await page.locator(".cs-row", { hasText: "devbox" }).dblclick({ timeout: 15000 });
  const sheet = page.getByRole("dialog", { name: "Connected to devbox", exact: true });
  await sheet.waitFor({ timeout: 60000 });
  await sheet.locator(".cs-row", { hasText: "mono" }).click();
  const opens = context.waitForEvent("page", { timeout: 60000 });
  await sheet.getByRole("button", { name: "Open in a new window", exact: true }).click();
  page = await opens;
  await page.locator('.hs-dock [data-dock="view:threads"]').click({ timeout: 40000 });
  await page.getByRole("button", { name: "New chat in mono", exact: true }).click();
  said("the host's project opens over SSH");

  const say = page.locator("#ch-say");
  const thread = page.locator(".ch-thread");
  const header = page.locator(".ch-title .ch-workspace");
  const asked = async (question, answer) => {
    await say.fill(question);
    await say.press("Enter");
    await thread.getByText(answer, { exact: true }).waitFor({ timeout: 30000 });
    assert.equal(await page.getByText(/Allow TeaIDE to find/).count(), 0, "The host's own project asks for no access.");
  };
  await asked(asks.missing, "There is no branch called biling.");
  assert.doesNotMatch(await header.innerText(), /billing/, "A name that is not there moves the chat nowhere.");
  await asked(asks.named, "Done, this chat is in the worktree now.");
  await header.filter({ hasText: /^mono · (aa\/)?billing-no-ai$/ }).waitFor({ timeout: 15000 });
  said("after a wrong name, the right branch's name moves the same chat into its worktree at the first try");

  const row = (file) => page.locator(`.ed-cf-row[data-file="${file}"]`);
  const opened = async (files, shot) => {
    const button = page.locator(".ch-changed").last();
    await button.filter({ hasText: `Changed ${Object.keys(files).length} files` }).waitFor({ timeout: 15000 });
    if (shots) await page.screenshot({ path: join(shots, `ssh-worktree-${shot}-button.png`) });
    await button.click();
    await page.locator(".ed-cf-row").first().waitFor();
    const listed = await page.locator(".ed-cf-row").evaluateAll((all) => all.map((one) => one.dataset.file));
    assert.deepEqual(listed.sort(), Object.keys(files).sort(), "The worktree's files, and none of the main folder's.");
    for (const [file, words] of Object.entries(files)) {
      await row(file).locator(".ed-cf").click();
      await page.getByText(words).first().waitFor({ timeout: 10000 });
    }
    if (shots) await page.screenshot({ path: join(shots, `ssh-worktree-${shot}.png`) });
    await page.keyboard.press("Escape");
    if (!(await say.isVisible())) await page.keyboard.press("Escape");
    await say.waitFor();
  };
  const three = { "README.md": "sqlgg: a SQL code generator", "old.txt": "gone soon", "permit.ml": "type permit = Permit of string" };
  await asked(asks.diff, "Three files are not committed.");
  await opened(three, "diff");
  await page.locator(".ch-changed").last().click();
  await row("permit.ml").locator(".ed-cf").click();
  for (const [width, layout] of [[1440, "Unified"], [1440, "Split"], [390, "Unified"]]) {
    await page.setViewportSize({ width: 1440, height: 900 });
    if (await page.getByRole("button", { name: layout, exact: true }).isVisible()) await page.getByRole("button", { name: layout, exact: true }).click();
    await page.setViewportSize({ width, height: 900 });
    await page.waitForTimeout(500);
    if (width === 390 && !(await page.locator(".ed-body").isVisible())) await page.locator(".ed-hide").click();
    const lines = page.locator(".ed-body .ed-dl");
    await lines.filter({ hasText: "let long" }).waitFor();
    await page.locator(".ed-body").evaluate((body) => (body.scrollLeft = body.scrollWidth));
    const bare = await lines.evaluateAll((all) => {
      const body = all[0].closest(".ed-body").getBoundingClientRect();
      const right = (line) => { const range = document.createRange(); range.selectNodeContents(line.querySelector("code")); return range.getBoundingClientRect().right; };
      const split = all[0].parentElement.className === "ed-split";
      return all.filter((line) => right(line) > line.getBoundingClientRect().right + 1 || (!split && line.getBoundingClientRect().right < body.right - 20)).map((line) => line.textContent.slice(0, 40));
    });
    if (shots) await page.screenshot({ path: join(shots, `ssh-worktree-long-${layout}-${width}.png`) });
    assert.deepEqual(bare, [], `${layout} at ${width}: a line's colour runs to the end of its text, scrolled all the way too.`);
  }
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.keyboard.press("Escape");
  if (!(await say.isVisible())) await page.keyboard.press("Escape");
  await say.waitFor();
  said("a line longer than the window keeps its colour to the end: unified, split and on a phone");
  said("asked for the diff, the chat gives one button, and every uncommitted file of the branch opens");

  writeFileSync(join(worktree, "late.ml"), "let late = 1\n");
  await asked(asks.again, "Four files now.");
  await opened({ ...three, "late.ml": "let late = 1" }, "again");
  said("an edit made outside the chat is in the diff the next time it is asked for");

  await page.reload();
  await page.locator('.hs-dock [data-dock="view:threads"]').click({ timeout: 40000 });
  await page.locator(".ch-group", { hasText: "mono" }).getByText(asks.missing, { exact: true }).click();
  await header.filter({ hasText: /billing-no-ai$/ }).waitFor({ timeout: 40000 });
  await asked(asks.reloaded, "Still four files.");
  await opened({ ...three, "late.ml": "let late = 1" }, "reloaded");
  said("the window loaded again, the chat is still in the worktree and shows the same diff");
  assert.equal(execFileSync("git", ["-C", mono, "branch", "--show-current"], { encoding: "utf8" }).trim(), "main", "The main folder stays on its branch.");
} catch (error) {
  if (page) {
    console.log("page: " + (await page.locator("body").innerText().catch(() => "")).slice(0, 2500));
    if (shots) await page.screenshot({ path: join(shots, "ssh-worktree-failed.png") }).catch(() => {});
  }
  console.log("scratch:", scratch);
  throw error;
} finally {
  await browser?.close();
  try { teaide("disconnect", "devbox"); } catch (left) { console.log("left running:", left.message); }
  try { teaide("daemon", "stop"); } catch (left) { console.log("left running:", left.message); }
  try { execFileSync(join(host, ".teaide/current/bin/teaide"), ["daemon", "stop"], { env: { ...process.env, HOME: host, TEAIDE_HOME: join(host, ".teaide") }, timeout: 30000 }); } catch (left) { console.log("left running:", left.message); }
}
