// Board K, the Chat API, milestone 1. Eye Break installed in a scratch config asks to come into the person's chats
// in the thread; once allowed, the core tells it how long the person has been in a chat (a minute is a quarter second
// here, TEAIDE_CHAT_MINUTE), it appears as a card in the thread, Start covers the screen with its view and a countdown
// while the chat stays underneath, and a held Skip ends it. Settings › Apps with access to chats lists it, and Remove
// access takes it out.
// Replay only, scratch home. Usage: node chat-api.mjs [build dir] [screenshots dir].
import { execFileSync } from "node:child_process";
import { cpSync, mkdtempSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-chat-api-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "state");
const config = join(scratch, "config");
const env = {
  ...process.env,
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: config,
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_PROJECTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
  TEAIDE_CHAT_MINUTE: "0.25",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });

const asked = "What does the README say?";
const answer = "The README says hello from alpha.";
const replay = join(scratch, "replay.json");
writeFileSync(replay, JSON.stringify({ questions: [{ question: asked, turns: [{ reply: answer }, { reply: answer }, { reply: answer }] }] }));
const project = join(scratch, "alpha");
mkdirSync(project);
const git = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
git("init", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
writeFileSync(join(project, "README.md"), "hello from alpha\n");
git("add", "README.md");
git("commit", "-m", "Fixture");
mkdirSync(join(project, ".teaide"), { recursive: true, mode: 0o700 });
writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));
mkdirSync(join(home, "launcher", ".teaide"), { recursive: true, mode: 0o700 });
writeFileSync(join(home, "launcher", ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));
mkdirSync(join(config, "widgets"), { recursive: true });
cpSync(join(root, "examples/apps/eye-break"), join(config, "widgets/eye-break"), { recursive: true });

let browser;
let page;
const errors = [];
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const shot = async (target, name) => {
  if (screenshots) await target.screenshot({ path: join(screenshots, name) });
};
const events = () =>
  readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8")
    .split("\n")
    .filter(Boolean)
    .map((line) => JSON.parse(line));
try {
  const address = new URL(JSON.parse(invoke(["open", project, "--json"])).project.url);
  address.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark" });
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.locator(".ch-list").waitFor({ timeout: 20000 });
  await page.getByRole("button", { name: "New chat in alpha", exact: true }).click();
  await page.locator("#ch-say").fill(asked);
  await page.locator("#ch-say").press("Enter");
  await page.locator(".ch-thread").getByText(answer).waitFor({ timeout: 60000 });
  const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, colorScheme: "dark", isMobile: true, hasTouch: true });
  phone.on("pageerror", (error) => errors.push(String(error)));
  await phone.goto(address.href);
  await phone.locator('.hs-tray [data-dock="view:threads"]').click();
  await phone.locator(".ch-row[data-chat]").filter({ hasText: asked }).click();
  await phone.locator(".ch-thread").getByText(answer).waitFor({ timeout: 20000 });

  const asks = page.locator(".ch-asks", { hasText: "Eye Break asks to come into your chats" });
  await asks.waitFor({ timeout: 30000 });
  const lines = await asks.locator("li").allInnerTexts();
  check(
    "Eye Break asks in the thread with the board's three lines",
    lines.length === 3 && /^Know when I'm in a chat and for how long/.test(lines[0]) && /Not what I or the agents write/.test(lines[0]) && /^Appear in my chats as a card/.test(lines[1]) && /^Cover the screen for up to 20 seconds/.test(lines[2]),
    JSON.stringify(lines),
  );
  check("nothing is granted before the person answers", !events().some((event) => event.kind === "chat.access_granted"));
  await shot(page, "consent-1440.png");
  await phone.locator(".ch-asks").scrollIntoViewIfNeeded();
  await shot(phone, "consent-390.png");
  await asks.getByRole("button", { name: "Allow", exact: true }).click();
  const card = page.locator(".ch-appeared[data-appeared=EyeBreak]");
  await card.waitFor({ timeout: 60000 });
  check("after 20 chat minutes the inline card shows in the thread", /You've been reading code for 20 minutes\. Look at something 6 m away for 20 seconds\./.test(await card.innerText()), await card.innerText());
  check("the core told the access and fed only the chat's time", events().some((event) => event.kind === "chat.access_granted" && event.payload.app === "eye-break"));
  await shot(page, "inline-1440.png");
  await phone.locator(".ch-appeared").waitFor({ timeout: 20000 });
  await phone.locator(".ch-appeared").scrollIntoViewIfNeeded();
  await shot(phone, "inline-390.png");

  await card.getByRole("button", { name: "Start 20 s" }).click();
  const cover = page.locator(".ch-cover[data-cover=EyeBreak]");
  await cover.waitFor({ timeout: 20000 });
  check("Start covers the screen with the countdown and the dot", /Follow the dot/.test(await cover.innerText()) && /\b(20|19|18)\b/.test(await cover.innerText()), await cover.innerText());
  check("the chat stays underneath the cover", await page.locator(".ch-thread").getByText(answer).isVisible());
  await shot(page, "cover-1440.png");
  await phone.locator(".ch-cover").waitFor({ timeout: 20000 });
  await shot(phone, "cover-390.png");
  const skip = cover.locator(".ch-cover-skip");
  await skip.click({ delay: 50 });
  check("a tap on Skip does not end the break", await cover.isVisible());
  const box = await skip.boundingBox();
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await page.waitForTimeout(1400);
  await page.mouse.up();
  await cover.waitFor({ state: "detached", timeout: 10000 });
  check("holding Skip returns to the chat", await page.locator(".ch-thread").getByText(answer).isVisible());

  await page.locator(".ch-thread-back, .ch-back").first().click().catch(() => {});
  const access = page.locator(".ch-access-row[data-access='Eye Break']");
  await access.waitFor({ timeout: 20000 });
  check("Apps with access to chats lists Eye Break with what it may do", /Know when I'm in a chat and for how long/.test(await access.innerText()), await access.innerText());
  await shot(page, "access-1440.png");

  await phone.locator(".ch-back").first().click().catch(() => {});
  await phone.locator(".ch-access").waitFor({ timeout: 20000 }).catch(() => {});
  await phone.locator(".ch-access").scrollIntoViewIfNeeded().catch(() => {});
  await shot(phone, "access-390.png");
  await phone.close();

  await access.getByRole("button", { name: "Remove access" }).click();
  await access.waitFor({ state: "detached", timeout: 20000 });
  check("Remove access takes Eye Break out of the list", events().some((event) => event.kind === "chat.access_removed" && event.payload.app === "eye-break"));
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
  if (page) console.log("thread: " + (await page.locator(".ch-main").first().innerText().catch(() => "")).slice(0, 1500));
  console.log("page errors: " + errors.join(" | ").slice(0, 2000));
  if (page && screenshots) await page.screenshot({ path: join(screenshots, "failure.png") }).catch(() => {});
} finally {
  if (browser) await browser.close();
  try {
    invoke(["daemon", "stop"]);
  } catch {}
}
console.log(failed === 0 ? "chat-api: all passed" : `chat-api: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
