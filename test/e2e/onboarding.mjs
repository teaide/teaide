// Step 3 of the demo (demo/run.sh --step 3), onboarding on Dream, end to end on the replay provider: a backend newcomer
// (Sam Okafor) joins the Dream team and gets their Welcome workspace from the organization's and the role's layers;
// the toolchain is ready; the Jira and Notion exports are imported with their ids and links; the handbook draws live
// widgets in its docs; they take the codebase tour; the mentor answers from a shared thread and the code, with
// sources; they ask for Sentry access, which Maya Chen allows from her own session (another core, on the
// organization's workspace); they start the good first issue DREAM-12 as a goal, accept its change and see it merged;
// and the Welcome screen shows their time to a first merged change, from the journal, next to the team's.
// Needs demo/projects/dream-setup.sh once. Usage: node onboarding.mjs [shots-dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { existsSync, mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start, stop } from "./harness.mjs";
import * as chrome from "./chrome.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const shots = process.argv[2];
const results = [];
const timings = [];
const began = Date.now();
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
const mark = (step) => {
  timings.push({ step, seconds: (Date.now() - began) / 1000 });
  console.log(`      ${((Date.now() - began) / 1000).toFixed(1)} s  ${step}`);
};
console.log(`workspace: ${chrome.mode}`);

const project = join(mkdtempSync(join(tmpdir(), "teaide-onboarding-e2e-")), "dream");
const team = `${project}-team`;
const child = start("sh", [join(root, "demo/run.sh"), "--step", "3"], { stdio: ["ignore", "pipe", "inherit"], env: { ...process.env, TEAIDE_DEMO_DIR: project } });
process.on("uncaughtException", (error) => {
  console.error(error);
  stop(child);
  process.exit(1);
});
const [newcomer, approver] = await new Promise((found, failed) => {
  let sam = null;
  let maya = null;
  createInterface({ input: child.stdout }).on("line", (line) => {
    if (line.startsWith("TeaIDE: ")) sam = line.slice("TeaIDE: ".length);
    if (line.startsWith("Approver (Maya Chen): ")) maya = line.slice("Approver (Maya Chen): ".length);
    if (sam && maya) found([sam, maya]);
  });
  child.on("exit", (code) => failed(new Error(`demo/run.sh --step 3 exited with ${code}`)));
});
mark("both cores up");

const events = (folder = project) =>
  readFileSync(join(folder, ".teaide/log/events.jsonl"), "utf8")
    .split("\n")
    .filter((line) => line.trim() !== "")
    .map((line) => JSON.parse(line));
const logged = (kind, folder = project) => events(folder).filter((event) => event.kind === kind);
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const opened = async (url, layout) => {
  const page = await browser.newPage({ viewport: { width: 1600, height: 1000 } });
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(chrome.address(url, { layout }));
  await chrome.drawn(page);
  await page.evaluate(() => {
    const token = new URL(location.href).searchParams.get("token");
    const socket = new WebSocket(`ws://${location.host}/ws?token=${encodeURIComponent(token)}`);
    const ready = new Promise((done) => (socket.onopen = done));
    const waiting = new Map();
    socket.onmessage = (message) => {
      const reply = JSON.parse(message.data).reply;
      if (!reply || (reply.kind !== "tool.answered" && reply.kind !== "tool.refused")) return;
      const found = waiting.get(reply.payload.call);
      if (!found) return;
      waiting.delete(reply.payload.call);
      found(reply.kind === "tool.answered" ? { result: reply.payload.result } : { problem: reply.payload.problem });
    };
    let calls = 0;
    window.e2eTool = async (integration, tool, args) => {
      await ready;
      const call = `onboarding-${++calls}`;
      return new Promise((answered) => {
        waiting.set(call, answered);
        socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration, tool, arguments: args } }));
      });
    };
  });
  return page;
};
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe().catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((r) => setTimeout(r, 200));
  }
};
const tool = async (page, integration, name, args = {}) => {
  for (let attempt = 0; attempt < 100; attempt++) {
    const answer = await page.evaluate(({ integration, name, args }) => window.e2eTool(integration, name, args), { integration, name, args });
    if (answer.problem?.tag !== "integration_unavailable") return answer.result?.error ? { error: answer.result.error } : answer.problem ? { error: answer.problem } : answer.result;
    await page.waitForTimeout(200);
  }
  return { error: "unavailable" };
};
const shoot = async (page, name) => shots && (await page.screenshot({ path: join(shots, `onboarding-${name}.png`) }));
const text = (page, selector) => page.evaluate((selector) => document.querySelector(selector)?.innerText ?? "", selector);
const surface = (name) => `x-surface[surface="${name}"]`;
// The tree a widget drew: the element that holds its surface marker.
const drawnBy = (page, name) => page.evaluate((name) => document.querySelector(`x-surface[surface="${name}"]`)?.parentElement?.innerText ?? "", name);

