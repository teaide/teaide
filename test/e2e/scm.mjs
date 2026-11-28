import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop, widgetSource } from "./harness.mjs";
import { builtinOnly } from "./chrome.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, writeFileSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  if (!ok) console.log(`FAIL  ${name}${detail ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-scm-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
const lines = (edits) =>
  Array.from({ length: 20 }, (_, i) => edits[i + 1] ?? `line ${i + 1}`).join("\n") + "\n";
const write = (text) => writeFileSync(join(project, "notes.txt"), text);
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, ".gitignore"), ".teaide/\nwidgets/\n");
write(lines({}));
repo("add", "-A");
repo("commit", "-qm", "Start");
write(lines({ 1: "LINE 1", 20: "LINE 20" }));

mkdirSync(join(project, "widgets"));
for (const [file, name] of [
  ["26-SourceControl.elm", "SourceControl"],
  ["27-Graph.elm", "Graph"],
  ["28-Conflicts.elm", "Conflicts"],
  ["22-Changes.elm", "Changes"],
  ["23-History.elm", "History"],
])
  writeFileSync(join(project, "widgets", `${name}.elm`), widgetSource(root, file));

const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1600, height: 1100 } });
const errors = [];
const foreign = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
page.on("request", (r) => !r.url().startsWith(new URL(url).origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
await page.goto(builtinOnly(url));
await page.locator("cds-side-nav-link", { hasText: "Widgets" }).click();

const until = async (probe, timeout = 20000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe().catch(() => null);
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(300);
  }
};
const text = (widget) => page.evaluate((id) => document.getElementById(id)?.innerText ?? "", `w-${widget}`);
const shown = async (widget, pattern, timeout = 30000) => {
  const card = page.locator(`#w-${widget}`);
  return !!(await until(async () => {
    if ((await card.count()) === 0) return false;
    await card.scrollIntoViewIfNeeded().catch(() => {});
    return pattern.test(await text(widget));
  }, timeout));
};
const press = async (widget, label, nth = 0) => {
  const button = page.locator(`#w-${widget} cds-button`, { hasText: new RegExp(`^\\s*${label}\\s*$`) }).nth(nth);
  await button.scrollIntoViewIfNeeded();
  await button.click();
};
const follow = async (widget, label) => {
  const link = page.locator(`#w-${widget} cds-link`, { hasText: new RegExp(`^\\s*${label}\\s*$`) }).first();
  await link.scrollIntoViewIfNeeded();
  await link.click();
};
const tool = (name, args) =>
  page.evaluate(
    async ({ name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `scm-${Math.random().toString(16).slice(2)}`;
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused") && frame.reply.payload.call === call)
            answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration: "git", tool: name, arguments: args } }));
      const answer = await reply;
      socket.close();
      return answer;
    },
    { name, args },
  );
const staged = () => repo("diff", "--cached", "-U0").split("\n").filter((line) => line.startsWith("@@"));

check("the SourceControl widget lists the changed file", await shown("SourceControl", /Changes[\s\S]*notes\.txt/, 60000), (await text("SourceControl")).slice(0, 300));
const hunks = await tool("git_hunks", { path: "notes.txt" });
check(
  "git_hunks splits the change into two hunks with typed lines",
  hunks.kind === "tool.answered" &&
    hunks.payload.result.hunks.length === 2 &&
    hunks.payload.result.hunks[0].lines.some((line) => line.kind === "added" && line.text === "LINE 1"),
  JSON.stringify(hunks).slice(0, 300),
);

await follow("SourceControl", "notes.txt");
check("picking the file shows its hunks with per-hunk actions", await shown("SourceControl", /@@ -1,4 \+1,4 @@[\s\S]*@@ -17,4 \+17,4 @@[\s\S]*Stage hunk/));
await press("SourceControl", "Stage hunk", 1);
check("Stage hunk stages only that hunk", !!(await until(async () => staged().length === 1 && staged()[0].startsWith("@@ -20 +20 @@"))), JSON.stringify(staged()));
check("the staged hunk shows in the Staged changes group", await shown("SourceControl", /Staged changes[\s\S]*notes\.txt/));
if (shots) await page.locator("#w-SourceControl").screenshot({ path: join(shots, "scm-staged.png") }).catch(() => {});

await page.locator("#w-SourceControl cds-link", { hasText: /^\s*notes\.txt\s*$/ }).first().click();
check("the staged side of the file offers Unstage hunk", await shown("SourceControl", /notes\.txt \(staged\)[\s\S]*Unstage hunk/));
await press("SourceControl", "Unstage hunk");
check("Unstage hunk empties the index", !!(await until(async () => staged().length === 0)), JSON.stringify(staged()));

check("the file is back among the unstaged changes", await shown("SourceControl", /notes\.txt[\s\S]*Stage hunk/));
await press("SourceControl", "Stage hunk", 0);
check("staging the first hunk", !!(await until(async () => staged().length === 1 && staged()[0].startsWith("@@ -1 +1 @@"))), JSON.stringify(staged()));
const message = page.locator("#w-SourceControl cds-textarea textarea");
await message.scrollIntoViewIfNeeded();
await message.fill("Capitalise the first line");
await message.press("Control+Enter");
check("Ctrl+Enter in the message commits the staged hunk", !!(await until(async () => repo("log", "-1", "--format=%s") === "Capitalise the first line")));
check("the widget says what it committed", await shown("SourceControl", /Committed [0-9a-f]+ Capitalise the first line/));
check("only the staged hunk went into the commit", repo("show", "HEAD:notes.txt").split("\n")[19] === "line 20" && repo("show", "HEAD:notes.txt").startsWith("LINE 1"));
const nothing = await tool("git_commit", { message: "Again" });
check("committing with nothing staged is refused as nothing_to_commit", nothing.kind === "tool.refused" && JSON.stringify(nothing.payload).includes("nothing_to_commit"), JSON.stringify(nothing));

