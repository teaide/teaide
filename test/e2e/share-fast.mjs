// Share stays fast on a long log, from a cold core. sqlgg's log holds 3300 generated events (one chat of long turns,
// some quoting token-shaped words). The first press of Share, as soon as it shows after the core starts, opens the People sheet in under
// 300 ms, and the core keeps answering while the sheet is open; Create link shows the link in under a second; one press
// of Revoke asks in the row, one press of its Revoke drops the row at once. No page errors. Replay only, a scratch home.
// Usage: node share-fast.mjs [build dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-share-fast-")));
const core = join(build, "core/bin/main.exe");
const env = {
  ...process.env,
  TEAIDE_ORIGIN: "https://teaide-e2e.invalid",
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
  TEAIDE_TEAM_STORE: "file",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 25000 });
setTimeout(() => {
  console.log("FAIL  the run took more than three minutes");
  process.exit(1);
}, 180000).unref();

const repo = join(scratch, "sqlgg");
mkdirSync(join(repo, ".teaide", "log"), { recursive: true });
const git = (...args) => execFileSync("git", ["-C", repo, ...args], { stdio: "ignore" });
git("init", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
writeFileSync(join(repo, "README.md"), "sqlgg: a SQL code generator\n");
git("add", "README.md");
git("commit", "-m", "Fixture");

const crockford = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
const ulid = (ms, n) => {
  const time = Array.from({ length: 10 }, (_, at) => crockford[Math.floor(ms / 32 ** (9 - at)) % 32]).join("");
  const random = Array.from({ length: 16 }, (_, at) => crockford[Math.floor(n / 32 ** (15 - at)) % 32]).join("");
  return time + random;
};
const start = Date.now() / 1000 - 86400;
const conversation = ulid(start * 1000, 0);
const prose = "sqlgg turns SQL queries into typed code; the parser keeps every column's type and the generator writes it out. ";
const events = [];
const push = (kind, payload) => events.push({ seq: events.length + 1, ts: start + events.length, session: "s_fixture", kind, payload });
for (let turn = 0; events.length < 3300; turn++) {
  const question = `k${turn + 1}`;
  const token = turn % 7 === 0 ? ` The old key was ghp_${"x".repeat(36)} and API_KEY=abc123def456.` : "";
  push("question.asked", { question, text: `Question ${turn}: why does the parser fail on INTERSECT?`, items: [], conversation, turn: ulid((start + events.length) * 1000, turn + 1) });
  push("question.message", { question, text: prose.repeat(4) });
  push("question.answered", { question, answer: prose.repeat(40) + token, sources: [], tokens: 7720, cost_usd: null });
}
writeFileSync(join(repo, ".teaide", "log", "events.jsonl"), events.map((event) => JSON.stringify(event)).join("\n") + "\n");

let browser;
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
try {
  const url = new URL(JSON.parse(invoke(["open", repo, "--json"])).project.url);
  url.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const errors = [];
  const owner = await (await browser.newContext({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" })).newPage();
  owner.on("pageerror", (error) => errors.push(`${error}`));
  const sheet = owner.locator(".hs-sheet-blocks[role=dialog]");
  const consent = owner.locator(".hs-sheet[role=dialog]:not(.hs-sheet-blocks)");

  await owner.goto(url.href);
  await owner.locator('.hs-dock [data-dock="view:threads"]').click();
  const share = owner.locator(".hs-appbar [data-share]");
  await share.waitFor({ timeout: 30000 });
  const pressed = Date.now();
  await share.click();
  await owner.waitForFunction(() => document.querySelector('.hs-sheet-blocks [role="tab"][aria-selected="true"]')?.textContent === "People", null, { timeout: 30000 });
  const opened = Date.now() - pressed;
  check("the first Share on a cold core opens the People sheet in under 300 ms", opened < 300, `${opened} ms`);

  const latency = await owner.evaluate(async () => {
    const took = [];
    const end = performance.now() + 4000;
    while (performance.now() < end) {
      const from = performance.now();
      await fetch(`${location.origin}/sw.js?at=${from}`, { cache: "no-store" });
      took.push(performance.now() - from);
      await new Promise((settle) => setTimeout(settle, 100));
    }
    return took.sort((one, other) => other - one).slice(0, 2);
  });
  check("the core keeps answering while the sheet is open (all but one answer under 300 ms, and that one under a second)", latency[1] < 300 && latency[0] < 1000, `${latency.map(Math.round).join(" and ")} ms`);

  await owner.locator(".hs-sheet-blocks .hs-entry-input").fill("Asya");
  const created = Date.now();
  await sheet.locator('[data-press="Create link"]').click();
  const made = await (async () => {
    for (let tries = 0; tries < 100; tries++) {
      if ((await owner.locator(".hs-link-text").count()) > 0) return Date.now() - created;
      if (await consent.count()) {
        await consent.locator(".hs-sheet-actions button").last().click();
        return owner.locator(".hs-link-text").first().waitFor({ timeout: 20000 }).then(() => 0, () => Infinity);
      }
      await owner.waitForTimeout(20);
    }
    return Infinity;
  })();
  check("Create link shows the link in under a second", made < 1000, `${made} ms`);

  const row = sheet.locator(".hs-row").filter({ hasText: "Asya" });
  await row.locator('[data-press="Revoke"]').click();
  check("one press of Revoke asks in the row", await sheet.locator(".hs-row-confirm").getByText(/^Revoke .*’s link\?$/).first().waitFor({ timeout: 300 }).then(() => true, () => false));
  const revoked = Date.now();
  await sheet.locator('.hs-row-confirm [data-press="Revoke"]').click();
  await owner.waitForFunction(() => ![...document.querySelectorAll(".hs-sheet-blocks .hs-row")].some((row) => row.textContent.includes("Asya")), null, { timeout: 10000 }).catch(() => {});
  const gone = Date.now() - revoked;
  check("one press of its Revoke drops the row at once", gone < 300, `${gone} ms`);
  await owner.waitForTimeout(1500);
  check("and it stays gone once the core has revoked it", (await sheet.locator(".hs-row").filter({ hasText: "Asya" }).count()) === 0);
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failed === 0 ? "share-fast: all passed" : `share-fast: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