const sam = await opened(newcomer, "");

// Joining: the profile names the role, the organization's layers apply, the Welcome workspace comes up.
const joined = logged("member.joined");
check("the newcomer joined the team, once, as the journal says", joined.length === 1 && joined[0].payload.person === "sam-okafor" && joined[0].payload.role === "Backend", JSON.stringify(joined.map((event) => event.payload)));
const built = await until(async () => logged("workspace.built").find((event) => event.payload.stack.some((layer) => layer.scope.tag === "role")));
check(
  "the workspace program applies the organization's layer and the backend role's over the starter",
  !!built && ["starter", "org", "role"].every((tag) => built.payload.stack.some((layer) => layer.scope.tag === tag)) && built.payload.stack.some((layer) => layer.scope.tag === "role" && layer.scope.name === "Backend"),
  JSON.stringify(built?.payload.stack.map((layer) => layer.scope)),
);
check("the Welcome layout comes up first, with the Welcome screen in front", !!(await until(async () => /Welcome to the team, Sam Okafor/.test(await text(sam, "#screen")), 60000)), (await text(sam, "#screen")).slice(0, 120));
check("the layout menu says Welcome", (await sam.getAttribute("#layout-menu", "menu-label")) === "Layout: Welcome", await sam.getAttribute("#layout-menu", "menu-label"));
check("the role puts the good first issues on the rail and in the left dock", !!(await until(async () => /DREAM-12/.test(await drawnBy(sam, "FirstTasks")), 30000)), (await drawnBy(sam, "FirstTasks")).slice(0, 160));
mark("joined: the Welcome workspace is drawn");

// The toolchain is ready: the project's opam switch, every tool found.
check("the Welcome screen says the toolchain is ready", !!(await until(async () => /Ready: teaide-dream/.test(await text(sam, "#screen")), 60000)), (await text(sam, "#screen")).match(/Toolchain[\s\S]{0,120}/)?.[0]);
mark("toolchain ready");
await shoot(sam, "welcome");

// The organization's work objects: the Jira export imported with ids and links, the Notion export as docs.
const issue = await tool(sam, "work", "issue", { id: "DREAM-12" });
check("DREAM-12 is a native issue that keeps its Jira key and address", issue.key === "DREAM-12" && issue.origin?.source === "jira" && issue.url === "https://dream-team.atlassian.net/browse/DREAM-12", JSON.stringify({ key: issue.key, origin: issue.origin, error: issue.error }));
const linked = (issue.linked ?? []).map((link) => `${link.relation} ${link.key}`);
check("its links are kept both ways, to native issues with their titles", ["relates to DREAM-11", "blocks DREAM-16", "is a child of DREAM-10"].every((link) => linked.includes(link)), JSON.stringify(linked));
const rotation = await tool(sam, "work", "issue", { id: "DREAM-15" });
check("a link to an issue outside the export keeps pointing at Jira", (rotation.linked ?? []).some((link) => link.key === "PLAT-7" && link.url === "https://dream-team.atlassian.net/browse/PLAT-7"), JSON.stringify(rotation.linked));
const blocker = await tool(sam, "work", "issue", { id: "DREAM-16" });
check("the blocked side sees the blocking issues", ["is blocked by DREAM-12", "is blocked by DREAM-13"].every((link) => (blocker.linked ?? []).some((found) => `${found.relation} ${found.key}` === link)), JSON.stringify(blocker.linked?.map((link) => `${link.relation} ${link.key}`)));
const boards = await tool(sam, "work", "boards");
check("the export's project became a native board with its statuses as columns", boards.boards?.[0]?.columns?.join(",") === "To Do,In Progress,In Review,Done" && boards.boards[0].cards.length === 8, JSON.stringify(boards.boards?.[0]?.columns));
const docs = await tool(sam, "work", "docs");
const notion = (docs.docs ?? []).filter((doc) => doc.origin?.source === "notion");
check("the Notion export became three docs that keep their page ids", notion.length === 3 && notion.some((doc) => doc.title === "Dream handbook" && doc.origin.key === "3f2a9c1e5b7d4e8fa1c2b3d4e5f60718"), JSON.stringify(docs.docs?.map((doc) => [doc.path, doc.origin?.key])));
const handbook = await tool(sam, "work", "doc", { path: "dream-handbook.md" });
check(
  "links between exported pages point at the imported docs, a link outside the export stays as it was",
  /\]\(your-first-week\.md\)/.test(handbook.markdown ?? "") && /\]\(deploying-dream-web\.md\)/.test(handbook.markdown ?? "") && /notion\.so\/dream-team\/Platform-runbooks/.test(handbook.markdown ?? ""),
  (handbook.markdown ?? JSON.stringify(handbook)).slice(0, 300),
);
const imported = logged("work.imported", join(team, "org"));
check("the organization's core logged both imports once", imported.length === 2 && imported.some((event) => event.payload.source === "jira" && event.payload.objects === 8) && imported.some((event) => event.payload.source === "notion"), JSON.stringify(imported.map((event) => event.payload)));

