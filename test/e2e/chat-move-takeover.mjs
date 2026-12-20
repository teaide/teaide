// A project already open in another TeaIDE of the same person never blocks a chat. An "old" core serves sqlgg from
// another TeaIDE home, and this TeaIDE's own core on sqlgg only attaches to it. New chat says "Open the sqlgg
// project": the chat moves, this TeaIDE stops the other core and takes sqlgg over, and sqlgg's own core answers the
// message once. Nothing says "Not answered". Replay only, scratch homes and a scratch clone.
// Usage: node chat-move-takeover.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync, spawn } from "node:child_process";
import { existsSync, mkdtempSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";
import { program } from "./fake-models.mjs";

const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-move-takeover-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "state");
const work = join(scratch, "Work");
const env = {
  ...process.env,
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_PROJECTS: work,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
const repository = (path) => {
  mkdirSync(path, { recursive: true });
  const git = (...args) => execFileSync("git", ["-C", path, ...args], { stdio: "ignore" });
  git("init", "-b", "main");
  git("config", "user.name", "Fixture");
  git("config", "user.email", "fixture@example.invalid");
  writeFileSync(join(path, "README.md"), "sqlgg: a SQL code generator\n");
  git("add", "README.md");
  git("commit", "-m", "Fixture");
  mkdirSync(join(path, ".teaide"), { recursive: true });
  return path;
};

const alpha = repository(join(scratch, "alpha"));
const sqlgg = repository(join(work, "sqlgg"));
const open = "Open the sqlgg project";
const opened = "The chat is in sqlgg now.";
const script = join(scratch, "replay.json");
writeFileSync(script, JSON.stringify({
  questions: [
    { question: open, turns: [{ reply: program({ elm: 'Node.moveChat { project = "sqlgg" }', imports: ["Node"] }) }, { reply: opened }, { reply: opened }] },
  ],
}));
writeFileSync(join(alpha, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script }));

let browser;
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
const lines = (path) => (existsSync(path) ? readFileSync(path, "utf8").trim().split("\n").filter(Boolean).map((line) => JSON.parse(line)) : []);
const oldHome = join(scratch, "old-state");
const old = spawn(core, ["core", sqlgg], { env: { ...env, TEAIDE_HOME: oldHome, TEAIDE_CONFIG: join(scratch, "old-config") }, stdio: ["ignore", "pipe", "ignore"] });
try {
  await new Promise((done, fail) => {
    let seen = "";
    old.stdout.on("data", (chunk) => { seen += chunk; if (seen.includes("TeaIDE: http")) done(); });
    old.on("exit", () => fail(new Error("the old core ended before it served")));
    setTimeout(() => fail(new Error("the old core did not serve")), 30000);
  });
  invoke(["open", sqlgg, "--json"]);
  const address = new URL(JSON.parse(invoke(["open", alpha, "--json"])).project.url);
  address.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  const say = page.locator("#ch-say");
  const thread = page.locator(".ch-thread");
  const header = page.locator(".ch-title .ch-workspace");

  await page.locator("[data-chat-new]").click();
  await say.fill(open);
  await say.press("Enter");
  await thread.locator(".ch-act").filter({ hasText: /^Moved to sqlgg/ }).first().waitFor({ state: "attached", timeout: 30000 });
  await header.filter({ hasText: /^sqlgg/ }).waitFor({ timeout: 30000 });
  await thread.getByText(opened, { exact: true }).first().waitFor({ timeout: 30000 });
  if (screenshots) await page.screenshot({ path: join(screenshots, "move-takeover-opened-1440.png") });

  await page.waitForTimeout(3000);
  const shown = await thread.innerText();
  check("the words stay first, above the move, and are answered once", shown.indexOf(open) >= 0 && shown.indexOf(open) < shown.indexOf("Moved to sqlgg") && shown.split(opened).length === 2, shown);
  check("nothing says Not answered", !/Not answered|did not start this message|another TeaIDE/.test(shown), shown);
  let alive = true;
  try { process.kill(old.pid, 0); } catch { alive = false; }
  check("the other TeaIDE's core is gone", !alive);
  const lock = JSON.parse(readFileSync(join(sqlgg, ".teaide/core.lock"), "utf8"));
  check("sqlgg's core is now this TeaIDE's", lock.pid !== old.pid && lock.home === home, JSON.stringify(lock));
  const journal = lines(join(sqlgg, ".teaide/chat/journal.jsonl"));
  const kind = (event) => (Array.isArray(event.change) ? event.change[0] : null);
  const said = journal.filter((event) => kind(event) === "said" && event.change[1].text === open);
  const replies = journal.filter((event) => (kind(event) === "answered" || kind(event) === "unanswered") && said.some((one) => one.id === event.change[1].reply_to));
  check("the message is said once and answered once, not failed", said.length === 1 && replies.length === 1 && kind(replies[0]) === "answered", JSON.stringify(replies));
  if (screenshots) await page.screenshot({ path: join(screenshots, "move-takeover-1440.png") });
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
} finally {
  if (browser) await browser.close();
  try { old.kill("SIGKILL"); } catch {}
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failed === 0 ? "chat-move-takeover: all passed" : `chat-move-takeover: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
