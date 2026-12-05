import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync, copyFileSync, readFileSync, existsSync, readdirSync, renameSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { createHash } from "node:crypto";
import { start, stop } from "./harness.mjs";
import * as chrome from "./chrome.mjs";

// Ask threads on the replay provider: a question and its follow-ups in one thread, search, rename, pin, archive,
// fork, share through git with redaction, export; two people in one thread live, with presence; the project folder
// moved and the core restarted; a sheet from another machine imported; old Ask questions migrated once.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${ok || !detail ? "" : " — " + detail}`);
};

const scratch = mkdtempSync(join(tmpdir(), "teaide-threads-"));
let project = join(scratch, "taxonomy");
mkdirSync(project);
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
const put = (path, text) => {
  mkdirSync(dirname(join(project, path)), { recursive: true });
  writeFileSync(join(project, path), text);
};
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
for (const path of ["app/api/posts/route.ts", "app/api/posts/[postId]/route.ts", "app/api/users/[userId]/route.ts", "prisma/schema.prisma", "package.json"]) {
  mkdirSync(dirname(join(project, path)), { recursive: true });
  copyFileSync(join(root, "demo/projects/taxonomy", path), join(project, path));
}
put(".gitignore", "widgets/\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
execFileSync("node", [join(root, "demo/agents/threads.mjs"), join(root, "demo/agents/taxonomy.json"), project], { env: { ...process.env, TEAIDE_NAME: "Owen" } });
put(".teaide/model.json", JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
const old = [
  ["question.asked", { question: "k1", text: "Which ORM does the project use?", items: [], conversation: null, turn: null }],
  ["question.answered", { question: "k1", answer: "Prisma, configured in prisma/schema.prisma.", sources: [{ path: "prisma/schema.prisma", line: null }], tokens: 900 }],
];
put(".teaide/log/events.jsonl", old.map(([kind, payload], at) => JSON.stringify({ seq: at + 1, ts: 1763500000 + at, session: "s_old", kind, payload })).join("\n") + "\n");

const launch = () => {
  const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www")], {
    stdio: ["ignore", "pipe", "inherit"],
    env: { ...process.env, TEAIDE_NAME: "Owen", TEAIDE_DEMO_WORLD: "taxonomy", TEAIDE_TEST_TOKEN: "sekret-value-90210-xyz" },
  });
  const url = new Promise((r, failed) => {
    createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, "")));
    child.once("exit", (code) => failed(new Error(`the core exited with ${code} before it listened`)));
  });
  return { child, url };
};
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

let core = launch();
let url = await core.url;
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const opened = async (link) => {
  const context = await browser.newContext({ viewport: { width: 1600, height: 1000 }, acceptDownloads: true });
  const page = await context.newPage();
  page.on("pageerror", (e) => errors.push(String(e)));
  await page.goto(chrome.address(link));
  await chrome.drawn(page);
  return page;
};
console.log(`workspace: ${chrome.mode}`);
const threadsShown = (p) => p.evaluate(() => !!document.querySelector("#threads-panel") && (document.querySelector("#threads-panel").closest("[data-placed]")?.dataset.placed ?? "here") === "here");
const showThreads = async (p) => {
  if (chrome.packed) await chrome.command(p, "Show the Ask threads");
  else await p.locator("#threads-action").click();
};
const openThreads = async (p) => {
  if (await threadsShown(p)) return;
  if (chrome.packed) await chrome.command(p, "Show the Ask threads");
  else await p.locator("#threads-header-action").click();
};
const closeThreads = async (p) => {
  if (!(await threadsShown(p))) return;
  if (chrome.packed) await p.locator(".ui-ide-tabbar [data-dock-close]").click();
  else await p.locator("#threads-header-action").click();
};
let page = await opened(url);
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe().catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((r) => setTimeout(r, 150));
  }
};
const socket = (path, frames, wanted) =>
  page.evaluate(
    async ({ path, frames, wanted }) => {
      const token = new URL(location.href).searchParams.get("token");
      const ws = new WebSocket(`ws://${location.host}${path}?token=${token}`);
      await new Promise((opened) => (ws.onopen = opened));
      const answer = new Promise((answered) => {
        ws.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && wanted.includes(frame.reply.kind)) answered(frame.reply);
        };
        setTimeout(() => answered(null), 60000);
      });
      for (const frame of frames) ws.send(JSON.stringify(frame));
      const reply = await answer;
      ws.close();
      return reply;
    },
    { path, frames, wanted },
  );
