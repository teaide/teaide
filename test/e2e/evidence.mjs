import { chromium } from "playwright-core";
import { execFileSync, spawnSync } from "node:child_process";
import { createInterface } from "node:readline";
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import * as chrome from "./chrome.mjs";
import { start, stop } from "./harness.mjs";

// The evidence pack on the demo's replay (no tokens): the taxonomy goal runs on a real core, its consent is allowed,
// its question answered, its first diff returned and the rework accepted and merged. The evidence card's "Export
// evidence" writes the pack of the change waiting; "export evidence for this month" in the composer writes the
// month's pack; the command line exports the same month as JSON and HTML, whose summary counts match what the journal
// says, verifies it, and fails it once one byte of a cited journal line changes. The HTML prints on A4 with nothing
// running past the page's width.
// Usage: node evidence.mjs [build dir] [shots dir]
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${ok || !detail ? "" : " — " + detail}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-evidence-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
mkdirSync(join(project, "app/api/posts"), { recursive: true });
const route = ["demo/projects/taxonomy/app/api/posts/route.ts", "../../../demo/projects/taxonomy/app/api/posts/route.ts"].map((path) => join(root, path)).find(existsSync);
copyFileSync(route, join(project, "app/api/posts/route.ts"));
writeFileSync(join(project, ".gitignore"), "widgets/\n.teaide/\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ budget: 400000, edits: "ask_before_changes" }));

const core = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy" },
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: core.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const log = join(project, ".teaide/log/events.jsonl");
const events = () => (existsSync(log) ? readFileSync(log, "utf8").split("\n").filter((line) => line.trim() !== "").map((line) => JSON.parse(line)) : []);
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((r) => setTimeout(r, 200));
  }
};

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
await page.goto(chrome.address(url, { layout: "" }));
await chrome.drawn(page);
const send = (kind, payload) =>
  page.evaluate(
    async ({ kind, payload }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      socket.send(JSON.stringify({ kind, payload }));
      await new Promise((r) => setTimeout(r, 400));
      socket.close();
    },
    { kind, payload },
  );

// The goal of the demo, answered through the core as the queue would answer it
await send("input.submit", { text: "Fix the posts API crash after the Prisma migration" });
const goal = (await until(() => events().find((e) => e.kind === "goal.created")?.payload.goal, 20000)) ?? "";
check("the demo goal starts on the replay", goal !== "", goal);
const answered = new Set();
let carded = false;
const evidenceDir = join(project, ".teaide/evidence");
const written = (name) => existsSync(join(evidenceDir, name));
const ended = await until(async () => {
  const all = events();
  const settled = (key, kinds) => all.some((e) => kinds.includes(e.kind) && Object.values(e.payload).includes(key));
  for (const e of all) {
    if (e.kind === "consent.asked" && !settled(e.payload.consent, ["consent.answered"]) && !answered.has(e.payload.consent)) {
      answered.add(e.payload.consent);
      await send("consent.answer", { consent: e.payload.consent, grant: "once" });
    } else if (e.kind === "decision.asked" && !settled(e.payload.decision, ["decision.answered"]) && !answered.has(e.payload.decision)) {
      answered.add(e.payload.decision);
      await send("decision.answer", { decision: e.payload.decision, choice: e.payload.options.find((o) => /both/i.test(o)) ?? e.payload.options[0] });
    } else if (e.kind === "diff.staged" && !settled(e.payload.diff, ["diff.accepted", "diff.returned"]) && !answered.has(e.payload.diff)) {
      const returned = all.some((x) => x.kind === "diff.returned");
      if (!returned) {
        answered.add(e.payload.diff);
        await send("diff.return", { diff: e.payload.diff, note: "Add a Retry-After header" });
      } else {
        if (!carded) {
          carded = true;
          // The evidence card of the change waiting: the room on the Agents layout, its Export evidence button
          await page.goto(chrome.address(url, { layout: "Agents" }));
          await chrome.drawn(page);
          const button = page.locator('#canvas .w-evidence [data-ruling="Export evidence"]').first();
          const shown = await button.waitFor({ timeout: 30000 }).then(() => true, () => false);
          check("the evidence card of the change waiting offers Export evidence", shown, await page.evaluate(() => document.querySelector("#canvas")?.dataset.view ?? "no canvas"));
          if (shots) await page.screenshot({ path: join(shots, "evidence-card.png") });
          const past = await page.evaluate(() => {
            const card = document.querySelector("#canvas .w-evidence");
            const edge = Math.max(card.getBoundingClientRect().right, document.querySelector("#canvas .w-wheel")?.getBoundingClientRect().right ?? 0);
            return [...card.querySelectorAll("*")].filter((node) => node.getBoundingClientRect().right > edge + 1).map((node) => `${node.localName}.${node.className}`).slice(0, 4);
          });
          check("the card's three actions stay inside its column", past.length === 0, past.join("; "));
          if (shown) await button.click();
          const file = `evidence-${e.payload.diff}.html`;
          check("Export evidence on the card writes that change's pack beside the journal", !!(await until(() => written(file) && written(file.replace(/html$/, "json")), 10000)), readdirSync(project + "/.teaide").join());
          const told = () => chrome.said(page);
          check("over the canvas, which has no status bar, the shell says what the pack holds and where it went", !!(await until(async () => /Evidence for 1 change, 0 independently approved, \d+ exceptions?: .*evidence-d\d+\.html/.test(await told()), 8000)), await told());
          if (shots) await page.screenshot({ path: join(shots, "evidence-told.png") });
        }
        answered.add(e.payload.diff);
        await send("diff.accept", { diff: e.payload.diff });
      }
    }
  }
  return all.some((e) => e.kind === "goal.ended" && e.payload.goal === goal);
}, 180000);
check("the demo goal ends with its change merged", !!ended && events().some((e) => e.kind === "diff.merged"), JSON.stringify(events().filter((e) => e.kind === "goal.ended")));

