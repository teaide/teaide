// A pull request reviewed in a chat (docs/design/mockups/Editor.dc.html?start=pull): the agent opens it in a worktree of
// its own and suggests comments; the person reads them under their lines, edits one, removes one, adds one, and sends
// one review to GitHub, once. What GitHub refuses leaves the review as it was. The pull request's own Claude Code
// settings and servers never load, though the project is trusted. gh, GitHub's git and Claude Code are stand-ins.
// Usage: node pull-review.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const here = dirname(fileURLToPath(import.meta.url));
const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3] && resolve(process.argv[3]);
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-pull-review-")));
const bin = join(scratch, "bin");
mkdirSync(bin);
if (shots) mkdirSync(shots, { recursive: true });
const core = join(build, "core/bin/main.exe");

let failures = 0;
const check = (name, holds, detail = "") => {
  console.log(`${holds ? "ok   " : "FAIL "} ${name}${holds ? "" : ` — ${detail}`}`);
  if (!holds) failures += 1;
};

const board = JSON.parse(readFileSync(join(here, "fixtures/editor-sqlgg.json"), "utf8"));
const remote = join(scratch, "sqlgg.git");
const project = join(scratch, "sqlgg");
const author = join(scratch, "author");
const git = (folder, ...args) => execFileSync("git", ["-C", folder, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", ...args], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).trim();
const put = (folder, path, text) => {
  mkdirSync(dirname(join(folder, path)), { recursive: true });
  writeFileSync(join(folder, path), text);
};
git(scratch, "init", "-q", "--bare", "-b", "master", remote);
git(scratch, "init", "-q", "-b", "master", project);
for (const [path, text] of Object.entries(board.files)) put(project, path, text + "\n");
git(project, "add", ".");
git(project, "commit", "-qm", "Fixture");
git(project, "push", "-q", remote, "master");
const base = git(project, "rev-parse", "HEAD");
git(scratch, "clone", "-q", remote, author);
const changed = { "lib/schema.ml": board.schema + "\n", "lib/syntax.ml": board.syntax + "\n", "test/cte.sql": board.cte + "\n" };
for (const [path, text] of Object.entries(changed)) put(author, path, text);
git(author, "add", ".");
git(author, "commit", "-qm", "Check both branches of a UNION");
git(author, "push", "-q", "origin", "HEAD:refs/pull/212/head");
const commit = git(author, "rev-parse", "HEAD");
// GitHub over ssh, with the bare repository behind it.
writeFileSync(join(bin, "ssh-github"), `#!/bin/sh\nexec git-upload-pack ${remote}\n`, { mode: 0o755 });
git(project, "remote", "add", "origin", "git@github.com:acme/sqlgg.git");
git(project, "config", "core.sshCommand", join(bin, "ssh-github"));

const refusing = join(scratch, "refuses");
const posted = join(scratch, "posted.jsonl");
const page_ = "https://github.com/acme/sqlgg/pull/212#pullrequestreview-1";
writeFileSync(join(bin, "gh"), `#!${process.execPath}
const fs = require("node:fs");
const args = process.argv.slice(2);
if (args[0] === "pr") console.log(JSON.stringify({ title: "Check both branches of a UNION", author: { login: "mira" }, baseRefName: "master", headRefName: "cte-union", baseRefOid: "${base}", url: "https://github.com/acme/sqlgg/pull/212", statusCheckRollup: [{ __typename: "CheckRun", status: "COMPLETED", conclusion: "SUCCESS" }] }));
else if (fs.existsSync("${refusing}")) { fs.unlinkSync("${refusing}"); console.error("gh: Bad gateway (HTTP 502)"); process.exit(1); }
else { fs.appendFileSync("${posted}", JSON.stringify({ args, body: JSON.parse(fs.readFileSync(0, "utf8")) }) + "\\n"); console.log(JSON.stringify({ html_url: "${page_}" })); }
`, { mode: 0o755 });

const lineOf = (path, words) => changed[path].split("\n").findIndex((line) => line.includes(words)) + 1;
const comments = [
  { path: "lib/schema.ml", line: lineOf("lib/schema.ml", "failwith ("), text: "A wrong query ends the whole program here. Return an error that names the query instead." },
  { path: "lib/syntax.ml", line: lineOf("lib/syntax.ml", "let sa = infer_schema"), text: "Is UNION ALL meant to go through this check too?" },
  { path: "test/cte.sql", line: lineOf("test/cte.sql", "SELECT n, s FROM u"), text: "Please add the case that must fail: a different number of columns on each side." },
];
const words = "Good fix, thank you. One thing before it merges: a wrong query should give an error, not end the program.";
const summary = "It does what it says, and dune test passes here. One thing to fix: a wrong query now ends the whole program instead of giving an error. I also have a question and a missing test.";
const scenarios = [
  {
    words: "Review github.com/acme/sqlgg/pull/212",
    steps: [
      { tool: "node__open_pull_request", args: { pull: "https://github.com/acme/sqlgg/pull/212" }, expect: ["Pull request #212", commit] },
      { tool: "node__suggest_review", args: { answer: "ask_for_changes", words, comments: [...comments, { path: "lib/schema.ml", line: 9999, text: "Nowhere." }] }, expect: ["3 new comments", "lib/schema.ml:9999"] },
      { tool: "node__suggest_review", args: { answer: "ask_for_changes", words, comments: comments.slice(0, 1) }, expect: ["in the review already"] },
    ],
    done: summary,
  },
  { words: "Are you there", steps: [], done: "Yes, in the pull request's folder." },
];
const started = join(scratch, "started.jsonl");
for (const runtime of ["claude", "codex"]) writeFileSync(join(bin, runtime), `#!/bin/sh
"${process.execPath}" -e 'require("node:fs").appendFileSync("${started}", JSON.stringify({ runtime: "${runtime}", cwd: process.cwd(), args: process.argv.slice(1) }) + "\\n")' -- "$@"
FAKE_NATIVE_WIDGETS='${JSON.stringify(scenarios).replaceAll("'", "'\\''")}' exec "${process.execPath}" "${join(here, `fake-${runtime}-work.mjs`)}" "$@"
`, { mode: 0o755 });

const env = {
  ...process.env,
  PATH: bin + ":" + process.env.PATH,
  TEAIDE_LOGIN_PATH: bin + ":" + process.env.PATH,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "memory",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
put(project, ".teaide/model.json", JSON.stringify({ provider: "claude", model: "sonnet" }));
const lines = (path) => (existsSync(path) ? readFileSync(path, "utf8").trim().split("\n").filter(Boolean).map((line) => JSON.parse(line)) : []);
const until = async (find, what) => {
  for (let attempt = 0; attempt < 200; attempt += 1) {
    const found = await find();
    if (found) return found;
    await new Promise((done) => setTimeout(done, 100));
  }
  throw new Error("never: " + what);
};

let browser;
let page;
try {
  const address = JSON.parse(invoke(["open", project, "--json"])).project.url;
  browser = await chromium.launch({ channel: "chrome", headless: true });
  page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  const shot = async (name, on = page) => { if (shots) await on.screenshot({ path: join(shots, name + ".png") }); };
  await page.goto(address);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.getByRole("button", { name: "New chat in sqlgg", exact: true }).click();
  const say = page.locator("#ch-say");
  const thread = page.locator(".ch-thread");
  await say.fill(scenarios[0].words);
  await say.press("Enter");
  await thread.getByText(summary, { exact: true }).waitFor({ timeout: 60000 });
  const card = thread.locator(".ch-pull");
  const row = thread.locator('[data-review="open"]');
  await until(async () => /3 files/.test(await card.innerText()), "the card's counts");
  const said = (await card.innerText()).replace(/\s+/g, " ");
  check("the chat shows the pull request, who wants what, its size, its checks and where it is open",
    /^Check both branches of a UNION #212 mira wants to merge cte-union into master 3 files \+\d+ −\d+ Checks pass Opened in a folder of its own\. Your branch is untouched\.$/.test(said), said);
  check("and one review row, after the agent's words", (await row.innerText()).startsWith("Your review · 3 comments, not sent yet") && (await row.count()) === 1, await row.innerText());
  check("the person's own checkout and branches are as they were", git(project, "status", "--porcelain", "--untracked-files=no") === "" && git(project, "rev-parse", "HEAD") === base && git(project, "branch", "--show-current") === "master");
  await shot("pull-chat-1440");

  await row.click();
  const surface = page.locator("#ed");
  await surface.locator(".ed-remark").first().waitFor();
  const bar = surface.locator(".ed-review");
  const list = surface.locator(".ed-cf-row");
  check("the review opens on the first file, its comment under its line", (await surface.locator(".ed-remark").innerText()).replace(/\s+/g, " ") === `Claude suggests Not sent yet Edit Remove ${comments[0].text}`, await surface.locator(".ed-remark").innerText());
  check("the row above it is the line it is about", await surface.locator(".ed-remark").evaluate((note, line) => note.previousElementSibling.dataset.line === String(line), comments[0].line));
  check("the bar says what waits and offers to send it", /^3 files · \+\d+ −\d+ into master · 3 comments, not sent yet\s*Send review…$/.test((await bar.innerText()).replace(/\n/g, " ")), await bar.innerText());
  check("Changes names the pull request and lists its files with their comments, with nothing to accept or discard",
    /^#212 Check both branches of a UNION · by mira$/.test(await surface.locator(".ed-sub").innerText()) && (await list.count()) === 3 && (await surface.locator(".ed-cf-said").count()) === 3 && (await surface.locator("[data-rule], [data-rule-all], .ed-trust").count()) === 0, await surface.locator(".ed-side").innerText());
  check("a comment is as wide as what is seen, however long the lines are", await surface.locator(".ed-remark").evaluate((note) => note.getBoundingClientRect().width <= note.parentElement.clientWidth));
  await shot("pull-1440");

  const open = (path) => surface.locator(`.ed-cf-row[data-file="${path}"] .ed-cf`).click();
  const at = (path, needle) => surface.locator(`.ed-dl[data-line="${lineOf(path, needle)}"]`);
  await at("lib/schema.ml", "List.map2").hover();
  await at("lib/schema.ml", "List.map2").locator("[data-comment]").click();
  const box = page.locator("#ed-comment");
  await until(() => box.evaluate((area) => area === document.activeElement), "the comment box takes the keys");
  await box.press("Escape");
  await box.waitFor({ state: "detached" });
  check("Esc puts the box away and stays on the diff", (await surface.locator(".ed-dl").count()) > 0);
  await at("lib/schema.ml", "List.map2").locator("code").click();
  await surface.focus();
  await page.keyboard.press("c");
  await box.waitFor();
  await box.fill("Which type wins when they differ?");
  await shot("pull-comment-1440");
  await surface.getByRole("button", { name: "Add to review", exact: true }).click();
  await surface.locator(".ed-remark").filter({ hasText: "Which type wins" }).waitFor();
  check("a comment of the person's own joins the review under its line, and its box is gone", (await surface.locator(".ed-remark").filter({ hasText: "Which type wins" }).innerText()).startsWith("You") && (await box.count()) === 0);

  await open("lib/syntax.ml");
  await until(async () => (await surface.locator(".ed-remark").count()) === 1, "the other file and its one comment");
  await surface.locator(".ed-remark").getByRole("button", { name: "Remove" }).click();
  await surface.locator(".ed-remark").waitFor({ state: "detached" });
  await open("test/cte.sql");
  await surface.locator(".ed-remark").getByRole("button", { name: "Edit" }).click();
  await box.fill("Please add the case that must fail.");
  await box.press("Meta+Enter");
  await until(async () => (await surface.locator(".ed-remark").innerText().catch(() => "")).includes("must fail."), "the edited comment");
  const edited = await surface.locator(".ed-remark").innerText();
  check("an edited comment is the person's now", edited.startsWith("You") && !edited.includes("different number"), edited);

  await surface.locator('[data-review="send"]').click();
  const dialog = surface.getByRole("dialog");
  check("before it goes the person sees what goes, where and under whose name", (await dialog.innerText()).includes("It goes to GitHub under your name, with 3 comments on the lines. mira gets a notification.") && (await dialog.getByLabel("Ask for changes").isChecked()) && (await dialog.locator("textarea").inputValue()) === words, await dialog.innerText());
  check("the dialog covers the whole window", await dialog.evaluate((node) => { const box = node.parentElement.getBoundingClientRect(); return box.x === 0 && box.y === 0 && box.width === innerWidth && box.height === innerHeight; }));
  await shot("pull-send-1440");
  writeFileSync(refusing, "");
  await dialog.getByRole("button", { name: "Send to GitHub" }).click();
  await page.getByText("The review was not sent: gh: Bad gateway (HTTP 502)").first().waitFor({ timeout: 20000 });
  check("when GitHub refuses, the review and its words stay and can go again", (await dialog.locator("textarea").inputValue()) === words && (await dialog.getByRole("button", { name: "Send to GitHub" }).isEnabled()) && lines(posted).length === 0);
  await dialog.locator("[data-review=go]").evaluate((button) => { button.click(); button.click(); });
  await until(async () => /^Sent to GitHub · 3 comments · You asked for changes/.test((await bar.innerText()).replace(/\n/g, " ")), "the sent bar");
  check("once sent, the dialog is gone and the bar leads to GitHub", (await dialog.count()) === 0 && (await bar.getByRole("link", { name: "Open on GitHub" }).getAttribute("href")) === page_);
  await open("lib/schema.ml");
  check("sent comments can no longer be edited or removed here", (await surface.locator(".ed-link").count()) === 0 && (await surface.locator(".ed-remark").first().innerText()).includes("Sent"));
  await shot("pull-sent-1440");
  const reviews = lines(posted);
  check("GitHub got one review of the commit that was read, with the three comments on their lines", reviews.length === 1
    && reviews[0].args.join(" ") === "api --hostname github.com --method POST repos/acme/sqlgg/pulls/212/reviews --input -"
    && JSON.stringify(reviews[0].body) === JSON.stringify({ commit_id: commit, event: "REQUEST_CHANGES", body: words, comments: [
      { path: "lib/schema.ml", line: comments[0].line, side: "RIGHT", body: comments[0].text },
      { path: "test/cte.sql", line: comments[2].line, side: "RIGHT", body: "Please add the case that must fail." },
      { path: "lib/schema.ml", line: lineOf("lib/schema.ml", "List.map2"), side: "RIGHT", body: "Which type wins when they differ?" }] }), JSON.stringify(reviews));
  check("and the chat's row says it is sent", (await row.innerText()).startsWith("Review sent · 3 comments"), await row.innerText());

  await say.fill(scenarios[1].words);
  await say.press("Enter");
  await thread.getByText(scenarios[1].done, { exact: true }).waitFor({ timeout: 60000 });
  const runs = lines(started).filter((run) => run.runtime === "claude" && run.args[run.args.indexOf("--setting-sources") + 1] !== "" && run.args.includes("--setting-sources"));
  const sources = (run) => run.args[run.args.indexOf("--setting-sources") + 1];
  const [first, last] = [runs[0], runs.at(-1)];
  check("the first turn worked in the project, with its settings", first.cwd === project && sources(first) === "user,project,local", JSON.stringify([first.cwd, sources(first)]));
  check("the next works in the pull request's folder, and nothing there sets up the agent", last.cwd !== project && git(last.cwd, "rev-parse", "HEAD") === commit && sources(last) === "user", JSON.stringify([last.cwd, sources(last)]));

  const second = join(scratch, "codex-sqlgg");
  git(scratch, "clone", "-q", project, second);
  git(second, "remote", "set-url", "origin", "git@github.com:acme/sqlgg.git");
  git(second, "config", "core.sshCommand", join(bin, "ssh-github"));
  put(second, ".teaide/model.json", JSON.stringify({ provider: "codex", model: "gpt-fake" }));
  const other = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
  await other.goto(JSON.parse(invoke(["open", second, "--json"])).project.url);
  await other.locator('.hs-dock [data-dock="view:threads"]').click();
  await other.getByRole("button", { name: "New chat in codex-sqlgg", exact: true }).click();
  for (const { words, done } of scenarios) {
    await other.locator("#ch-say").fill(words);
    await other.locator("#ch-say").press("Enter");
    await other.locator(".ch-thread").getByText(done, { exact: true }).waitFor({ timeout: 60000 });
  }
  const servers = lines(started).filter((run) => run.runtime === "codex" && run.args.includes("app-server")).map((run) => run.args.find((arg) => arg.startsWith("projects=")));
  check("Codex too starts anew in the pull request's folder and is told not to trust it", servers.at(-1)?.endsWith('={trust_level="untrusted"}}') && servers[0] === undefined, JSON.stringify(servers));
  await other.close();

  const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, colorScheme: "dark", reducedMotion: "reduce", isMobile: true, hasTouch: true });
  phone.on("pageerror", (error) => errors.push(String(error)));
  await phone.goto(address);
  await phone.locator('.hs-tray [data-dock="view:threads"]').click();
  await phone.locator(".ch-row[data-chat]").first().click();
  await phone.locator(".ch-pull").waitFor();
  await shot("pull-chat-390", phone);
  await phone.locator('[data-review="open"]').click();
  await phone.locator("#ed .ed-review").waitFor();
  await shot("pull-list-390", phone);
  await phone.locator(".ed-cf").first().click();
  check("on a phone a long line takes the room it needs, and hides no other", await phone.locator("#ed .ed-dl").evaluateAll((rows) => rows.length > 0 && rows.every((row) => row.scrollHeight <= row.clientHeight + 1)));
  const narrow = phone.locator("#ed .ed-dl").nth(3);
  await narrow.click();
  await narrow.locator("[data-comment]").click();
  await phone.locator("#ed-comment").fill("From the phone.");
  await shot("pull-comment-390", phone);
  await phone.getByRole("button", { name: "Add to review", exact: true }).click();
  await phone.locator(".ed-remark").filter({ hasText: "From the phone." }).waitFor();
  check("a comment from the phone opens the review again", (await until(async () => (await row.innerText()).startsWith("Your review · 1 comment, not sent yet"), "the row on the desk")) === true);
  await phone.locator('.ed-rail [data-rail="Changes"]').click();
  await phone.locator('[data-review="send"]').click();
  await phone.getByRole("dialog").waitFor();
  await shot("pull-send-390", phone);
  check("nothing on the phone is wider than its screen", await phone.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
  await phone.close();
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failures += 1;
  console.log("FAIL  " + (error?.stack ?? error));
  if (page) { console.log((await page.locator(".ch").innerText().catch(() => "")).slice(0, 2500)); if (shots) await page.screenshot({ path: join(shots, "failed.png") }); }
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failures === 0 ? "pull-review: all passed" : `pull-review: ${failures} failed`);
process.exit(failures === 0 ? 0 : 1);
