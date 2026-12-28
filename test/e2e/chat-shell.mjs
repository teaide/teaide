// A chat's own Claude Code (fake-claude-work.mjs, no tokens) runs commands in the project itself: a read answers at once
// though a folder git ignores holds thousands of files; what a command changes is on disk, listed in Changes, and
// Discard all puts the files back; Stop kills a command that would not end, with its children, keeps what it wrote in Changes,
// and the chat's next message is answered. terminal__run_command asks only for a line that changes something, and Stop
// kills its command too. A language server that never answers holds no message back.
// Usage: node chat-shell.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const here = dirname(fileURLToPath(import.meta.url));
const build = resolve(process.argv[2] ?? join(here, "../../_build/default"));
const screenshots = process.argv[3];
const core = join(build, "core/bin/main.exe");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-chat-shell-")));
const env = {
  ...process.env,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(scratch, "Work"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "memory",
};
const project = join(scratch, "Work", "shop");
const git = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
mkdirSync(join(project, "lib"), { recursive: true });
mkdirSync(join(project, ".teaide"), { recursive: true });
git("init", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
writeFileSync(join(project, ".gitignore"), "trees/\n.teaide/\n");
writeFileSync(join(project, "README.md"), "Shop\n");
writeFileSync(join(project, "lib/prices.ml"), "let price = 1\n");
git("add", ".");
git("commit", "-m", "Fixture");
for (let tree = 0; tree < 100; tree++) {
  mkdirSync(join(project, "trees", String(tree)), { recursive: true });
  for (let file = 0; file < 200; file++) writeFileSync(join(project, "trees", String(tree), String(file)), "");
}
const marker = `sleep ${600000 + (process.pid % 100000)}`;
const works = [
  { words: "what does the readme say", files: {}, done: "It says:", shell: "head -c 4 README.md" },
  { words: "generate the prices", files: {}, done: "Generated.", shell: "echo 'let price = 2' > lib/prices.ml; echo 'let made = ()' > lib/made.ml" },
  { words: "watch it forever", files: {}, done: "Never said.", shell: `echo half > lib/half.ml; (${marker}; echo) & ${marker}` },
  { words: "wait in the terminal", files: {}, done: "Never said.", runs: marker },
  { words: "wait and write in the terminal", files: {}, done: "Never said.", runs: `echo asked > lib/asked.ml; ${marker}` },
].map((work) => ({ work: "new", brief: work.words + " (brief)", ...work }));
const claude = join(scratch, "bin", "claude");
mkdirSync(dirname(claude));
writeFileSync(claude, `#!/bin/sh\nFAKE_WORK='${JSON.stringify(works).replaceAll("'", "'\\''")}' exec node ${JSON.stringify(join(here, "fake-claude-work.mjs"))} "$@"\n`, { mode: 0o755 });
writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "command", command: claude }));
// A language server that never answers must not hold a message back
writeFileSync(join(scratch, "bin", "ocamllsp"), "#!/bin/sh\nexec cat > /dev/null\n", { mode: 0o755 });
env.PATH = join(scratch, "bin") + ":" + env.PATH;
const running = () => spawnSync("pgrep", ["-f", `^${marker}$`]).status === 0;
const until = async (what, holds) => {
  for (let tries = 0; tries < 100; tries++) {
    if (holds()) return;
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  assert.fail(what);
};

let browser;
try {
  const url = new URL(JSON.parse(execFileSync(core, ["open", project, "--json"], { env, encoding: "utf8", timeout: 30000 })).project.url);
  url.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
  page.setDefaultTimeout(30000);
  const shot = (name) => (screenshots ? page.screenshot({ path: join(screenshots, name), animations: "disabled" }) : undefined);
  await page.goto(url.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.getByRole("button", { name: "New chat in shop", exact: true }).click();
  const thread = page.locator(".ch-thread");
  const say = async (words) => {
    await page.locator("#ch-say").fill(words);
    await page.locator("#ch-say").press("Enter");
  };

  const asked = Date.now();
  await say(works[0].words);
  await thread.getByText("It says:", { exact: false }).waitFor().catch(async (error) => {
    await shot("chat-shell-failed-1440.png");
    throw new Error(error.message.split("\n")[0] + " — the chat says: " + (await page.locator(".ch-main").innerText()).slice(-400).replace(/\s+/g, " "));
  });
  assert.match(await thread.innerText(), /Shop/);
  assert.ok(Date.now() - asked < 9000, `the first message took ${Date.now() - asked} ms`);
  console.log(`A read was answered in ${Date.now() - asked} ms, beside 20000 ignored files.`);

  await say(works[1].words);
  const changed = thread.locator(".ch-changed");
  await changed.waitFor();
  assert.match(await changed.innerText(), /^Changed 2 files/);
  assert.equal(readFileSync(join(project, "lib/prices.ml"), "utf8"), "let price = 2\n");
  await changed.click();
  await page.locator('.ed-body[aria-label^="Diff of "]').waitFor();
  await shot("chat-shell-changes-1440.png");
  await page.getByRole("button", { name: "Discard all", exact: true }).click();
  await until("Discard did not put the files back", () => !existsSync(join(project, "lib/made.ml")) && readFileSync(join(project, "lib/prices.ml"), "utf8") === "let price = 1\n");
  console.log("What a command changed is on disk and in Changes, and Discard all puts the files back.");

  await say(works[2].words);
  await until("the command did not start", running);
  await thread.getByText("Running echo half", { exact: false }).first().waitFor();
  await shot("chat-shell-running-1440.png");
  const pressed = Date.now();
  await page.getByRole("button", { name: "Stop", exact: true }).first().click();
  await until("Stop left the command running", () => !running());
  console.log(`Stop killed the command and its children in ${Date.now() - pressed} ms.`);
  await thread.locator(".ch-live").waitFor({ state: "detached" });
  await shot("chat-shell-stopped-1440.png");
  assert.match(await changed.last().innerText({ timeout: 10000 }), /^Changed 1 file/);
  await say(works[0].words);
  await thread.getByText("It says:", { exact: false }).nth(1).waitFor();
  assert.equal(await thread.locator(".ch-live").count(), 0);
  console.log("After Stop the chat answers the next message.");

  for (const [words, step] of [[works[3].words, "runs unasked"], [works[4].words, "runs once allowed"]]) {
    await say(words);
    if (step === "runs once allowed") {
      await thread.locator(".ch-decision").getByRole("button", { name: "Run it", exact: true }).click();
    }
    await until(`the terminal's command did not start: ${words}`, running);
    await thread.locator(".ch-live strong").getByText("Running ", { exact: false }).waitFor();
    await page.getByRole("button", { name: "Stop", exact: true }).first().click();
    await until(`Stop left the terminal's command running: ${words}`, () => !running());
    await thread.locator(".ch-live").waitFor({ state: "detached" });
  }
  console.log("A terminal command that only reads runs unasked, one that writes asks, and Stop kills both.");

  await page.setViewportSize({ width: 1440, height: 420 });
  const scroller = page.locator(".ch-scroll");
  const left = () => scroller.evaluate((element) => Math.round(element.scrollHeight - element.scrollTop - element.clientHeight));
  const settles = async (what, holds) => {
    for (let tries = 0; tries < 50; tries++) {
      if (holds(await left())) return;
      await page.waitForTimeout(100);
    }
    await shot("chat-shell-scroll-failed.png");
    assert.fail(`${what}: ${await left()} px below`);
  };
  assert.ok(await scroller.evaluate((element) => element.scrollHeight > element.clientHeight + 300), "the chat is too short to scroll");
  const answers = thread.getByText("It says:", { exact: false });
  await settles("a chat follows what is said", (below) => below <= 1);
  await scroller.evaluate((element) => { element.scrollTop = 0; });
  await page.waitForTimeout(300);
  assert.ok((await left()) > 300, "a reader further up was moved");
  const before = await answers.count();
  await say(works[0].words);
  await settles("sending a message shows it", (below) => below <= 1);
  await answers.nth(before).waitFor();
  await settles("the answer stays in sight", (below) => below <= 1);
  await scroller.evaluate((element) => { element.scrollTop = 0; });
  const ways = [
    [1440, async () => { await page.keyboard.press("Meta+Escape"); await thread.waitFor({ state: "hidden" }); await page.locator('.hs-dock [data-dock="view:threads"]').click(); }],
    [390, async () => { await page.locator(".ch-main .ch-thread-back").first().click(); await thread.waitFor({ state: "hidden" }); }],
  ];
  for (const [width, leave] of ways) {
    await page.setViewportSize({ width, height: 420 });
    await leave();
    await page.locator(".ch-thread:visible, .ch-list:visible").first().waitFor();
    if (!(await thread.isVisible())) await page.locator(".ch-row").first().click();
    await answers.nth(before).waitFor();
    assert.ok(await scroller.evaluate((element) => element.scrollHeight > element.clientHeight + 300), `the chat at ${width} is too short to scroll`);
    await settles(`a chat opened again at ${width} shows its end`, (below) => below <= 1);
    await shot(`chat-shell-opened-again-${width}.png`);
    await scroller.evaluate((element) => { element.scrollTop = 0; });
    await page.waitForTimeout(100);
  }
  console.log("A chat opens at its end and follows the answer; a reader further up is left there.");
} finally {
  await browser?.close();
}
