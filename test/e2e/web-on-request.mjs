// The agent asks for the web mid-turn. A General chat asks how long to boil eggs: the model has no web, calls
// Capabilities.request, and the thread asks "Let the agent search the web?" with the query. Allow once lets the same
// turn search and read a page, each shown as one line, then the answer. Not now makes it answer from what it knows,
// with no lines. Always allow in General is remembered: the next chat in General searches without asking. Replay
// only, a scratch home, and the web answers from a stub file: no network.
// Usage: node web-on-request.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-web-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "state");
const config = join(scratch, "config");
const stub = join(scratch, "web.json");
const env = {
  ...process.env,
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: config,
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_PROJECTS: scratch,
  TEAIDE_WEB_STUB: "file://" + stub,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });

const hits = (n, topic) => Array.from({ length: n }, (_, at) => ({ title: `${topic} ${at + 1}`, url: `https://site${at + 1}.example.com/${topic.replace(/ /g, "-")}`, snippet: `About ${topic}.` }));
const soft = "how long to boil eggs soft yolk";
const quail = "quail eggs boiling time";
const poach = "poached egg time";
writeFileSync(stub, JSON.stringify({
  searches: [
    { query: soft, results: [{ title: "Soft-boiled eggs: the exact timing", url: "https://example.com/eggs", snippet: "6 minutes for runny, 7 for soft." }, ...hits(4, "eggs")] },
    { query: quail, results: hits(3, "quail eggs") },
    { query: poach, results: hits(2, "poached eggs") },
  ],
  pages: [
    {
      url: "https://example.com/eggs",
      html: "<html><head><title>Soft-boiled eggs</title><script>steal()</script><style>p{}</style></head><body><h1>Soft-boiled eggs</h1><p>Lower cold eggs into boiling water. 6 minutes gives a runny yolk, 7 a soft one &amp; 8 a jammy one.</p></body></html>",
    },
  ],
}));

const program = (said, lines, imports) => [
  said, "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", ...imports.map((name) => "import " + name), "", "",
  "main : Task String String", "main =", ...lines, "```",
];
const request = (query) => program("I'll check the web.", [`    Capabilities.request { capability = Capabilities.Web, why = "${query}" }`, '        |> mapErr (\\_ -> "not allowed")'], ["Capabilities"]);
const search = (query) => program("Searching.", [`    Web.search { query = "${query}" }`, '        |> mapErr (\\_ -> "the search failed")'], ["Web"]);
const fetch = (url) => program("Reading the top result.", [`    Web.fetch { url = "${url}" }`, '        |> mapErr (\\_ -> "the page did not load")'], ["Web"]);

const questions = {
  soft: "How long should I boil eggs for a soft yolk?",
  hard: "How long does a hard-boiled egg take?",
  quail: "How long do quail eggs boil?",
  poach: "How long to poach an egg?",
};
const answers = {
  soft: "For a soft yolk, cook the eggs 6 to 7 minutes in water that already boils, then cool them in cold water for a minute.",
  hard: "I didn't check the web, so this is from what I know: 10 to 12 minutes in boiling water.",
  quail: "Quail eggs need about 2 and a half minutes for a soft yolk.",
  poach: "Poach an egg for about 3 minutes in barely simmering water.",
};
const replay = join(scratch, "replay.json");
const turns = (...replies) => replies.map((reply) => ({ reply }));
writeFileSync(replay, JSON.stringify({
  filings: Object.values(questions).map((words) => ({ words, turns: turns(["```json", JSON.stringify({ chat: "general" }), "```"]) })),
  questions: [
    { question: questions.soft, turns: turns(request(soft), search(soft), fetch("https://example.com/eggs"), answers.soft) },
    { question: questions.hard, turns: turns(request("hard boiled egg time"), answers.hard) },
    { question: questions.quail, turns: turns(request(quail), search(quail), answers.quail) },
    { question: questions.poach, turns: turns(request(poach), search(poach), answers.poach) },
  ],
}));
const model = (folder) => {
  mkdirSync(join(folder, ".teaide"), { recursive: true, mode: 0o700 });
  writeFileSync(join(folder, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));
};
const alpha = join(scratch, "alpha");
mkdirSync(alpha);
for (const args of [["init", "-b", "main"], ["config", "user.name", "Fixture"], ["config", "user.email", "fixture@example.invalid"]]) execFileSync("git", ["-C", alpha, ...args], { stdio: "ignore" });
writeFileSync(join(alpha, "README.md"), "alpha\n");
execFileSync("git", ["-C", alpha, "add", "README.md"], { stdio: "ignore" });
execFileSync("git", ["-C", alpha, "commit", "-m", "Fixture"], { stdio: "ignore" });
model(alpha);
mkdirSync(home, { recursive: true, mode: 0o700 });
model(join(home, "launcher"));

