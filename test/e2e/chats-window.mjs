// Chats across projects, step 3: one window. The page of one project's core (alpha) lists General and every opened
// project (beta, gamma) with their chats; a general question asked from New chat starts in General and is answered by
// General's core in the same page; a chat started in beta is answered by beta's core in the same page, and a follow-up
// sent from this page is answered there too. The page never leaves its address. A listed project whose folder is now a file
// says in words that it didn't open, with the report behind Details. Replay only, scratch home.
// Usage: node chats-window.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdtempSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-window-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "state");
const env = {
  ...process.env,
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_PROJECTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });

const general = "How do Postgres and SQLite lock rows?";
const generalAnswer = "Postgres locks rows; SQLite locks the whole file for each write.";
const asked = "What does the beta README say?";
const askedAnswer = "The beta README says hello from beta.";
const followUp = "And who wrote it?";
const followAnswer = "Beta's fixture wrote it.";
const replay = join(scratch, "replay.json");
writeFileSync(replay, JSON.stringify({
  questions: [
    { question: general, turns: [{ reply: generalAnswer }, { reply: generalAnswer }, { reply: generalAnswer }] },
    { question: asked, turns: [{ reply: askedAnswer }, { reply: askedAnswer }, { reply: askedAnswer }] },
    { question: followUp, turns: [{ reply: followAnswer }, { reply: followAnswer }, { reply: followAnswer }] },
  ],
}));
const model = (folder) => {
  mkdirSync(join(folder, ".teaide"), { recursive: true, mode: 0o700 });
  writeFileSync(join(folder, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));
};
const repository = (name) => {
  const path = join(scratch, name);
  mkdirSync(path);
  const git = (...args) => execFileSync("git", ["-C", path, ...args], { stdio: "ignore" });
  git("init", "-b", "main");
  git("config", "user.name", "Fixture");
  git("config", "user.email", "fixture@example.invalid");
  writeFileSync(join(path, "README.md"), "hello from " + name + "\n");
  git("add", "README.md");
  git("commit", "-m", "Fixture");
  model(path);
  return path;
};
const alpha = repository("alpha");
const beta = repository("beta");
const gamma = repository("gamma");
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
  invoke(["open", beta, "--json"]);
  invoke(["open", gamma, "--json"]);
  const address = new URL(JSON.parse(invoke(["open", alpha, "--json"])).project.url);
  const gone = join(scratch, "ghost");
  writeFileSync(gone, "a file where the project's folder was");
  const checkout = { path: gone, head: "unversioned", kind: "main_folder", owner: "persons" };
  mkdirSync(join(home, "chats/projects"), { recursive: true });
  writeFileSync(
    join(home, "chats/projects/ghost.json"),
    JSON.stringify({
      project: { key: gone, name: "ghost", folder: gone, kind: "folder", checkouts: [checkout] },
      chats: [{ session: ["thread", { conversation: "01M9P0305GD9RP34Y3C4KZGHST" }], title: "Old ghost chat", state: "done", last_model: "replay", place: { project: gone, name: "ghost", kind: "folder", checkout }, filing: "kept" }],
    }),
  );
  address.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  const folder = (name) => page.locator(".ch-list section").filter({ has: page.locator("h2 strong", { hasText: new RegExp("^" + name + "$") }) });
  for (const name of ["Without a workspace", "alpha", "beta", "gamma"]) await folder(name).waitFor({ timeout: 20000 });
  check("the list shows General (Without a workspace, as board G names it) and every opened project", true);

  await page.locator("[data-chat-new]").click();
  const say = page.locator("#ch-say");
  await say.fill(general);
  await say.press("Enter");
  await page.locator(".ch-thread").getByText(generalAnswer).waitFor({ timeout: 60000 });
  check("a general question from New chat is answered in the same window", new URL(page.url()).origin === address.origin);
  await folder("Without a workspace").locator(".ch-row[data-chat]").filter({ hasText: general }).waitFor({ timeout: 20000 });
  check("the answered chat is listed under General", true);
  if (screenshots) await page.screenshot({ path: join(screenshots, "window-general-1440.png") });

  await page.getByRole("button", { name: "New chat in beta", exact: true }).click();
  await say.fill(asked);
  await say.press("Enter");
  await page.locator(".ch-thread").getByText(askedAnswer).waitFor({ timeout: 60000 });
  check("a chat of a second project is answered in the same window", new URL(page.url()).origin === address.origin);
  await folder("beta").locator(".ch-row[data-chat]").filter({ hasText: asked }).waitFor({ timeout: 20000 });
  assert.match(await page.locator(".ch-title .ch-workspace").innerText(), /beta/);
  await say.fill(followUp);
  await say.press("Enter");
  await page.locator(".ch-thread").getByText(followAnswer).waitFor({ timeout: 60000 });
  check("a follow-up sent from this window goes to beta's core and is answered here", true);
  if (screenshots) await page.screenshot({ path: join(screenshots, "window-beta-1440.png") });

  await folder("Without a workspace").locator(".ch-row[data-chat]").filter({ hasText: general }).click();
  await page.locator(".ch-thread").getByText(generalAnswer).waitFor({ timeout: 20000 });
  check("picking the General chat again shows its thread from General's core", true);
  check("the pressed row keeps focus as its chat opens", await folder("Without a workspace").locator(".ch-row[data-chat]").filter({ hasText: general }).evaluate((row) => document.activeElement === row));
  check("Home, Share and Search come before the thread in the tab order", await page.evaluate(() => !!(document.querySelector(".hs-appbar").compareDocumentPosition(document.querySelector(".ch-main")) & Node.DOCUMENT_POSITION_FOLLOWING)));

  const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, colorScheme: "dark", reducedMotion: "reduce", isMobile: true, hasTouch: true });
  await phone.goto(address.href);
  await phone.locator('.hs-tray [data-dock="view:threads"]').click();
  await phone.locator(".ch-row[data-chat]").filter({ hasText: asked }).click();
  await phone.locator(".ch-thread").getByText(followAnswer).waitFor({ timeout: 20000 });
  check("on a phone a chat of another project opens with its answers", true);
  if (screenshots) await phone.screenshot({ path: join(screenshots, "window-beta-390.png") });
  const journal = (folder) => existsSync(join(folder, ".teaide/chat/journal.jsonl")) ? readFileSync(join(folder, ".teaide/chat/journal.jsonl"), "utf8") : "";
  check(
    "each answer is kept by the core of its chat's project, not by the window's",
    journal(join(home, "launcher")).includes(generalAnswer) && journal(beta).includes(followAnswer) && !journal(alpha).includes(generalAnswer) && !journal(alpha).includes(followAnswer),
  );
  const focusOn = (where, words) => where.waitForFunction((said) => document.activeElement?.matches(".ch-row") && document.activeElement.textContent.includes(said), words, { timeout: 5000 });
  const remove = async (where, trash, question, shot) => {
    await trash.focus();
    await where.keyboard.press("Enter");
    const strip = where.getByRole("group", { name: question, exact: true });
    await strip.waitFor({ timeout: 10000 });
    await where.locator("#ch-keep:focus").waitFor({ timeout: 5000 });
    if (screenshots) await where.screenshot({ path: join(screenshots, shot + ".png") });
    await where.keyboard.press("Escape");
    await strip.waitFor({ state: "detached", timeout: 5000 });
    await where.waitForFunction((name) => document.activeElement?.getAttribute("aria-label") === name, await trash.getAttribute("aria-label"), { timeout: 5000 });
    await where.keyboard.press("Enter");
    await strip.getByRole("button", { name: "Delete", exact: true }).click();
  };
  const rowsOf = (where, words) => where.locator(".ch-row[data-chat]").filter({ hasText: words });
  invoke(["close", beta]);
  await remove(phone, phone.locator("#ch-trash"), `Delete “${asked}”?`, "delete-open-390");
  await phone.locator(".ch-listed").waitFor({ timeout: 5000 });
  await focusOn(phone, "Old ghost chat");
  check("on a phone an open chat of a project that is closed is deleted from its header, and the next chat takes the focus", true);
  const kept = () => {
    const places = join(home, "chats/places.jsonl");
    return existsSync(places) ? readFileSync(places, "utf8").split("\n").filter((line) => line.includes('"deleted"')).length : 0;
  };
  for (let waited = 0; kept() < 1 && waited < 120; waited += 1) await phone.waitForTimeout(500);
  await page.locator(".ch-list-back").click();
  await rowsOf(page, asked).waitFor({ state: "detached", timeout: 20000 });
  check("it leaves the other window's list too", kept() === 1);
  await remove(page, page.getByRole("button", { name: "Delete " + general, exact: true }), `Delete “${general}”?`, "delete-ask-1440");
  await rowsOf(page, general).waitFor({ state: "detached", timeout: 5000 });
  await focusOn(page, "Old ghost chat");
  check("a row of All chats is deleted in place, and the chat beside it takes the focus", true);
  for (let waited = 0; kept() < 2 && waited < 40; waited += 1) await page.waitForTimeout(500);
  invoke(["open", beta, "--json"]);
  for (const where of [page, phone]) {
    await where.reload();
    await where.locator('[data-dock="view:threads"]:visible').first().click();
    await rowsOf(where, "Old ghost chat").waitFor({ timeout: 20000 });
    await where.waitForTimeout(3000);
  }
  check("deleted chats stay away after a reload and with their project open again", (await rowsOf(page, asked).count()) + (await rowsOf(page, general).count()) + (await rowsOf(phone, asked).count()) === 0);
  await page.getByRole("button", { name: "New chat in ghost", exact: true }).click();
  await say.fill("Hello there");
  await say.press("Enter");
  const failure = page.locator(".ch-thread [data-failed]");
  await failure.waitFor({ timeout: 60000 });
  check(
    "a project that cannot open says so in words, with the report behind Details",
    /^ghost didn’t open: /.test(await failure.locator(".ch-blocked-title").innerText()) && (await failure.locator("summary").innerText()) === "Details",
    await failure.innerText(),
  );
  if (screenshots) await page.screenshot({ path: join(screenshots, "window-unopened-1440.png") });
  const unfiled = folder("Without a workspace").locator(".ch-row[data-chat]");
  const asking = async (rows) => {
    await page.locator("[data-chat-new]").click();
    await say.fill(general);
    await say.press("Enter");
    await page.locator(".ch-thread").getByText(generalAnswer).waitFor({ timeout: 60000 });
    await unfiled.nth(rows - 1).waitFor({ timeout: 20000 });
  };
  await asking(1);
  const held = await unfiled.first().elementHandle();
  const holds = await held.getAttribute("data-chat");
  await asking(2);
  check(
    "a row under the finger stays its own chat when a newer one comes in above it",
    (await held.getAttribute("data-chat")) === holds && (await unfiled.first().getAttribute("data-chat")) !== holds,
  );
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
  if (page) console.log("thread: " + (await page.locator(".ch-main").innerText().catch(() => "")).slice(0, 1500));
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failed === 0 ? "chats-window: all passed" : `chats-window: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