const call = async (tool, args) => {
  const id = `t-${Math.random().toString(16).slice(2)}`;
  const reply = await socket("/ws", [{ kind: "tool.call", payload: { call: id, integration: "agents", tool, arguments: args } }], ["tool.answered", "tool.refused"]);
  return reply?.kind === "tool.answered" ? reply.payload.result : { refused: reply?.payload ?? "no reply" };
};
const threads = async (args = {}) => (await call("threads", args)).threads ?? [];
const received = () =>
  existsSync(join(project, ".teaide/replay/received.jsonl"))
    ? readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").trim().split("\n").filter(Boolean).map((line) => JSON.parse(line))
    : [];
const modal = () => page.evaluate(() => document.querySelector("#ask")?.innerText ?? "");

// The seeded history, the shared sheet and the migrated question.
const seeded = await threads();
check(
  "the seeded history lists the pinned thread first, then the shared one and the rest, newest first",
  seeded[0]?.title === "How does signing in work in demo mode?" && seeded[0]?.pin === "pinned" && seeded.some((t) => t.title === "Silent 500s in the API routes"),
  JSON.stringify(seeded.map((t) => [t.title, t.pin])),
);
const shared = seeded.find((t) => t.title === "Silent 500s in the API routes");
check("the shared sheet imported with both of its authors", shared?.visibility === "shared" && shared.authors.filter((a) => a.tag === "person").map((a) => a.name).join(",") === "Owen,Maya Chen", JSON.stringify(shared));
check("an archived thread stays out of the current list", !seeded.some((t) => t.title.startsWith("What does the editor page load")) && (await threads({ state: "archived" })).some((t) => t.title.startsWith("What does the editor page load")));
const crockford = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
const ulidOf = (millis, entropy) => {
  let n = (BigInt(millis) << 80n) | BigInt("0x" + entropy.subarray(0, 10).toString("hex"));
  let text = "";
  for (let i = 0; i < 26; i++) {
    text = crockford[Number(n & 31n)] + text;
    n >>= 5n;
  }
  return text;
};
const root0 = repo("rev-list", "--max-parents=0", "HEAD").split("\n").sort()[0];
const expectedProject = ulidOf(Number(repo("log", "-1", "--format=%ct", root0)) * 1000, createHash("sha256").update(`teaide-project/${root0}`).digest());
const identity = JSON.parse(readFileSync(join(project, ".teaide/project.json"), "utf8"));
check(
  "the project's identity is derived from its first commit, the same on every clone and host, beside this checkout's own id",
  identity.project === expectedProject && /^[0-9A-Z]{26}$/.test(identity.checkout),
  JSON.stringify({ identity, expectedProject }),
);
check(
  "a seeded thread knows the worktree and branch it started on, and the agent worktrees linked to it",
  seeded.some((t) => t.origin?.worktree === "." && t.origin?.branch === "main") &&
    seeded.some((t) => t.linked.some((place) => place.worktree === ".teaide/worktrees/g2-a3" && place.branch === "teaide/g2-a3")),
  JSON.stringify(seeded.map((t) => [t.origin, t.linked])),
);
const migrated = seeded.filter((t) => t.title === "Which ORM does the project use?");
check("an old Ask question became a thread of one question and its answer", migrated.length === 1 && migrated[0].turns === 2, JSON.stringify(migrated));