let browser;
let page;
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
try {
  const address = new URL(JSON.parse(invoke(["open", alpha, "--json"])).project.url);
  address.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  const say = page.locator("#ch-say");
  const thread = page.locator(".ch-thread");
  const card = page.locator('.ch-trust[aria-label="Search the web"]');
  const ask = async (words) => {
    await page.locator("[data-chat-new]").click();
    await say.fill(words);
    await say.press("Enter");
    await thread.getByText(words, { exact: true }).waitFor({ timeout: 30000 });
  };

  await ask(questions.soft);
  await card.waitFor({ timeout: 60000 });
  const asked = await card.innerText();
  check("the card asks for the web and names the query", /Let the agent search the web\?/.test(asked) && asked.includes(soft), asked);
  check(
    "the card offers Allow once, Always allow in General and Not now",
    (await card.getByRole("button").allInnerTexts()).join("|") === "Allow once|Always allow in General|Not now",
    (await card.getByRole("button").allInnerTexts()).join("|"),
  );
  const row = page.locator(".ch-row[data-chat]").filter({ hasText: questions.soft });
  await row.filter({ hasText: "needs you" }).waitFor({ timeout: 20000 }).catch(() => {});
  check("the chat's row says it needs you", /needs you/i.test(await row.innerText()), await row.innerText());
  if (screenshots) {
    await page.screenshot({ path: join(screenshots, "web-asked-1440.png") });
    const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, colorScheme: "dark", reducedMotion: "reduce", isMobile: true, hasTouch: true });
    await phone.goto(address.href);
    await phone.locator('.hs-tray [data-dock="view:threads"]').click();
    await phone.locator(".ch-row[data-chat]").filter({ hasText: questions.soft }).click();
    await phone.locator('.ch-trust[aria-label="Search the web"]').waitFor({ timeout: 20000 });
    await phone.waitForTimeout(500);
    await phone.screenshot({ path: join(screenshots, "web-asked-390.png") });
    await phone.close();
  }
  await card.getByRole("button", { name: "Allow once", exact: true }).click();
  await thread.getByText(answers.soft).waitFor({ timeout: 60000 });
  const folded = thread.locator(".ch-steps");
  check(
    "the search and the page read fold into one closed summary line",
    (await folded.count()) === 1 && /^(Searched the web 1 time, read 1 page|Worked for (?:\d+ min )?\d+ s, 2 steps)$/i.test(await folded.locator(":scope > summary").innerText()) && !(await folded.evaluate((group) => group.open)),
    await thread.innerText(),
  );
  if (screenshots) await page.screenshot({ path: join(screenshots, "web-folded-1440.png") });
  await folded.locator(":scope > summary").click();
  let text = await thread.innerText();
  check("after Allow once the same turn searches the web, shown as one line", new RegExp(`Searched the web\\s+for "${soft}"\\s+5 results`).test(text), text);
  check("and reads the page, shown as one line with its words", /Read\s+example\.com\/eggs\s+\d+ words/.test(text), text);
  check("the card is gone and no receipt line stands", (await card.count()) === 0 && !/Allowed once/.test(text));
  if (screenshots) await page.screenshot({ path: join(screenshots, "web-allowed-1440.png") });
  {
    const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, colorScheme: "dark", reducedMotion: "reduce", isMobile: true, hasTouch: true });
    await phone.goto(address.href);
    await phone.locator('.hs-tray [data-dock="view:threads"]').click();
    await phone.locator(".ch-row[data-chat]").filter({ hasText: questions.soft }).click();
    const summary = phone.locator(".ch-steps > summary");
    await summary.waitFor({ timeout: 20000 });
    check("on the phone the summary line is a 44 px touch target", (await summary.boundingBox()).height >= 44, JSON.stringify(await summary.boundingBox()));
    if (screenshots) await phone.screenshot({ path: join(screenshots, "web-folded-390.png") });
    await summary.click();
    check("and it opens to the search and the page read", /Searched the web[\s\S]*Read\s+example\.com\/eggs/.test(await phone.locator(".ch-thread").innerText()));
    if (screenshots) await phone.screenshot({ path: join(screenshots, "web-allowed-390.png") });
    await phone.close();
  }

  await ask(questions.hard);
  await card.waitFor({ timeout: 60000 });
  await card.getByRole("button", { name: "Not now", exact: true }).click();
  await thread.getByText(answers.hard).waitFor({ timeout: 60000 });
  text = await thread.innerText();
  check("after Not now the model answers from what it knows, with no web lines", !/Searched the web|Read example/.test(text), text);

  await ask(questions.quail);
  await card.waitFor({ timeout: 60000 });
  await card.getByRole("button", { name: "Always allow in General", exact: true }).click();
  await thread.getByText(answers.quail).waitFor({ timeout: 60000 });
  await thread.locator(".ch-steps").evaluateAll((folds) => folds.forEach((fold) => (fold.open = true)));
  check("after Always the turn searches", /Searched the web\s+for "quail eggs boiling time"\s+3 results/.test(await thread.innerText()));

  await ask(questions.poach);
  await thread.getByText(answers.poach).waitFor({ timeout: 60000 });
  await thread.locator(".ch-steps").evaluateAll((folds) => folds.forEach((fold) => (fold.open = true)));
  text = await thread.innerText();
  check("a later chat in General searches without asking", /Searched the web\s+for "poached egg time"\s+2 results/.test(text), text);

  const events = readFileSync(join(home, "launcher", ".teaide/log/events.jsonl"), "utf8").trim().split("\n").map((line) => JSON.parse(line));
  const askedEvents = events.filter((event) => event.kind === "capability.asked");
  check("General's core asked three times, never for the fourth chat", askedEvents.length === 3 && !askedEvents.some((event) => event.payload.why === poach), JSON.stringify(askedEvents.map((event) => event.payload.why)));
  check(
    "each answer is journaled as the person gave it",
    JSON.stringify(events.filter((event) => event.kind === "capability.answered").map((event) => event.payload.answer)) === JSON.stringify(["once", "not_now", "always"]),
  );
  const remembered = JSON.parse(readFileSync(join(config, "capabilities.json"), "utf8"));
  check("Always is remembered for General only", remembered.places.length === 1 && remembered.places[0].capabilities.join() === "web", JSON.stringify(remembered));
  const read = events.find((event) => event.kind === "question.acted" && event.payload.action[0] === "web_read");
  check("the page was read without its script", !!read && !/steal/.test(JSON.stringify(read)), JSON.stringify(read));
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
  if (page) console.log("thread: " + (await page.locator(".ch-main").innerText().catch(() => "")).slice(0, 2000));
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failed === 0 ? "web-on-request: all passed" : `web-on-request: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