// The handbook: Markdown with live widget fences.
await chrome.command(sam, "Open the team's handbook");
const handbookShown = await until(async () => /Backend onboarding/.test(await drawnBy(sam, "Handbook")), 30000);
if (handbookShown) await sam.locator(`.w-row`, { hasText: "Backend onboarding" }).first().click();
check(
  "the handbook's doc draws its widget fences as the live widgets",
  !!(await until(async () => sam.evaluate(() => ["Toolchain", "Routes", "Hotspots"].every((name) => !!document.querySelector(`.w-md-widget .w-embed[data-widget="${name}"]`))), 60000)),
  await sam.evaluate(() => [...document.querySelectorAll(".w-md-widget")].map((node) => node.dataset.fence).join(", ")),
);
check("a fenced widget draws its own data", !!(await until(async () => /teaide-dream/.test(await sam.evaluate(() => document.querySelector('.w-md-widget .w-embed[data-widget="Toolchain"]')?.innerText ?? "")), 30000)));
await shoot(sam, "handbook");
mark("handbook with live widgets");

// The people: CODEOWNERS with the organization's names, and the history's most active authors.
const owners = await tool(sam, "git", "git_owners", { path: "src/server/csrf.ml" });
check("git_owners reads the project's CODEOWNERS: the last matching rule owns the path", owners.file === ".github/CODEOWNERS" && owners.owners?.join(",") === "@ravi-patel" && owners.rule?.pattern === "/src/server/csrf.ml", JSON.stringify({ file: owners.file, owners: owners.owners, rule: owners.rule, error: owners.error }));
check("and names the most active authors of the path from the history", (owners.authors ?? []).some((author) => author.name === "Anton Bachin"), JSON.stringify(owners.authors?.slice(0, 3)));
await chrome.command(sam, "Show who owns what");
check("the People view names each rule's owners", !!(await until(async () => /Ravi Patel/.test(await drawnBy(sam, "People")) && /src\/server\/csrf\.ml/.test(await drawnBy(sam, "People")), 30000)), (await drawnBy(sam, "People")).slice(0, 200));
await shoot(sam, "people");

// The tour: a layout of the role, a step per part of the codebase, each opening its widget; the last pick is journaled.
await chrome.command(sam, "Take the codebase tour");
check("the Tour layout opens on its first stop", !!(await until(async () => /One library, five parts/.test(await drawnBy(sam, "Tour")), 30000)), (await drawnBy(sam, "Tour")).slice(0, 120));
const stops = ["Routes and handlers", "Where the risk is", "Types that travel", "Who owns what"];
let toured = true;
for (const title of stops) {
  await sam.locator('cds-button[kind="ghost"][size="sm"]', { hasText: "Next" }).first().click();
  toured = toured && !!(await until(async () => new RegExp(title).test(await drawnBy(sam, "Tour")), 10000));
}
check("Next moves through every stop", toured, (await drawnBy(sam, "Tour")).slice(0, 120));
check("each stop opens its widget beside the note", await sam.evaluate(() => ["Modules", "Routes", "Hotspots", "TypeUsage"].every((name) => !!document.querySelector(`x-surface[surface="${name}"]`))));
await shoot(sam, "tour");
await sam.locator('cds-button[kind="ghost"][size="sm"]', { hasText: "Finish the tour" }).first().click();
check("finishing says the tour is done", !!(await until(async () => /You have seen the codebase/.test(await drawnBy(sam, "Tour")), 10000)));
check(
  "the journal keeps the last pick of the tour",
  !!(await until(async () => logged("arrangement.committed").some((event) => event.payload.changes.some((change) => change.tag === "picked" && change.host === "Tour/step" && change.item === "done")), 10000)),
);
mark("tour taken");
await sam.locator('cds-button[kind="ghost"][size="sm"]', { hasText: "Back to Welcome" }).first().click();