// Ask, then follow up twice in the same thread.
const line = await chrome.composer(page);
await line.click();
await line.fill("Why");
await page.waitForSelector("#command-panel #command-mode");
await page.locator("#command-mode cds-content-switcher-item[value=ask]").click();
await line.fill("Why does GET /api/posts fail after the Prisma migration?");
await line.press("Enter");
check("asking opens the thread", !!(await until(() => page.evaluate(() => !!document.querySelector("#ask")), 5000)));
check(
  "the first answer arrives with its sources",
  !!(await until(async () => /Prisma client/.test(await modal()) && (await page.evaluate(() => document.querySelectorAll("#ask .ask-sources cds-link").length)) > 0, 30000)),
  await modal(),
);
check(
  "the question shows under its author's colour tag",
  await page.evaluate(() => !!document.querySelector('#ask .conversation-author.cds--tag--purple[data-author="Owen"]')),
  await page.evaluate(() => [...document.querySelectorAll("#ask .conversation-author")].map((tag) => `${tag.className}:${tag.dataset.author}`).join(" | ")),
);
const follow = async (text) => {
  await page.locator("#conversation-follow-up input").fill(text);
  await page.locator("#conversation-follow-up input").press("Enter");
};
await follow("Which other routes filter on authorId?");
check(
  "a follow-up gets its own answer in the same thread",
  !!(await until(async () => /verifyCurrentUserHasAccessToPost/.test(await modal()), 30000)),
  await modal(),
);
const followed = received().find((turn) => /^question: Which other routes/.test(turn.cue));
check(
  "the follow-up's session is told the earlier turns",
  !!followed && /<conversation /.test(followed.prompt) && /production still runs the Prisma client/.test(followed.prompt) && /Why does GET \/api\/posts fail/.test(followed.prompt),
  followed?.prompt?.slice(0, 400) ?? "no follow-up prompt",
);
await follow("How do I regenerate the Prisma client?");
check("a second follow-up answers too", !!(await until(async () => /npx prisma generate/.test(await modal()), 30000)), await modal());
const asked = (await threads()).find((t) => t.title === "Why does GET /api/posts fail after the Prisma migration?");
check("the thread holds three questions and three answers", asked?.turns === 6, JSON.stringify(asked));
check(
  "a new thread starts placed in this project, in the main checkout, on its branch",
  asked?.origin?.project === expectedProject && asked?.origin?.worktree === "." && asked?.origin?.branch === "main",
  JSON.stringify(asked?.origin),
);
if (shots) await page.screenshot({ path: join(shots, "threads-conversation.png") });

// Fork from the first answer.
await page.locator("#ask .conversation-fork").first().click();
check(
  "forking opens a new thread with the turns up to that answer",
  !!(await until(async () => /\(fork\)/.test(await page.evaluate(() => document.querySelector("#ask cds-modal-heading")?.innerText ?? "")) && (await page.evaluate(() => document.querySelectorAll("#ask .conversation-turn").length)) === 2, 10000)),
  await modal(),
);
const forked = (await threads()).find((t) => t.forked);
const source = await call("thread", { thread: asked?.id });
check("the fork has two turns and the original keeps all six", forked?.turns === 2 && source.turns?.length === 6, JSON.stringify([forked, source.turns?.length]));
await page.keyboard.press("Escape");

