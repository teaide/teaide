import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, writeFileSync, existsSync, readdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

// The GitHub workspace on the demo GitHub server (taxonomy world) over a clone of taxonomy: every screen and action,
// the standalone screens, the PR × Sentry × tests widget, and a live GitHub integration whose writes ask the consent card.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
let page = null;
let failures = 0;
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  if (!ok) {
    console.log(`FAIL  ${name}${detail ? " — " + detail : ""}`);
    failures += 1;
    if (shots && page) page.screenshot({ path: join(shots, `github-fail-${failures}.png`) }).catch(() => {});
  }
};
const taxonomy = join(root, "demo/projects/taxonomy");
if (!existsSync(join(taxonomy, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}

const scratch = mkdtempSync(join(tmpdir(), "teaide-github-"));
const git = (cwd, ...args) => execFileSync("git", ["-C", cwd, ...args], { encoding: "utf8", env: { ...process.env, GIT_AUTHOR_DATE: "2026-11-18T10:00:00Z", GIT_COMMITTER_DATE: "2026-11-18T10:00:00Z" } }).trim();
const bare = join(scratch, "origin.git");
execFileSync("git", ["clone", "-q", "--bare", taxonomy, bare]);
const author = join(scratch, "author");
execFileSync("git", ["clone", "-q", bare, author]);
git(author, "config", "user.name", "Misha");
git(author, "config", "user.email", "misha@example.com");
git(author, "switch", "-q", "-c", "feat/editor-autosave");
writeFileSync(join(author, "components/editor-autosave.ts"), "export const AUTOSAVE_INTERVAL = 10_000\n");
git(author, "add", "-A");
git(author, "commit", "-qm", "Editor: autosave drafts every 10 seconds");
git(author, "push", "-q", "origin", "HEAD:refs/pull/91/head");

const project = join(scratch, "taxonomy");
execFileSync("git", ["clone", "-q", bare, project]);
const repo = (...args) => git(project, ...args);
repo("config", "user.name", "Anya");
repo("config", "user.email", "anya@example.com");
repo("remote", "add", "github", "https://github.com/taxonomy-team/taxonomy.git");
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\n");
repo("switch", "-q", "-c", "feat/search-shortcut");
writeFileSync(join(project, "lib/shortcuts.ts"), 'export const SEARCH_SHORTCUT = "mod+k"\n');
repo("add", "-A");
repo("commit", "-qm", "Search: open with Cmd+K");

mkdirSync(join(project, "widgets"));
const widgets = readdirSync(join(root, "demo/widgets")).filter((file) => /^(8[0-9])-.*\.elm$/.test(file));
for (const file of widgets) copyFileSync(join(root, "demo/widgets", file), join(project, "widgets", file.replace(/^[0-9]+-/, "")));

const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy" },
});
process.on("uncaughtException", async (error) => {
  console.error(error);
  if (shots && page) await page.screenshot({ path: join(shots, "github-crash.png") }).catch(() => {});
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const browser = await chromium.launch({ channel: "chrome", headless: true });
page = await browser.newPage({ viewport: { width: 1600, height: 1100 } });
const errors = [];
const foreign = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
page.on("request", (r) => !r.url().startsWith(new URL(url).origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
await page.goto(url);

const until = async (probe, timeout = 20000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe().catch(() => null);
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(250);
  }
};
const screenText = () => page.evaluate(() => document.getElementById("screen")?.innerText ?? "");
const onScreen = async (pattern, timeout = 20000) => !!(await until(async () => pattern.test(await screenText()), timeout));
const shows = async (present, absent, timeout = 20000) =>
  !!(await until(async () => {
    const text = await screenText();
    return present.test(text) && !text.includes(absent);
  }, timeout));
const shot = async (name) => shots && (await page.screenshot({ path: join(shots, `github-${name}.png`), fullPage: false }).catch(() => {}));
const retried = async (step, timeout = 15000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    try {
      return await step();
    } catch (error) {
      if (Date.now() > deadline) throw error;
      await page.waitForTimeout(250);
    }
  }
};
const nav = (label) => retried(() => page.locator("cds-side-nav-link", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first().click({ timeout: 3000 }));
const tab = (label) => retried(() => page.locator(`#screen .w-tab-nav cds-tab`, { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first().click({ timeout: 3000 }));
const link = (label) =>
  retried(async () => {
    const target = page.locator("#screen cds-link:visible", { hasText: label }).first();
    await target.scrollIntoViewIfNeeded({ timeout: 3000 });
    await target.click({ timeout: 3000 });
  });
const press = (label, nth = 0) =>
  retried(async () => {
    const target = page.locator("#screen cds-button:visible", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).nth(nth);
    await target.scrollIntoViewIfNeeded({ timeout: 3000 });
    await target.click({ timeout: 3000 });
  });
const typeInto = (selector, text, nth = 0) =>
  retried(async () => {
    const host = page.locator(`#screen ${selector}:visible`).nth(nth);
    await host.scrollIntoViewIfNeeded({ timeout: 3000 });
    const field = host.locator("input, textarea").first();
    await field.click({ timeout: 3000 });
    await field.fill(text, { timeout: 3000 });
    return field;
  });
const send = (text, nth = 0) =>
  retried(async () => {
    const field = await typeInto("cds-textarea", text, nth);
    await field.press("Control+Enter", { timeout: 3000 });
  });
const sendTo = (placeholder, text) =>
  retried(async () => {
    const field = await typeInto(`cds-textarea[placeholder^="${placeholder}"]`, text);
    await field.press("Control+Enter", { timeout: 3000 });
  });
const tool = (integration, name, args) =>
  page.evaluate(
    async ({ integration, name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `gh-${Math.random().toString(16).slice(2)}`;
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused") && frame.reply.payload.call === call) answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration, tool: name, arguments: args } }));
      const answer = await reply;
      socket.close();
      return answer;
    },
    { integration, name, args },
  );
const repoArgs = { owner: "taxonomy-team", repo: "taxonomy" };
const github = async (name, args) => (await tool("github", name, { ...repoArgs, ...args })).payload.result;

// Repository home
check("the GitHub screen appears in the side navigation", !!(await until(async () => (await page.locator("cds-side-nav-link", { hasText: /^\s*GitHub\s*$/ }).count()) > 0, 60000)));
await nav("GitHub");
check("the workspace finds taxonomy-team/taxonomy from the project's github.com remote", await onScreen(/taxonomy-team\/taxonomy/, 30000), (await screenText()).slice(0, 300));
check("the header carries stars, forks and watchers", await onScreen(/412 stars[\s\S]*38 forks[\s\S]*21 watchers/));
check("the README is rendered from Markdown", await onScreen(/About this project/) && (await page.locator("#screen .w-markdown h2").count()) > 0);
check("About lists the description, homepage and topics", await onScreen(/About[\s\S]*taxonomy\.dev[\s\S]*prisma/));
check("the latest commit is the Stripe merge", await onScreen(/Merge pull request #87/));
check("contributors are counted from the history", await onScreen(/contributors?[\s\S]*igor/));
check("the languages bar is drawn from the tree's sizes", await onScreen(/Languages[\s\S]*TypeScript/) && (await page.locator("#screen x-chart").count()) > 0);
check("branches and tags are listed", await onScreen(/Branches[\s\S]*7[\s\S]*Tags[\s\S]*4/));
await shot("home");

const choose = (title, value) =>
  retried(async () => {
    const dropdown = page.locator(`#screen cds-dropdown[title-text="${title}"]`).first();
    await dropdown.scrollIntoViewIfNeeded({ timeout: 3000 });
    await dropdown.click({ timeout: 3000 });
    await dropdown.locator(`cds-dropdown-item[value="${value}"]`).click({ timeout: 3000 });
  });
const switchTo = (label) =>
  retried(async () => {
    const item = page.locator(`#screen cds-content-switcher-item[data-label="${label}"]`).first();
    await item.scrollIntoViewIfNeeded({ timeout: 3000 });
    await item.click({ timeout: 3000 });
  });
const prTab = (pattern) =>
  retried(async () => {
    const item = page.locator("#screen .w-cds-tabs cds-tab", { hasText: pattern }).first();
    await item.scrollIntoViewIfNeeded({ timeout: 3000 });
    await item.click({ timeout: 3000 });
  });
const screenTextContent = () => page.evaluate(() => document.getElementById("screen")?.textContent ?? "");
const inDom = async (pattern, timeout = 20000) => !!(await until(async () => pattern.test(await screenTextContent()), timeout));

// Code: folders, a file with highlighting, a branch or tag, Open in Code, blame and history
await link(/^\s*app\s*$/);
await onScreen(/Folder/);
await link(/^\s*api\s*$/);
await link(/^\s*posts\s*$/);
await link(/^\s*route\.ts\s*$/);
check("a file shows in a highlighted editor", await until(async () => (await page.evaluate(() => [...document.querySelectorAll("#screen x-editor")].map((e) => e.doc?.text ?? "").join(""))).includes("db.post.findMany")), (await screenText()).slice(0, 200));
check("the breadcrumb walks the path", await onScreen(/Code[\s\S]*app[\s\S]*api[\s\S]*posts[\s\S]*route\.ts/));
await choose("Branch or tag", "v1.3.2");
check("picking a tag reads the file at that tag", await onScreen(/File on v1\.3\.2/));
await choose("Branch or tag", "main");
await press("Blame");
check("Blame lists who changed each line, from the project's git", await onScreen(/git blame of the local checkout[\s\S]*shadcn/, 30000), (await screenText()).slice(0, 300));
await press("History");
check("History lists the commits that touched the file", await onScreen(/History[\s\S]*(shadcn|feat|fix)/i, 30000));
await press("View file");
await press("Open in Code");
check("Open in Code opens the file in the Code screen", !!(await until(async () => page.evaluate(() => !document.querySelector("#code")?.hidden && document.querySelector("#code-tabs")?.getAttribute("value") === "app/api/posts/route.ts"), 15000)));
await nav("GitHub");

// Issues: list, filters, search, an issue's timeline, comment, labels, assignees, close and reopen, create
await tab("Issues");
check("the issue list shows open issues with their labels", await onScreen(/#94[\s\S]*GET \/api\/posts returns 500[\s\S]*priority: critical/));
await choose("Label", "editor");
check("the label filter keeps only editor issues", await shows(/Editor\.js mounts twice/, "#94"));
await choose("Label", "Any label");
await choose("Assignee", "lena");
check("the assignee filter keeps Lena's issues", await shows(/Dark mode toggle/, "Editor.js mounts twice"));
await choose("Assignee", "Anyone");
await choose("Milestone", "1.5");
check("the milestone filter keeps 1.5", await shows(/Dark variant for blog post OG images/, "#94"));
await choose("Milestone", "Any milestone");
await switchTo("Closed");
check("Closed lists closed issues", await onScreen(/Keep \?from= on the login redirect/));
await switchTo("Open");
await typeInto("cds-search", "subscriptions");
check("searching issues uses GitHub's issue search", await shows(/Two PRO subscriptions/, "Editor.js mounts twice"));
await typeInto("cds-search", "");
await link("GET /api/posts returns 500");
check("an issue shows its body, timeline and linked pull request", await onScreen(/TAXONOMY-4F[\s\S]*Acked[\s\S]*Development[\s\S]*#92 Posts API/, 20000));
await shot("issue");
await send("Taking the review of #92 now.");
check(
  "a comment on an issue lands on GitHub",
  !!(await until(async () => (await github("issue_read", { method: "get_comments", issue_number: 94 })).some((c) => c.body === "Taking the review of #92 now."))),
);
check("the new comment shows in the timeline", await onScreen(/Taking the review of #92 now\./));
const multi = (title, value) =>
  retried(async () => {
    const select = page.locator(`#screen cds-multi-select[title-text="${title}"]`).first();
    await select.scrollIntoViewIfNeeded({ timeout: 3000 });
    await select.click({ timeout: 3000 });
    await select.locator(`cds-multi-select-item[value="${value}"]`).click({ timeout: 3000 });
    await page.keyboard.press("Escape");
  });
await multi("Labels", "auth");
check("labelling an issue writes its labels", !!(await until(async () => (await github("issue_read", { method: "get", issue_number: 94 })).labels.includes("auth"))));
await multi("Assignees", "misha");
check("assigning an issue writes its assignees", !!(await until(async () => (await github("issue_read", { method: "get", issue_number: 94 })).assignees.includes("misha"))));
await press("Close issue");
check("Close issue closes it as completed", !!(await until(async () => (await github("issue_read", { method: "get", issue_number: 94 })).state === "closed")));
check("the closed issue shows who closed it", await onScreen(/anya closed this as completed/));
await press("Reopen issue");
check("Reopen issue opens it again", !!(await until(async () => (await github("issue_read", { method: "get", issue_number: 94 })).state === "open")));
await retried(async () => { const target = page.locator("#screen cds-breadcrumb-link", { hasText: "Issues" }).first(); await target.scrollIntoViewIfNeeded({ timeout: 3000 }); await target.click({ timeout: 3000 }); });
await press("New issue");
await typeInto("cds-text-input", "Editor: show when the last autosave happened");
await send("Show *Saved 10 seconds ago* next to the Save button.");
check("New issue creates it and opens its page", await onScreen(/Editor: show when the last autosave happened #\d+/, 20000), (await screenText()).slice(0, 200));

// Pull requests: list, compare from the current branch, a PR's tabs, review threads, viewed files, a suggestion, review, checkout, merge
await tab("Pull requests");
check("the pull request list shows open pull requests", await onScreen(/Editor: autosave drafts every 10 seconds[\s\S]*Posts API: read author_id/));
check("the current branch without a pull request offers Compare & pull request", await onScreen(/Your branch feat\/search-shortcut has no pull request/));
await typeInto("cds-search", "status:failure");
check("search qualifiers find the pull request with failing checks", await shows(/Dark mode toggle in the dashboard header/, "autosave drafts"));
await typeInto("cds-search", "");
await press("Compare & pull request");
await typeInto("cds-text-input", "Search: open with Cmd+K");
await send("Adds a shortcut for the search dialog.");
check("a pull request is created from the current branch", await onScreen(/Search: open with Cmd\+K #\d+[\s\S]*feat\/search-shortcut/, 20000), (await screenText()).slice(0, 200));
await prTab(/Files changed/);
check("its files come from the branch's diff", await onScreen(/lib\/shortcuts\.ts/));
await press("Close pull request");
check("Close pull request closes it", await onScreen(/Closed/));

await tab("Pull requests");
await link("Editor: autosave drafts every 10 seconds");
check("a pull request shows its conversation with reviews", await onScreen(/Approved[\s\S]*Works on the preview/, 20000));
check("the merge box says merging is blocked until reviews pass", await onScreen(/1 approval[\s\S]*blocked until the required reviews/));
await prTab(/Commits/);
check("Commits lists the pull request's commits", await onScreen(/skip the autosave when nothing changed/));
await prTab(/Checks/);
check("Checks lists the check runs", await onScreen(/lint[\s\S]*typecheck[\s\S]*e2e/));
await press("Check out locally");
check("Check out locally fetches refs/pull/91/head into the local branch", !!(await until(async () => repo("rev-parse", "--abbrev-ref", "HEAD") === "feat/editor-autosave" && repo("log", "-1", "--format=%s") === "Editor: autosave drafts every 10 seconds")), repo("rev-parse", "--abbrev-ref", "HEAD"));
await prTab(/Files changed/);
check("Files changed shows each file's diff with its review threads", await onScreen(/components\/editor\.tsx[\s\S]*Unresolved[\s\S]*A failed autosave is silent/));
check("a suggestion renders as a suggested change", await inDom(/Suggested change/));
check("resolved threads are marked", await onScreen(/Resolved[\s\S]*Kept it a constant/));
await shot("files");
await retried(async () => { const target = page.locator('#screen cds-checkbox[label-text="Viewed"]').nth(1); await target.scrollIntoViewIfNeeded({ timeout: 3000 }); await target.click({ timeout: 3000 }); });
check("Viewed collapses a file and counts it", await onScreen(/1 of 2 files viewed/));
await press("Reply", 0);
await sendTo("Reply", "Good catch: I'll add the toast.");
const threadsOf = async (n) => (await github("pull_request_read", { method: "get_review_comments", pullNumber: n })).review_threads;
check("replying to a review thread posts to it", !!(await until(async () => (await threadsOf(91)).some((t) => t.comments.some((c) => c.body === "Good catch: I'll add the toast.")))));
const unresolvedId = () => github("pull_request_read", { method: "get_review_comments", pullNumber: 91 }).then((r) => r.review_threads.find((t) => t.comments.some((c) => c.body.startsWith("A failed autosave")))?.is_resolved);
await press("Resolve conversation");
check("Resolve conversation resolves the thread", !!(await until(async () => (await unresolvedId()) === true)));
await press("Unresolve conversation", 1);
check("Unresolve conversation opens it again", !!(await until(async () => (await unresolvedId()) === false)));
const lineButton = page.locator('#screen .w-patch[data-path="components/editor.tsx"] .w-patch-comment[data-line="RIGHT:110"]');
await retried(async () => {
  await lineButton.scrollIntoViewIfNeeded({ timeout: 3000 });
  await lineButton.click({ timeout: 3000 });
});
check("pressing a line number opens a comment under that line", await onScreen(/Comment on line 110/));
await retried(async () => { const target = page.locator('#screen cds-checkbox[label-text^="Suggest a change"] label'); await target.scrollIntoViewIfNeeded({ timeout: 3000 }); await target.click({ timeout: 3000 }); });
await sendTo("Add a review comment", "        setSavedAt(new Date(Date.now()))");
check("the line comment waits in a pending review", await onScreen(/1 pending comment[\s\S]*Pending/, 15000));
await retried(async () => { const target = page.locator('#screen cds-radio-button[value="Approve"]'); await target.scrollIntoViewIfNeeded({ timeout: 3000 }); await target.click({ timeout: 3000 }); });
await sendTo("Leave a review summary", "Looks good: one suggestion on the timestamp.");
check(
  "submitting the review approves with the pending comment",
  !!(await until(async () => {
    const reviews = await github("pull_request_read", { method: "get_reviews", pullNumber: 91 });
    const threads = await github("pull_request_read", { method: "get_review_comments", pullNumber: 91 });
    return reviews.some((r) => r.user.login === "anya" && r.state === "APPROVED") && threads.review_threads.some((t) => t.comments.some((c) => c.line === 110 && c.body.includes("```suggestion")));
  })),
);
await prTab(/Conversation/);
check("with two approvals and green checks the merge box offers the merge", await onScreen(/2 approvals[\s\S]*no conflicts/, 20000));
await page.locator('#screen cds-select[label-text="Merge method"] select').selectOption("Squash and merge").catch(() => {});
await press("Squash and merge");
check("merging asks to confirm", !!(await until(async () => (await page.locator("#screen cds-modal[open]").count()) > 0)));
await retried(async () => { const target = page.locator("#screen cds-modal[open] cds-modal-footer-button", { hasText: /Squash and merge/ }); await target.scrollIntoViewIfNeeded({ timeout: 3000 }); await target.click({ timeout: 3000 }); });
check("Squash and merge merges the pull request", !!(await until(async () => (await github("pull_request_read", { method: "get", pullNumber: 91 })).merged === true)));
check("the merged pull request shows as merged", await onScreen(/Merged[\s\S]*merged this pull request/, 20000));
check("merging closes the issue it fixes", !!(await until(async () => (await github("issue_read", { method: "get", issue_number: 86 })).state === "closed")));
await tab("Pull requests");
await switchTo("Closed");
check("Closed lists the merged pull request", await onScreen(/Editor: autosave drafts every 10 seconds[\s\S]*Merged/));
await switchTo("Open");
await link("Billing: keep Upgrade disabled while redirecting");
await press("Ready for review");
check("Ready for review takes a draft out of draft", !!(await until(async () => (await github("pull_request_read", { method: "get", pullNumber: 93 })).draft === false)));

// Actions: runs, filters, a run's jobs and step logs, artifacts, re-run and cancel
await tab("Actions");
check("Actions lists runs with their status", await onScreen(/^(?=[\s\S]*Failure)(?=[\s\S]*Success)(?=[\s\S]*In progress)(?=[\s\S]*Queued)(?=[\s\S]*Cancelled)/, 20000));
await retried(async () => { const target = page.locator('#screen cds-radio-button[value="Deploy prod"]'); await target.scrollIntoViewIfNeeded({ timeout: 3000 }); await target.click({ timeout: 3000 }); });
check("the workflow filter keeps that workflow's runs", await shows(/Deploy prod #58/, "CI #309"));
await retried(async () => { const target = page.locator('#screen cds-radio-button[value="All workflows"]'); await target.scrollIntoViewIfNeeded({ timeout: 3000 }); await target.click({ timeout: 3000 }); });
await choose("Status", "Failure");
check("the status filter keeps failed runs", await shows(/E2E nightly #41/, "CI #310"));
await choose("Status", "Any status");
await link("Dark mode toggle in the dashboard header");
check("a run shows its jobs and artifacts", await onScreen(/lint[\s\S]*typecheck[\s\S]*e2e[\s\S]*playwright-report/, 20000));
await link(/^\s*typecheck\s*$/);
check("a job's steps show with their logs", await inDom(/Run pnpm typecheck[\s\S]*error TS2322/, 20000));
await shot("run");
await press("Re-run failed jobs");
check("Re-run failed jobs queues the run again", !!(await until(async () => (await github("actions_get", { method: "get_workflow_run", resource_id: "4102" })).status === "queued")));
check("the run shows its second attempt", await onScreen(/attempt 2/, 20000));
await press("Cancel workflow");
check("Cancel workflow cancels it", !!(await until(async () => (await github("actions_get", { method: "get_workflow_run", resource_id: "4102" })).conclusion === "cancelled")));

// Releases: list, notes, drafting from merged pull requests
await tab("Releases");
check("Releases lists drafts, pre-releases and notes", await onScreen(/Taxonomy 1\.4\.0[\s\S]*Draft[\s\S]*1\.4\.0 release candidate 1[\s\S]*Pre-release[\s\S]*Code freeze is Thursday/));
await press("Draft a new release");
await typeInto("cds-text-input", "v1.4.0");
check("drafting lists the pull requests merged since the last release", await onScreen(/Editor: autosave drafts every 10 seconds by @misha in #91[\s\S]*STRIPE_PRO_PRICE_ID by @igor in #87/));
await press("Create tag v1.4.0");
check("Create tag writes an annotated tag with the notes", !!(await until(async () => { try { return repo("tag", "-l", "-n20", "v1.4.0").includes("What's changed"); } catch { return false; } })));

// Discussions
await tab("Discussions");
check("Discussions lists discussions with categories", await onScreen(/How do I seed the local SQLite database\?[\s\S]*Q&A/));
await link("How do I seed the local SQLite database?");
check("a discussion shows its answer and replies", await onScreen(/Answer[\s\S]*pnpm prisma db seed[\s\S]*That did it/));
await press("Reply");
await sendTo("Reply", "Added this to the README in #102.");
check("replying in a discussion posts the reply", !!(await until(async () => (await github("get_discussion_comments", { discussionNumber: 100, includeReplies: true })).comments[0].replies.some((r) => r.body.startsWith("Added this")))));
await sendTo("Write a comment", "Thanks, closing the loop.");
check("commenting on a discussion posts the comment", !!(await until(async () => (await github("get_discussion_comments", { discussionNumber: 100 })).comments.some((c) => c.body === "Thanks, closing the loop."))));

// Projects board
await tab("Projects");
check("the project board groups items by Status", await onScreen(/Todo[\s\S]*In progress[\s\S]*In review[\s\S]*Done/));
await shot("board");
const card = page.locator("#screen .cds--tile", { hasText: "Magic link sign-in fails" }).first();
await retried(async () => {
  await card.scrollIntoViewIfNeeded({ timeout: 3000 });
  await card.locator("cds-select select").selectOption("In progress", { timeout: 3000 });
});
check(
  "moving a card writes its Status",
  !!(await until(async () => (await tool("github", "projects_list", { method: "list_project_items", owner: "taxonomy-team", project_number: 1 })).payload.result.items.some((i) => i.content.number === 97 && i.fields.some((f) => f.name === "Status" && f.value.name === "In progress")))),
);

// Notifications
await tab("Notifications");
check("the inbox lists unread notifications", await onScreen(/review requested[\s\S]*mention/));
await press("Mark as read");
await switchTo("All");
check("All includes read notifications", await onScreen(/1\.4\.0 release candidate 1/));
await press("Done", 0);
await press("Mark all as read");
await switchTo("Unread");
check("Mark all as read empties the unread inbox", !!(await until(async () => (await page.locator('#screen clabs-empty-state[title="All caught up"]').count()) > 0)));
await switchTo("All");
await link("CI workflow run failed for feat/dark-mode-toggle branch");
check("a notification opens what it is about", await onScreen(/CI #309/, 20000));

// Search
await tab("Search");
await typeInto("cds-search", "authorId");
check("code search finds the files", await onScreen(/app\/api\/posts\/route\.ts/, 20000));
await switchTo("Issues");
check("issue search finds the incident", await onScreen(/posts\.authorId does not exist/));
await typeInto("cds-search", "author_id");
await switchTo("Pull requests");
check("pull request search finds the fix", await onScreen(/Posts API: read author_id with a fallback/));

// Standalone screens and the joined widget
await nav("PR review");
check("PR review stands alone as its own screen", await onScreen(/Pull requests[\s\S]*Posts API: read author_id/, 30000));
await link("Posts API: read author_id with a fallback");
check("the standalone PR review opens a pull request", await onScreen(/Posts API: read author_id with a fallback #92/));
await nav("Actions runs");
check("Actions runs stands alone as its own screen", await onScreen(/Actions[\s\S]*Workflow runs/, 30000));
await retried(async () => { const target = page.locator("cds-side-nav-link", { hasText: /^\s*Widgets\s*$/ }); await target.scrollIntoViewIfNeeded({ timeout: 3000 }); await target.click({ timeout: 3000 }); });
const triage = page.locator("#w-PullRequestTriage");
check(
  "PR × Sentry × tests joins the pull request with its Sentry issues and checks",
  !!(await until(async () => {
    await triage.scrollIntoViewIfNeeded().catch(() => {});
    return /TAXONOMY-4F[\s\S]*touches app\/api\/posts\/route\.ts:23/.test((await triage.innerText().catch(() => "")) ?? "");
  }, 40000)),
  ((await triage.innerText().catch(() => "")) ?? "").slice(0, 300),
);
if (shots) await triage.screenshot({ path: join(shots, "github-triage.png") }).catch(() => {});

// A live GitHub integration: the same server reached as the entry's live side, so every changing call asks the consent card
const liveProject = join(scratch, "live");
execFileSync("git", ["clone", "-q", bare, liveProject]);
git(liveProject, "remote", "add", "github", "https://github.com/taxonomy-team/taxonomy.git");
writeFileSync(join(liveProject, ".git/info/exclude"), ".teaide/\nwidgets/\n");
mkdirSync(join(liveProject, "widgets"));
mkdirSync(join(liveProject, ".teaide"));
copyFileSync(join(root, "demo/widgets/81-PullRequestReview.elm"), join(liveProject, "widgets/PullRequestReview.elm"));
const catalog = JSON.parse(execFileSync(join(build, "integrations/teaide_mcp.exe"), ["catalog"], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }));
catalog.integrations = catalog.integrations
  .filter((entry) => ["workspace", "git", "github"].includes(entry.name))
  .map((entry) => (entry.name === "github" ? { ...entry, use: "live", needs: [], live: { transport: "stdio", command: "teaide-mcp", args: ["github"], env: {} } } : entry));
writeFileSync(join(liveProject, ".teaide/integrations.json"), JSON.stringify(catalog));
const core = start(join(build, "core/bin/main.exe"), [liveProject, "--shell", join(build, "shell/www")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy" },
});
const liveUrl = await new Promise((r) => createInterface({ input: core.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const first = page;
page = await browser.newPage({ viewport: { width: 1600, height: 1100 } });
page.on("pageerror", (e) => errors.push(String(e)));
page.on("request", (r) => !r.url().startsWith(new URL(liveUrl).origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
await page.goto(liveUrl);
const heading = () => page.evaluate(() => document.querySelector("#queue cds-modal-heading")?.innerText ?? "");
const footer = (label) => page.locator("#queue cds-modal-footer-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
const asked = async (pattern) =>
  !!(await until(async () => {
    if (pattern.test(await heading())) return true;
    await page.locator("#queue-action").click({ timeout: 1000 }).catch(() => {});
    return false;
  }, 30000));
check("the live GitHub integration draws the same PR review screen", !!(await until(async () => (await page.locator("cds-side-nav-link", { hasText: /^\s*PR review\s*$/ }).count()) > 0, 60000)));
await nav("PR review");
await link("Posts API: read author_id with a fallback");
check("reading on a live integration needs no consent", await onScreen(/Posts API: read author_id with a fallback #92/, 30000));
await sendTo("Leave a comment", "Reviewing the incident fix now.");
check("a comment on a live integration shows the consent card", await asked(/^Allow github\.add_issue_comment\?/), await heading());
check(
  "the consent card draws the call's arguments",
  !!(await until(async () => /Reviewing the incident fix now\./.test(await page.evaluate(() => document.querySelector("#queue .consent-arguments")?.innerText ?? "")), 10000)),
);
if (shots) await page.screenshot({ path: join(shots, "github-consent.png") });
const commentsOf = async (n) => (await github("issue_read", { method: "get_comments", issue_number: n })).map((c) => c.body);
check("nothing is written before the person answers", !(await commentsOf(92)).includes("Reviewing the incident fix now."));
await footer("Deny").click();
check("Deny leaves GitHub untouched and the widget says so", (await onScreen(/Could not comment on #92/, 20000)) && !(await commentsOf(92)).includes("Reviewing the incident fix now."));
await page.keyboard.press("Escape");
await sendTo("Leave a comment", "Second try: reviewing now.");
check("the next write asks again", await asked(/^Allow github\.add_issue_comment\?/), await heading());
await footer("Allow once").click();
check("Allow once lets the comment through", !!(await until(async () => (await commentsOf(92)).includes("Second try: reviewing now."))));
await page.keyboard.press("Escape");
await prTab(/Files changed/);
await retried(async () => {
  const target = page.locator('#screen cds-radio-button[value="Request changes"]');
  await target.scrollIntoViewIfNeeded({ timeout: 3000 });
  await target.click({ timeout: 3000 });
});
await sendTo("Leave a review summary", "Please cover the DELETE route too.");
check("a review on a live integration shows the consent card", await asked(/^Allow github\.pull_request_review_write\?/), await heading());
await footer("Allow once").click();
check(
  "the allowed review lands as changes requested",
  !!(await until(async () => (await github("pull_request_read", { method: "get_reviews", pullNumber: 92 })).some((r) => r.state === "CHANGES_REQUESTED"))),
);
stop(core);
page = first;

check("no requests outside the core origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.length === 0, JSON.stringify(errors.slice(0, 5)));
await browser.close();
stop(child);
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