// The mentor: Ask mode, answered from the team's shared thread and the code, with sources that open.
const line = await chrome.composer(sam);
await line.click();
await line.fill("How");
await sam.waitForSelector("#command-panel #command-mode", { timeout: 10000 }).catch(() => {});
await sam.locator("#command-mode cds-content-switcher-item[value=ask]").click();
await line.fill("How do I add a route that reads a numeric id?");
await line.press("Enter");
const answer = async () => text(sam, "#ask");
check("the mentor answers in a thread", !!(await until(async () => /int_of_string_opt/.test(await answer()), 60000)), (await answer()).slice(0, 200));
const sources = await sam.evaluate(() => [...document.querySelectorAll("#ask .ask-sources cds-link")].map((link) => link.getAttribute("title")));
check("its sources are the code it read and the shared thread it was answered from", ["example/3-router/router.ml", "src/server/router.ml"].every((path) => sources.includes(path)) && sources.some((path) => /^\.teaide\/threads\/.+\.jsonl$/.test(path)), JSON.stringify(sources));
const received = readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8");
check("the mentor's program read the thread through the agents integration", /Agents\.thread/.test(received) || logged("question.step").length > 0);
await shoot(sam, "mentor");
await sam.locator("#ask .ask-sources cds-link", { hasText: "Shared thread" }).first().click();
check("the thread source opens the shared thread it cites", !!(await until(async () => /Adding a route to dream-web/.test(await answer()) && /Ravi Patel/.test(await answer()), 10000)), (await answer()).slice(0, 160));
await sam.keyboard.press("Escape");
mark("mentor answered");

// Access: requested from the Welcome screen, allowed by Maya Chen from her own session, turned on for Sam.
const integrations = () => JSON.parse(readFileSync(join(project, ".teaide/integrations.json"), "utf8")).integrations;
check("Sentry is off for the newcomer before the grant", integrations().find((entry) => entry.name === "sentry")?.use === "off");
await sam.locator("cds-button", { hasText: "Request access to Sentry" }).first().click();
check("the request is in the newcomer's journal and waits", !!(await until(async () => logged("access.requested").length === 1 && /waiting for Maya Chen/.test(await text(sam, "#screen")), 15000)), (await text(sam, "#screen")).match(/Access[\s\S]{0,80}/)?.[0]);
mark("access requested");
const maya = await opened(approver);
check("the approver's session is the team lead's, on the organization's workspace", logged("member.joined", join(team, "org")).some((event) => event.payload.person === "maya-chen"));
check("the request reaches the approver's review queue", !!(await until(async () => Number(await maya.evaluate(() => document.querySelector("#queue-action cds-badge-indicator")?.getAttribute("count") ?? "0")) > 0, 30000)));
await maya.click("#queue-action");
await maya.waitForSelector("#queue", { timeout: 10000 });
check("the card says who asks for what and why", /Sam Okafor asks for access to sentry/.test(await text(maya, "#queue")) && /production errors/.test(await text(maya, "#queue")), (await text(maya, "#queue")).slice(0, 200));
await shoot(maya, "approver");
const repeated = await tool(sam, "onboarding", "request_access", { capability: "sentry", reason: "again" });
check("asking again while it waits files nothing new", repeated.state === "waiting" && logged("access.requested").length === 1, JSON.stringify(repeated));
await maya.locator("#queue cds-modal-footer-button", { hasText: "Allow" }).first().click();
check("Allow writes the grant into the organization's policy", !!(await until(async () => JSON.parse(readFileSync(join(team, "org/policy.json"), "utf8")).grants.some((grant) => grant.person === "sam-okafor" && grant.capability === "sentry" && grant.by === "maya-chen"), 10000)));
check("the grant reaches the newcomer's journal", !!(await until(async () => logged("access.granted").length === 1 && logged("access.granted")[0].payload.by === "Maya Chen", 15000)));
const sentryAfter = await until(async () => {
  const found = await tool(sam, "sentry", "whoami");
  return found.error ? null : found;
}, 60000);
check("the grant turns Sentry on for the newcomer only, on its demo side as the policy says", integrations().find((entry) => entry.name === "sentry")?.use === "demo");
check("Sentry answers the newcomer, on the Dream world's data", /Sam Okafor/.test(JSON.stringify(sentryAfter ?? {})), JSON.stringify(sentryAfter ?? {}).slice(0, 120));
check("the Welcome screen says who granted it", !!(await until(async () => /granted by Maya Chen/.test(await text(sam, "#screen")), 15000)));
const again = await maya.evaluate(() => document.querySelector("#queue-action cds-badge-indicator")?.getAttribute("count") ?? "0");
check("the approver's queue is empty again", again === "0" || again === null, again);
mark("access granted from the approver's session");