await press("SourceControl", "Write the next message");
const field = page.locator("#w-SourceControl cds-text-input input").first();
await field.scrollIntoViewIfNeeded();
await field.fill("feature");
await field.press("Enter");
check("the New branch field creates and switches to a branch", !!(await until(async () => repo("branch", "--show-current") === "feature")));
check("the widget shows the new branch", await shown("SourceControl", /feature/));

write(lines({ 1: "LINE 1", 2: "feature two", 20: "LINE 20" }));
repo("commit", "-qam", "Feature edits line two");
const back = await tool("git_checkout", { branch: "main" });
check("git_checkout through the shell's tool.call switches back", back.kind === "tool.answered" && repo("branch", "--show-current") === "main", JSON.stringify(back));
write(lines({ 1: "LINE 1", 2: "main two", 20: "LINE 20" }));
repo("commit", "-qam", "Main edits line two");
const merge = await tool("git_merge", { branch: "feature" });
check(
  "a conflicting merge is refused as merge_conflict with the paths",
  merge.kind === "tool.refused" && JSON.stringify(merge.payload).includes("merge_conflict") && JSON.stringify(merge.payload).includes("notes.txt"),
  JSON.stringify(merge),
);
check("the Conflicts widget lists the conflicted file during the merge", await shown("Conflicts", /merge is in progress[\s\S]*notes\.txt/));
check("the SourceControl widget shows it under Merge changes", await shown("SourceControl", /Merge changes[\s\S]*notes\.txt/));
check("the Changes widget still draws during a conflict", await shown("Changes", /conflicted/));
await follow("Conflicts", "notes.txt");
check("picking the file shows its conflict markers", await shown("Conflicts", /<<<<<<<[\s\S]*>>>>>>>/));
if (shots) await page.locator("#w-Conflicts").screenshot({ path: join(shots, "scm-conflicts.png") }).catch(() => {});
await press("Conflicts", "Both");
check("Both keeps both sides and stages the file", !!(await until(async () => repo("diff", "--name-only", "--diff-filter=U") === "")));
const resolved = readFileSync(join(project, "notes.txt"), "utf8").split("\n");
check("the resolved file holds ours then theirs, no markers", resolved[1] === "main two" && resolved[2] === "feature two" && !resolved.some((line) => line.startsWith("<<<<<<<")), resolved.slice(0, 4).join("|"));
await press("Conflicts", "Continue merge");
check("Continue merge makes the merge commit", !!(await until(async () => repo("log", "-1", "--format=%p").split(" ").length === 2)));
check(
  "the Conflicts widget empties after the merge",
  !!(await until(() => page.evaluate(() => document.querySelector("#w-Conflicts clabs-empty-state")?.getAttribute("title") === "No conflicts"))),
);

const graph = await tool("git_graph", { limit: 20 });
const commits = graph.kind === "tool.answered" ? graph.payload.result.commits : [];
check(
  "git_graph places the merged branch in a second lane",
  commits[0]?.parents.length === 2 && commits.some((commit) => commit.lane === 1) && commits.every((commit) => typeof commit.lane === "number"),
  JSON.stringify(commits).slice(0, 400),
);
check("the Graph widget draws the merge commit", await shown("Graph", /Merge branch 'feature'/));
check(
  "the Graph canvas has a node in a second lane and an edge per parent",
  !!(await until(() =>
    page.evaluate(() => {
      const scene = document.querySelector("#w-Graph x-canvas")?.scene;
      return scene && scene.nodes.some((node) => node.x > 100) && scene.edges.length >= scene.nodes.length;
    }),
  )),
);
const mergeNode = page.locator("#w-Graph cds-clickable-tile", { hasText: "Merge branch 'feature'" }).first();
await mergeNode.scrollIntoViewIfNeeded().catch(() => {});
await mergeNode.click();
check("clicking a commit shows its details with both parents", await shown("Graph", /Parents\s*[0-9a-f]+, [0-9a-f]+/));
if (shots) await page.locator("#w-Graph").screenshot({ path: join(shots, "scm-graph.png") }).catch(() => {});
check("the History widget still lists the merge", await shown("History", /Merge branch 'feature'/));

await press("SourceControl", "Push");
check("Push without a remote shows the typed problem no_remote", await shown("SourceControl", /Push[\s\S]*no_remote/));
const push = await tool("git_push", {});
check("git_push without a remote is refused as no_remote", push.kind === "tool.refused" && JSON.stringify(push.payload).includes("no_remote"), JSON.stringify(push));

write(lines({ 1: "LINE 1", 2: "main two", 3: "feature two", 10: "ten" }));
await page.locator("#command-line input").fill("widget from git.git_hunks path=notes.txt");
await page.locator("#command-line input").press("Enter");
check(
  "widget from git.git_hunks draws each hunk as a card with a diff",
  !!(await until(async () => {
    const card = page.locator("#w-GitHunks");
    if ((await card.count()) === 0) return false;
    await card.scrollIntoViewIfNeeded().catch(() => {});
    return (await page.locator("#w-GitHunks .cds--tile x-diff").count()) >= 2;
  }, 45000)),
  (await text("GitHunks")).slice(0, 300),
);
if (shots) await page.locator("#w-GitHunks").screenshot({ path: join(shots, "scm-auto-hunks.png") }).catch(() => {});

check("no requests outside the core origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.length === 0, JSON.stringify(errors));
await browser.close();
stop(child);
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