// The history panel: search, rename, pin, archive, share, export.
await showThreads(page);
check("the Threads panel opens from the Agents page", !!(await until(() => page.evaluate(() => document.querySelectorAll("#threads-panel .threads-item").length > 0), 10000)));
if (shots) await page.screenshot({ path: join(shots, "threads-panel.png") });
await page.locator("#threads-search input").fill("regenerate prisma");
check(
  "search narrows the list to threads that mention every word",
  !!(await until(() => page.evaluate(() => [...document.querySelectorAll("#threads-panel .threads-title")].map((t) => t.innerText).join("|") === "Why does GET /api/posts fail after the Prisma migration?"), 10000)),
  await page.evaluate(() => [...document.querySelectorAll("#threads-panel .threads-title")].map((t) => t.innerText).join("|")),
);
const menu = async (item) => {
  await page.locator(`#threads-panel .threads-item[data-thread="${asked.id}"] .threads-menu`).click();
  await page.locator(`cds-menu-item[data-action="${item}"]`).first().click();
};
await menu("Rename");
await page.locator("#thread-title input").fill("Posts crash after the migration");
await page.locator("#thread-rename-save").click();
check("rename gives the thread its title", !!(await until(async () => (await call("thread", { thread: asked.id })).title === "Posts crash after the migration", 10000)));
await page.locator("#threads-search input").fill("");
await until(() => page.evaluate((id) => !!document.querySelector(`#threads-panel .threads-item[data-thread="${id}"]`), asked.id), 10000);
await menu("Pin");
check("pinning puts it first in the list", !!(await until(async () => (await threads())[0]?.id === asked.id && (await threads())[0]?.pin === "pinned", 10000)), JSON.stringify((await threads()).slice(0, 2)));
await menu("Share through git");
const sheet = join(project, ".teaide/threads", `${asked.id}.jsonl`);
check("sharing writes the thread's sheet into .teaide/threads/", !!(await until(async () => existsSync(sheet), 10000)));
const lines = existsSync(sheet) ? readFileSync(sheet, "utf8").trim().split("\n").map((line) => JSON.parse(line)) : [];
check(
  "the sheet holds one event per line, sorted by time and id, and no checkout-local settings",
  lines.length >= 7 && lines.every((e, i) => i === 0 || e.time > lines[i - 1].time || (e.time === lines[i - 1].time && e.id > lines[i - 1].id)) && !lines.some((e) => ["pinned", "archived", "hidden"].includes(e.change.tag)),
  JSON.stringify(lines.map((e) => e.change.tag)),
);
check("git commits the sheet and its union-merge rule, the rest of .teaide stays ignored", repo("status", "--porcelain", "--untracked-files=all").includes(".teaide/threads/") && !repo("status", "--porcelain", "--untracked-files=all").includes(".teaide/chat"), repo("status", "--porcelain", "--untracked-files=all"));
check("the sheet merges by union in git", repo("check-attr", "merge", `.teaide/threads/${asked.id}.jsonl`).endsWith("merge: union"), repo("check-attr", "merge", `.teaide/threads/${asked.id}.jsonl`));
const [download] = await Promise.all([page.waitForEvent("download", { timeout: 10000 }).catch(() => null), menu("Export as Markdown")]);
const markdown = download ? readFileSync(await download.path(), "utf8") : "";
check("export downloads the thread as Markdown", /^# Posts crash after the migration/.test(markdown) && /npx prisma generate/.test(markdown) && /### Owen/.test(markdown), markdown.slice(0, 200));
await menu("Archive");
check("archiving moves it out of the current list", !!(await until(async () => !(await threads()).some((t) => t.id === asked.id) && (await threads({ state: "archived" })).some((t) => t.id === asked.id), 10000)));
await page.locator("#threads-listing cds-content-switcher-item[value=archived]").click();
check("the Archived tab lists it", !!(await until(() => page.evaluate((id) => !!document.querySelector(`#threads-panel .threads-item[data-thread="${id}"]`), asked.id), 10000)));
await page.locator("#threads-listing cds-content-switcher-item[value=recent]").click();
await closeThreads(page);
check("the header action closes the panel again", !!(await until(async () => !(await threadsShown(page)), 5000)));

// Redaction: a known secret is replaced, anything token-shaped refuses the share.
const secretive = await call("ask", { question: "Is sekret-value-90210-xyz used anywhere?" });
const secretThread = secretive.thread ?? secretive.refused?.problem?.report?.match(/"thread":"([0-9A-Z]{26})"/)?.[1];
const leaked = await call("share", { thread: secretThread });
const secretSheet = join(project, ".teaide/threads", `${secretThread}.jsonl`);
check(
  "a known secret is redacted from the published sheet",
  !leaked.refused && existsSync(secretSheet) && !readFileSync(secretSheet, "utf8").includes("sekret-value-90210-xyz") && readFileSync(secretSheet, "utf8").includes("[redacted]"),
  JSON.stringify([leaked, secretThread]),
);
const tokened = await call("ask", { question: "Why does ghp_abcdefghijklmnopqrstuvwxyz0123456789 fail?" });
const tokenThread = tokened.thread ?? tokened.refused?.problem?.report?.match(/"thread":"([0-9A-Z]{26})"/)?.[1];
const refused = await call("share", { thread: tokenThread });
check(
  "a thread holding a token-shaped string is not shared, with a typed error",
  /secret_left/.test(JSON.stringify(refused)) && /github_token/.test(JSON.stringify(refused)) && !existsSync(join(project, ".teaide/threads", `${tokenThread}.jsonl`)),
  JSON.stringify(refused),
);

// Two people in one thread, live.
const minted = await socket("/collab/feed", [{ kind: "person.invite", payload: { name: "Gia" } }], ["invite.minted"]);
check("the owner invites a guest", !!minted?.payload?.link, JSON.stringify(minted));
const guest = await opened(minted.payload.link);
await page.evaluate(() => document.activeElement?.blur());
await openThreads(page);
await page.locator(`#threads-panel .threads-item[data-thread="${shared.id}"]`).click();
await showThreads(guest);
await guest.waitForSelector(`#threads-panel .threads-item[data-thread="${shared.id}"]`, { timeout: 10000 });
await guest.locator(`#threads-panel .threads-item[data-thread="${shared.id}"]`).click();
check(
  "each sees the other in the thread",
  !!(await until(async () => {
    const watching = async (p) => p.evaluate(() => document.querySelector("#ask x-watchers")?.shadowRoot?.textContent ?? "");
    return /Gia/.test(await watching(page)) && /Owen/.test(await watching(guest));
  }, 10000)),
);
await guest.locator("#conversation-follow-up input").fill("Is the same catch-all in app/api/users/stripe?");
await guest.locator("#conversation-follow-up input").press("Enter");
check(
  "the guest's turn reaches the owner's open thread live, under the guest's name",
  !!(await until(() => page.evaluate(() => !!document.querySelector('#ask .conversation-author[data-author="Gia"]')), 10000)),
  await modal(),
);
const sharedLines = () => readFileSync(join(project, ".teaide/threads", `${shared.id}.jsonl`), "utf8");
check("the guest's turn is published to the shared sheet with the guest as its author", !!(await until(async () => /"name":"Gia"/.test(sharedLines()), 10000)));
if (shots) await page.screenshot({ path: join(shots, "threads-two-people.png") });
await guest.context().close();
await page.keyboard.press("Escape");

// A goal from the thread links it to the goal's and each agent's worktree.
const goal = await call("start_goal", { text: "Fix the posts API crash after the Prisma migration", context: [{ kind: "conversation", conversation: asked.id }] });
const linked = async () => (await call("thread", { thread: asked.id })).linked ?? [];
check(
  "a goal started from the thread links it to the goal's worktree and branch",
  !!goal.goal && !!(await until(async () => (await linked()).some((place) => place.worktree === `.teaide/worktrees/${goal.goal}` && place.branch === `teaide/${goal.goal}`), 30000)),
  JSON.stringify([goal, await linked()]),
);
check(
  "and to each agent's teaide/<goal>-<agent> worktree",
  !!(await until(async () => (await linked()).some((place) => new RegExp(`^\\.teaide/worktrees/${goal.goal}-a[0-9]+$`).test(place.worktree) && place.branch === place.worktree.replace(".teaide/worktrees/", "teaide/")), 60000)),
  JSON.stringify(await linked()),
);
await call("stop_goal", { goal: goal.goal });
const agentPlace = (await linked()).find((place) => /-a[0-9]+$/.test(place.worktree));
check(
  "agents.threads filters by worktree and by branch",
  !!agentPlace &&
    (await threads({ state: "all", worktree: agentPlace.worktree })).map((t) => t.id).join() === asked.id &&
    (await threads({ state: "all", branch: agentPlace.branch })).map((t) => t.id).join() === asked.id &&
    (await threads({ state: "all", worktree: ".teaide/worktrees/nowhere" })).length === 0 &&
    (await threads({ state: "all", branch: "main" })).some((t) => t.id === asked.id),
  JSON.stringify(agentPlace),
);
const listing = await call("threads", { state: "all" });
check("the list names every worktree that has threads", (listing.places ?? []).some((place) => place.worktree === agentPlace?.worktree) && (listing.places ?? []).some((place) => place.worktree === "."), JSON.stringify(listing.places));
await openThreads(page);
await page.locator("#threads-listing cds-content-switcher-item[value=archived]").click();
await page.locator("#threads-worktree").click();
await page.locator(`#threads-worktree cds-dropdown-item[value="${agentPlace?.worktree}"]`).click();
check(
  "the panel filters by worktree and shows where each thread started",
  !!(await until(() => page.evaluate((id) => [...document.querySelectorAll("#threads-panel .threads-item")].map((item) => item.dataset.thread).join() === id && /Started on main in the main checkout/.test(document.querySelector("#threads-panel .threads-place")?.innerText ?? ""), asked.id), 10000)),
  await page.evaluate(() => document.querySelector("#threads-panel")?.innerText ?? ""),
);
if (shots) await page.screenshot({ path: join(shots, "threads-worktree.png") });
await page.locator("#threads-worktree").click();
await page.locator('#threads-worktree cds-dropdown-item[value=""]').click();
await page.locator("#threads-listing cds-content-switcher-item[value=recent]").click();
await closeThreads(page);

// Another machine's sheet arrives through git.
const remote = "01KAB0F0000000000000000ZZ1";
const event = (id, time, change) => ({ id, conversation: remote, time, count: 0, author: { tag: "person", key: "01KAB0E0000000000000000ZZ9:p3", name: "Ravi", colour: "cyan" }, change });
writeFileSync(
  join(project, ".teaide/threads", `${remote}.jsonl`),
  [event("01KAB0F0000000000000000ZZ2", 1763600000000, { tag: "said", text: "Where are the OG images drawn?", context: [] }), event("01KAB0F0000000000000000ZZ3", 1763600001000, { tag: "shared" })]
    .map((e) => JSON.stringify(e))
    .join("\n") + "\n",
);
check("a sheet from another machine is imported within seconds", !!(await until(async () => (await threads()).some((t) => t.id === remote && t.starter.name === "Ravi"), 10000)));

// Move the project and restart: nothing is keyed by its path.
const before = (await threads({ state: "all" })).map((t) => `${t.id}:${t.title}`).sort();
stop(core.child);
await new Promise((r) => core.child.once("exit", r));
const moved = join(scratch, "renamed-elsewhere");
renameSync(project, moved);
project = moved;
core = launch();
url = await core.url;
await page.context().close();
page = await opened(url);
const after = (await threads({ state: "all" })).map((t) => `${t.id}:${t.title}`).sort();
check("after moving the folder and restarting, every thread is intact", JSON.stringify(before) === JSON.stringify(after), JSON.stringify({ before: before.length, after: after.length }));
check("migrating again adds nothing", (await threads({ state: "all" })).filter((t) => t.title === "Which ORM does the project use?").length === 1);

check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
await browser.close();
process.exit(failed.length === 0 ? 0 : 1);