// The month's pack, asked for in words with no model
const now = new Date();
const from = `${now.getUTCFullYear()}-${String(now.getUTCMonth() + 1).padStart(2, "0")}-01`;
const last = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + 1, 0));
const to = `${last.getUTCFullYear()}-${String(last.getUTCMonth() + 1).padStart(2, "0")}-${String(last.getUTCDate()).padStart(2, "0")}`;
const goalsBefore = events().filter((e) => e.kind === "goal.created").length;
const line = await chrome.composer(page);
await line.fill("export evidence for this month");
await line.press("Enter");
check("“export evidence for this month” writes the month's pack", !!(await until(() => written(`evidence-${from}-to-${to}.html`), 15000)), existsSync(evidenceDir) ? readdirSync(evidenceDir).join() : "none");
check("the words start no goal and need no model", events().filter((e) => e.kind === "goal.created").length === goalsBefore);
const before = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 0));
const previous = `${before.getUTCFullYear()}-${String(before.getUTCMonth() + 1).padStart(2, "0")}`;
await chrome.command(page, "Export evidence for last month");
check("the palette's “Export evidence for last month” writes last month's pack", !!(await until(() => written(`evidence-${previous}-01-to-${previous}-${String(before.getUTCDate()).padStart(2, "0")}.json`), 15000)), existsSync(evidenceDir) ? readdirSync(evidenceDir).join() : "none");
stop(core);