// The good first issue as a goal: started from First tasks, the change accepted, merged into the goal branch.
await sam.locator(".w-row", { hasText: "DREAM-12" }).first().click();
check("picking DREAM-12 shows it with its comment", !!(await until(async () => /Good first one for Sam/.test(await drawnBy(sam, "FirstTasks")), 15000)));
await sam.locator("cds-button", { hasText: "Start DREAM-12" }).first().click();
const queueKind = (page) =>
  page.evaluate(() => {
    const modal = document.querySelector("#queue");
    if (!modal) return "closed";
    if (modal.querySelector("x-diff")) return "diff";
    if (/Allow once/.test(modal.innerText)) return "consent";
    return "other";
  });
let consented = false;
let accepted = false;
for (let round = 0; round < 40 && !accepted; round++) {
  if (!(await until(async () => Number(await sam.evaluate(() => document.querySelector("#queue-action cds-badge-indicator")?.getAttribute("count") ?? "0")) > 0, 240000))) break;
  if ((await queueKind(sam)) === "closed") await sam.click("#queue-action");
  await sam.waitForSelector("#queue");
  const now = await until(async () => ((await queueKind(sam)) === "other" ? null : await queueKind(sam)), 5000);
  if (now === "consent") {
    await sam.locator("#queue cds-modal-footer-button", { hasText: "Allow once" }).first().click();
    consented = true;
    mark("goal started");
  } else if (now === "diff") {
    check("the change holds the route and its expect test", /users/.test(await text(sam, "#queue")));
    await shoot(sam, "change");
    await sam.evaluate(() => document.activeElement?.blur());
    await sam.keyboard.press("a");
    accepted = true;
    mark("change accepted");
  }
  await sam.waitForTimeout(500);
}
await sam.keyboard.press("Escape");
check("starting a goal from a widget asks the person first", consented);
const goal = logged("goal.created").find((event) => /^DREAM-12/.test(event.payload.text));
check("the goal is DREAM-12 with the issue as its text", !!goal, JSON.stringify(logged("goal.created").map((event) => event.payload.text.slice(0, 60))));
check("the change was accepted", accepted);
const merged = await until(async () => logged("diff.merged")[0], 120000);
check("the accepted change is merged into the goal branch", !!merged, JSON.stringify(merged?.payload));
if (merged) {
  const branch = logged("goal.launched")[0]?.payload.branch;
  const users = (() => {
    try {
      return execFileSync("git", ["-C", project, "show", `${branch}:example/3-router/users.ml`], { encoding: "utf8" });
    } catch (error) {
      return "";
    }
  })();
  check("the goal branch holds the Users module and its expect test", /Bad_Request/.test(users) && /let%expect_test/.test(users), branch);
}
mark("change merged");

// The metric: from the journal, the newcomer's time from joining to the first merged change, next to the team's.
const progress = await until(async () => {
  const found = await tool(sam, "onboarding", "progress");
  return found.first_merge ? found : null;
}, 30000);
const reached = Object.fromEntries((progress?.steps ?? []).map((step) => [step.step, step.at]));
check("every step of the way in is reached, in the journal", ["joined", "toured", "asked", "allowed", "started", "accepted", "merged"].every((step) => typeof reached[step] === "number"), JSON.stringify(reached));
const seconds = progress?.first_merge?.seconds;
const expected = merged && joined[0] ? merged.ts - joined[0].ts : null;
check("the time to a first merged change is the journal's: merged minus joined", typeof seconds === "number" && expected !== null && Math.abs(seconds - expected) < 0.01, `${seconds} s, expected ${expected}`);
check("the Welcome screen shows it", !!(await until(async () => /Your time to a first merged change\s*\d/.test(await text(sam, "#screen")), 30000)), (await text(sam, "#screen")).match(/Your time[\s\S]{0,60}/)?.[0]);
check(
  "the organization keeps it, so the team's median counts the newcomer",
  !!(await until(async () => existsSync(join(team, "org/onboarding/sam-okafor.json")), 15000)) && (await tool(sam, "onboarding", "progress")).hires?.length === 4,
);
await shoot(sam, "metric");
mark("metric shown");

check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
console.log("\nStep 3 journey (seconds since demo/run.sh started)");
for (const timing of timings) console.log(`  ${timing.seconds.toFixed(1).padStart(7)}  ${timing.step}`);
await browser.close();
stop(child);
const failures = results.filter((result) => !result.ok);
console.log(`${results.length - failures.length}/${results.length} checks passed`);
process.exit(failures.length === 0 ? 0 : 1);
