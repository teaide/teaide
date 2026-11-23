import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { mkdtempSync, mkdirSync, writeFileSync, existsSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

// Pull requests from any agent in the review queue: a core whose GitHub entry is live, reached as the recorded
// GitHub fixture (the demo server's taxonomy world, with pull requests from Claude Code, Codex, Cursor, Copilot,
// Devin and a person), so every ruling's write asks the consent card and nothing reaches github.com. It checks the
// attribution, the queue's agent filter, the review document (in a pack) or the queue card (built-in screens),
// Approve and Ask for changes as GitHub reviews behind the consent card, the journal's audit trail, a merge that
// takes an item out, and a restart that keeps the queue without landing anything twice.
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
    if (shots && page) page.screenshot({ path: join(shots, `queue-external-fail-${failures}.png`) }).catch(() => {});
  }
};
const taxonomy = join(root, "demo/projects/taxonomy");
if (!existsSync(join(taxonomy, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}

const scratch = mkdtempSync(join(tmpdir(), "teaide-queue-external-"));
const project = join(scratch, "taxonomy");
execFileSync("git", ["clone", "-q", taxonomy, project]);
execFileSync("git", ["-C", project, "remote", "remove", "origin"]);
execFileSync("git", ["-C", project, "remote", "add", "github", "https://github.com/taxonomy-team/taxonomy.git"]);
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n");
mkdirSync(join(project, ".teaide"));
const config = join(scratch, "config");
mkdirSync(config);
const catalog = JSON.parse(execFileSync(join(build, "integrations/teaide_mcp.exe"), ["catalog"], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }));
catalog.integrations = catalog.integrations
  .filter((entry) => ["workspace", "git", "github"].includes(entry.name))
  .map((entry) => (entry.name === "github" ? { ...entry, use: "live", needs: [], live: { transport: "stdio", command: "teaide-mcp", args: ["github"], env: {} } } : entry));
writeFileSync(join(project, ".teaide/integrations.json"), JSON.stringify(catalog));
const log = join(project, ".teaide/log/events.jsonl");
const events = () => (existsSync(log) ? readFileSync(log, "utf8").split("\n").filter((line) => line.trim() !== "").map((line) => JSON.parse(line)) : []);
const kinds = (kind) => events().filter((event) => event.kind === kind);
const landedOf = (number) => kinds("pull.landed").filter((event) => event.payload.snapshot.number === number).at(-1)?.payload.snapshot;

const env = { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy", TEAIDE_CONFIG: config, TEAIDE_NAME: "Anya", TEAIDE_QUEUE_EVERY: "3" };
const launch = async () => {
  const core = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"], env });
  const url = await new Promise((r) => createInterface({ input: core.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
  return { core, url };
};
let { core, url } = await launch();
process.on("uncaughtException", async (error) => {
  console.error(error);
  if (shots && page) await page.screenshot({ path: join(shots, "queue-external-crash.png") }).catch(() => {});
  process.exit(1);
});
const browser = await chromium.launch({ channel: "chrome", headless: true });
page = await browser.newPage({ viewport: { width: 1600, height: 1000 } });
const errors = [];
const foreign = [];
const watch = (opened, origin) => {
  opened.on("pageerror", (e) => errors.push(String(e)));
  opened.on("console", (m) => m.type() === "error" && errors.push(m.text()));
  opened.on("request", (r) => !r.url().startsWith(origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
};
watch(page, new URL(url).origin);
await page.goto(chrome.address(url));
await chrome.drawn(page);
console.log(`workspace: ${chrome.mode}`);

const until = async (probe, timeout = 20000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe().catch(() => null);
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(250);
  }
};
const shot = async (name) => shots && (await page.screenshot({ path: join(shots, `queue-external-${name}.png`) }).catch(() => {}));
const tool = (integration, name, args) =>
  page.evaluate(
    async ({ integration, name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `q-${Math.random().toString(16).slice(2)}`;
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
const github = async (name, args) => (await tool("github", name, { owner: "taxonomy-team", repo: "taxonomy", ...args })).payload.result;
const reviewsOf = async (number) => (await github("pull_request_read", { method: "get_reviews", pullNumber: number })).filter((review) => review.user.login === "anya");
const heading = () => page.evaluate(() => document.querySelector("#queue cds-modal-heading")?.innerText ?? "");
const label = () => page.evaluate(() => document.querySelector("#queue cds-modal-label")?.innerText ?? "");
const queueText = () => page.evaluate(() => document.querySelector("#queue cds-modal-body")?.innerText ?? "");
const footer = (text) => page.locator("#queue cds-modal-footer-button", { hasText: new RegExp(`^\\s*${text}\\s*$`) }).first();
const openQueue = async () => {
  if (!(await page.locator("#queue").count())) await page.locator(chrome.queue).click();
  await page.waitForSelector("#queue", { timeout: 10000 });
};
const closeQueue = async () => {
  await page.keyboard.press("Escape");
  await page.waitForSelector("#queue", { state: "detached", timeout: 5000 }).catch(() => null);
};
const filterTo = async (key) => {
  await openQueue();
  await page.locator(`#queue cds-content-switcher-item[data-filter="${key}"]`).click({ timeout: 10000 });
};
const asked = async () => !!(await until(async () => /^Allow github\.pull_request_review_write\?/.test(await heading()), 30000));

// The queue lands every agent's pull request, and the person's own review request, with who wrote it
const expected = [
  { number: 102, vendor: "claude_code", signal: "trailer", asked: "misha" },
  { number: 103, vendor: "codex", signal: "marker", asked: "lena" },
  { number: 104, vendor: "cursor", signal: "trailer", asked: "oleg" },
  { number: 105, vendor: "copilot", signal: "author", asked: "lena" },
  { number: 106, vendor: "devin", signal: "author", asked: "igor" },
  { number: 91, vendor: "human", signal: "author", asked: "misha" },
];
check("pull requests from five agents and a person land in the queue", !!(await until(async () => expected.every((pull) => landedOf(pull.number)), 60000)), JSON.stringify(kinds("pull.landed").map((e) => e.payload.snapshot.number)));
for (const pull of expected) {
  const landed = landedOf(pull.number);
  check(
    `#${pull.number} is attributed to ${pull.vendor} by its ${pull.signal}, asked by ${pull.asked}`,
    landed?.attribution.vendor.tag === pull.vendor && landed?.attribution.signal.tag === pull.signal && landed?.asked_by === pull.asked,
    JSON.stringify(landed?.attribution) + " " + landed?.asked_by,
  );
}
check("drafts and pull requests that ask nobody's review here stay out", !landedOf(93) && !landedOf(92) && !landedOf(90));
check("a pull request carries its task, checks, linked issues and files", (() => {
  const devin = landedOf(106);
  return devin?.task_link?.startsWith("https://app.devin.ai/sessions/") && devin.checks.some((c) => c.state.tag === "failed") && devin.issues[0]?.number === 97 && devin.files.map((f) => f.path).join() === "lib/auth.ts,env.mjs";
})());
const landings = kinds("pull.landed").length;
await page.waitForTimeout(8000);
check("refreshes land nothing twice", kinds("pull.landed").length === landings, `${landings} → ${kinds("pull.landed").length}`);
const listed = await tool("queue", "pulls", { vendor: "copilot" });
check("the queue integration lists the items by vendor", listed.payload.result?.pulls?.length === 1 && listed.payload.result.pulls[0].agent === "Copilot", JSON.stringify(listed.payload).slice(0, 300));

// The queue with its agent filter
await openQueue();
check("the queue shows a pull request with who wrote it", !!(await until(async () => /^#\d+ /.test(await heading()) && /Detected from/.test(await queueText()), 20000)), await heading());
const offered = await page.evaluate(() => [...document.querySelectorAll("#queue cds-content-switcher-item")].map((item) => item.dataset.filter));
check("the filter offers every vendor in the queue", ["all", "claude_code", "codex", "cursor", "copilot", "devin", "human"].every((key) => offered.includes(key)), offered.join());
await filterTo("codex");
check("filtering by Codex leaves its one pull request", !!(await until(async () => /^#103 OG: dark variant/.test(await heading()) && /1 of 1/.test(await label()), 10000)), `${await label()} ${await heading()}`);
check(
  "the card says how the agent was told, who asked, the task and the checks",
  /Detected from its description has “chatgpt\.com\/codex\/tasks\/”[\s\S]*Asked by\s*lena[\s\S]*Task\s*#98 Dark variant for blog post OG images[\s\S]*2 passed/.test(await queueText()),
  (await queueText()).slice(0, 400),
);
await shot("filtered");

// The review: the review document of a pack, or the queue card of the built-in screens
const approve = async () => {
  if (chrome.packed) await page.locator('.wb-document:not([hidden]) .wb-ruling[data-ruling="Approve on GitHub"]').click({ timeout: 10000 });
  else {
    await filterTo("codex");
    await footer("Approve").click();
  }
};
if (chrome.packed) {
  await footer("Open the review").click();
  check(
    "the pull request opens as the same review document as an agent's diff",
    !!(await until(async () => page.evaluate(() => /^doc:review:taxonomy-team\/taxonomy#103$/.test(document.querySelector("#code-tabs")?.getAttribute("value") ?? "") && document.querySelectorAll(".wb-review .wb-review-file").length === 2), 15000)),
  );
  check("the review steps through its changes", !!(await until(async () => /Change 1 of \d/.test(await page.evaluate(() => document.querySelector('.wb-review [data-review="position"]')?.innerText ?? "")), 10000)));
  await page.locator('.wb-review-file[data-file="__tests__/og.test.ts"] cds-checkbox').click();
  check("Viewed folds a file away", !!(await until(async () => page.evaluate(() => document.querySelectorAll('.wb-review-file[data-file="__tests__/og.test.ts"] x-diff').length === 0), 10000)));
  await page.locator("#layout-menu").click();
  await page.locator('cds-header-menu-item[data-layout="Review"]').click();
  check(
    "the Review layout opens a waiting pull request when no agent's diff waits",
    !!(await until(async () => page.evaluate(() => /^doc:review:taxonomy-team\/taxonomy#102$/.test(document.querySelector("#code-tabs")?.getAttribute("value") ?? "")), 15000)),
  );
  const navigator = () => page.evaluate(() => document.querySelector('.wb-view[data-view="agents"]')?.innerText ?? "");
  check("the review navigator lists the pull requests by agent", !!(await until(async () => /All 6[\s\S]*#105 ModeToggle[\s\S]*Copilot · asked by lena/.test(await navigator()), 15000)), (await navigator()).slice(0, 300));
  await page.locator('.wb-view[data-view="agents"] .w-row', { hasText: "#103 OG" }).first().click();
  check(
    "a navigator row opens its review",
    !!(await until(async () => page.evaluate(() => /^doc:review:taxonomy-team\/taxonomy#103$/.test(document.querySelector("#code-tabs")?.getAttribute("value") ?? "")), 15000)),
  );
  check(
    "the evidence view tells who wrote it, who asked and what was checked",
    !!(await until(async () => /Codex[\s\S]*Written by[\s\S]*chatgpt\.com\/codex\/tasks\/[\s\S]*Asked[\s\S]*lena[\s\S]*Checked[\s\S]*CI \/ test/.test(await page.evaluate(() => document.querySelector('.wb-view[data-view="evidence"] .wb-evidence')?.innerText ?? "")), 15000)),
    await page.evaluate(() => document.querySelector('.wb-view[data-view="evidence"]')?.innerText.slice(0, 300) ?? ""),
  );
  await shot("review");
}

// Approve: the consent card before any write; Deny writes nothing, Allow once writes one approving review
await approve();
check("Approve asks the consent card for the review write", await asked(), await heading());
check(
  "the consent card names the review it would write",
  !!(await until(async () => /APPROVE/.test(await page.evaluate(() => document.querySelector("#queue .consent-arguments")?.innerText ?? "")) && /Asked by your ruling on #103/.test(await queueText()), 10000)),
);
check("a ruling's card offers no Always", (await page.locator("#queue cds-modal-footer-button", { hasText: /Always/ }).count()) === 0);
check("nothing is written before the person answers", (await reviewsOf(103)).length === 0);
await shot("consent");
await footer("Deny").click();
check("Deny leaves GitHub untouched and says so", !!(await until(async () => /Nothing was written to GitHub/.test(await chrome.said(page)), 15000)) && (await reviewsOf(103)).length === 0, await chrome.said(page));
check("a denied ruling leaves the pull request waiting", kinds("pull.ruled").length === 0 && kinds("consent.answered").some((e) => e.payload.grant.tag === "deny"));
await closeQueue();
await approve();
check("the next ruling asks again", await asked(), await heading());
await footer("Allow once").click();
check(
  "Allow once lands one approving review on the revision that was read",
  !!(await until(async () => {
    const reviews = await reviewsOf(103);
    return reviews.length === 1 && reviews[0].state === "APPROVED" && reviews[0].commit_id === landedOf(103).revision;
  })),
  JSON.stringify(await reviewsOf(103)),
);
check("the approval is in the journal with who ruled", !!(await until(async () => kinds("pull.ruled").some((e) => e.payload.pull === "taxonomy-team/taxonomy#103" && e.payload.ruling.tag === "approve" && e.payload.name === "Anya"))));
await closeQueue();

// Ask for changes: the note goes to GitHub as the review
await filterTo("devin");
check("filtering by Devin shows its pull request", !!(await until(async () => /^#106 Auth/.test(await heading()), 10000)), await heading());
await footer("Ask for changes").click();
check("Ask for changes wants a note first", !!(await until(async () => /write the author a note first/.test(await chrome.said(page)), 10000)) && /^#106 Auth/.test(await heading()), await chrome.said(page));
await page.locator("#queue #return-note input").fill("Keep the activation template required in production; fall back only on previews.");
await footer("Ask for changes").click();
check("Ask for changes asks the consent card too", await asked(), await heading());
await footer("Allow once").click();
check(
  "the note lands as a review that requests changes",
  !!(await until(async () => (await reviewsOf(106)).some((r) => r.state === "CHANGES_REQUESTED" && r.body.startsWith("Keep the activation template")))),
  JSON.stringify(await reviewsOf(106)),
);
await closeQueue();

// The journal as audit: who asked, which agent wrote it, who approved it, what it touched
const audit = (pull) => {
  const all = events();
  const landed = all.filter((e) => e.kind === "pull.landed" && e.payload.snapshot.pull === pull).at(-1)?.payload.snapshot;
  const consents = all.filter((e) => e.kind === "consent.asked" && e.payload.asker.tag === "review" && e.payload.asker.value === pull).map((e) => e.payload.consent);
  const answers = all.filter((e) => e.kind === "consent.answered" && consents.includes(e.payload.consent)).map((e) => e.payload.grant.tag);
  const ruled = all.find((e) => e.kind === "pull.ruled" && e.payload.pull === pull)?.payload;
  return { asked: landed?.asked_by, agent: landed?.attribution.vendor.tag, touched: landed?.files.map((f) => f.path), answers, ruled: ruled && `${ruled.ruling.tag} by ${ruled.name}` };
};
const approved = audit("taxonomy-team/taxonomy#103");
check(
  "the journal tells who asked, which agent wrote it, who approved it and what it touched",
  approved.asked === "lena" && approved.agent === "codex" && approved.touched.join() === "app/api/og/route.tsx,__tests__/og.test.ts" && approved.answers.join() === "deny,once" && approved.ruled === "approve by Anya",
  JSON.stringify(approved),
);
const returned = audit("taxonomy-team/taxonomy#106");
check("the journal keeps the request for changes with its consent", returned.agent === "devin" && returned.answers.join() === "once" && returned.ruled === "request_changes by Anya", JSON.stringify(returned));

// A pull request closed on GitHub leaves the queue
await github("update_pull_request", { pullNumber: 104, state: "closed" });
check("a pull request closed on GitHub leaves the queue", !!(await until(async () => kinds("pull.ended").some((e) => e.payload.pull === "taxonomy-team/taxonomy#104" && e.payload.ending.tag === "closed"), 30000)));
await openQueue();
check("the queue counts what still waits", !!(await until(async () => page.evaluate(() => /All 3/.test(document.querySelector('#queue cds-content-switcher-item[data-filter="all"]')?.innerText ?? "")), 15000)), await page.evaluate(() => document.querySelector("#queue .queue-filter")?.innerText));
await closeQueue();

// A restart keeps the queue and lands nothing twice
const before = kinds("pull.landed").length;
await page.close();
stop(core);
await new Promise((resolved) => setTimeout(resolved, 1500));
({ core, url } = await launch());
const restarted = await browser.newPage({ viewport: { width: 1600, height: 1000 } });
watch(restarted, new URL(url).origin);
page = restarted;
await page.goto(chrome.address(url));
await chrome.drawn(page);
await openQueue();
check(
  "after a restart the queue holds the same items",
  !!(await until(async () => /All 3/.test(await page.evaluate(() => document.querySelector('#queue cds-content-switcher-item[data-filter="all"]')?.innerText ?? "")), 20000)),
  await page.evaluate(() => document.querySelector("#queue .queue-filter")?.innerText),
);
await page.waitForTimeout(8000);
check("refreshes after the restart land nothing twice", kinds("pull.landed").length === before, `${before} → ${kinds("pull.landed").length}`);
await shot("restarted");

stop(core);
check("no requests outside the core origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.length === 0, JSON.stringify(errors.slice(0, 5)));
await browser.close();
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
console.log(`${results.filter((r) => r.ok).length}/${results.length}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