// The command line: the same month as JSON and as HTML, with the counts the journal gives
const teaide = join(build, "core/bin/main.exe");
const out = mkdtempSync(join(tmpdir(), "teaide-evidence-out-"));
const json = join(out, "pack.json");
const html = join(out, "pack.html");
const exported = spawnSync(teaide, ["evidence", "export", "--project", project, "--from", from, "--to", to, "--format", "json", "--out", json], { encoding: "utf8" });
spawnSync(teaide, ["evidence", "export", "--project", project, "--from", from, "--to", to, "--out", html], { encoding: "utf8" });
check("teaide evidence export writes the JSON and the HTML", exported.status === 0 && existsSync(json) && existsSync(html), exported.stderr);
const pack = JSON.parse(readFileSync(json, "utf8"));
const all = events();
const staged = all.filter((e) => e.kind === "diff.staged").map((e) => e.payload.diff);
const merged = all.filter((e) => e.kind === "diff.merged").map((e) => e.payload.diff);
const askers = new Set(all.filter((e) => e.kind === "goal.asked").map((e) => e.payload.by));
const independent = staged.filter((diff) => all.some((e) => e.kind === "review.ruled" && e.payload.item.diff === diff && e.payload.verdict.tag === "approve" && !askers.has(e.payload.by)));
const unapproved = pack.summary.exceptions.filter((x) => x.kind === "merged-without-independent-approval").map((x) => x.change);
check(
  "the summary counts what the journal holds: every staged change, independent approvals, and each merged change without one as an exception",
  pack.schema === "teaide.evidence/1" &&
    pack.summary.changes === staged.length &&
    pack.summary.independent === independent.length &&
    unapproved.length === merged.filter((diff) => !independent.includes(diff)).length &&
    pack.changes.every((change) => change.cites.length > 0 && /^[0-9a-f]{64}$/.test(change.chain)),
  JSON.stringify({ summary: pack.summary, staged, merged, independent }),
);
console.log(`summary: ${pack.summary.changes} changes, ${pack.summary.independent} independent (${pack.summary.independent_percent}%), exceptions: ${pack.summary.exceptions.map((x) => `${x.change} ${x.kind}`).join("; ")}`);
const verified = spawnSync(teaide, ["evidence", "verify", json], { encoding: "utf8" });
const verifiedHtml = spawnSync(teaide, ["evidence", "verify", html], { encoding: "utf8" });
check("teaide evidence verify passes the JSON and the HTML against the journal", verified.status === 0 && verifiedHtml.status === 0, verified.stderr + verifiedHtml.stderr);
const copy = mkdtempSync(join(tmpdir(), "teaide-evidence-tampered-"));
mkdirSync(join(copy, ".teaide/log"), { recursive: true });
const cited = pack.changes[0].cites.at(-1).seq;
writeFileSync(
  join(copy, ".teaide/log/events.jsonl"),
  readFileSync(log, "utf8")
    .split("\n")
    .map((text) => (text.startsWith(`{"seq":${cited},`) ? text.replace(/"ts":(\d)/, (_, d) => `"ts":${(Number(d) + 1) % 10}`) : text))
    .join("\n"),
);
const tampered = spawnSync(teaide, ["evidence", "verify", json, "--project", copy], { encoding: "utf8" });
check("one changed byte in a cited journal line fails verify, naming the event", tampered.status !== 0 && tampered.stderr.includes(`event ${cited}`), tampered.stdout + tampered.stderr);

// The HTML on A4: printed, nothing runs past the page's width, and every change has its own page
const reader = await browser.newPage({ viewport: { width: 688, height: 1000 } });
await reader.goto(`file://${html}`);
await reader.emulateMedia({ media: "print" });
const overflow = await reader.evaluate(() => {
  const width = document.documentElement.clientWidth;
  return [...document.querySelectorAll("body *")]
    .filter((node) => {
      const box = node.getBoundingClientRect();
      return box.width > 0 && (box.right > width + 0.5 || node.scrollWidth > node.clientWidth + 1) && getComputedStyle(node).overflowX !== "auto";
    })
    .slice(0, 5)
    .map((node) => `${node.localName}.${node.className} ${Math.round(node.getBoundingClientRect().right)}/${width}`);
});
check("the report printed at A4's width has nothing running past the page", overflow.length === 0, overflow.join("; "));
const pdf = await reader.pdf({ format: "A4", printBackground: true });
const pages = (pdf.toString("latin1").match(/\/Type\s*\/Page[^s]/g) ?? []).length;
check("the summary prints first and each change starts a page of its own", pages >= 1 + pack.summary.changes, `${pages} pages for ${pack.summary.changes} changes`);
if (shots) writeFileSync(join(shots, "evidence.pdf"), pdf);
check("no page errors", errors.length === 0, errors.join(" | "));

await browser.close();
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
