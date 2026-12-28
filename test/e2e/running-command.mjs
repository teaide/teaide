// The commands an agent runs now, in its chat (board G): all of them at once, their last lines, all of them on request,
// the honest state of a quiet one, and Skip, which ends that command and its helpers while the turn goes on.
// Usage: node running-command.mjs [build dir] [folder for screenshots].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const core = join(resolve(process.argv[2] ?? "../../_build/default"), "core/bin/main.exe");
const shots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-running-")));
const bin = join(scratch, "bin"), project = join(scratch, "shop");
mkdirSync(bin);
writeFileSync(join(bin, "claude"), `#!/bin/sh\n[ "$1" = auth ] && exec echo '{"loggedIn":true,"email":"rest@example.invalid"}'\nexec '${process.execPath}' '${resolve("fake-claude-command.mjs")}' "$@"\n`, { mode: 0o755 });
const env = { ...process.env, PATH: bin + ":" + process.env.PATH, TEAIDE_HOME: join(scratch, "state"), TEAIDE_CONFIG: join(scratch, "config"), XDG_CONFIG_HOME: join(scratch, "xdg"), TEAIDE_TRUST: "yes", TEAIDE_KEYCHAIN: "off" };
const teaide = (...args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 60000 });
mkdirSync(join(project, ".teaide"), { recursive: true });
writeFileSync(join(project, "README.md"), "shop\n");
writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "claude", model: "claude-opus-5-5" }));
writeFileSync(join(project, "tests.sh"), 'i=0; while [ $i -lt 400 ]; do i=$((i+1)); printf "\\033[32mok\\033[0m test %d\\n" $i; sleep 0.2; done\n');
writeFileSync(join(project, "other.sh"), "while :; do sleep 0.3; done\n");
writeFileSync(join(project, "quiet.sh"), "sleep 7071 & sleep 7071\n");
const git = (...args) => execFileSync("git", ["-C", project, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", ...args], { stdio: "ignore" });
git("init", "-b", "main");
git("add", "README.md");
git("commit", "-m", "Fixture");
const pause = (ms) => new Promise((done) => setTimeout(done, ms));
const sleeping = () => execFileSync("ps", ["-axww", "-o", "command"], { encoding: "utf8" }).split("\n").filter((line) => line.trim() === "sleep 7071").length;

let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok   " : "FAIL "} ${name}${ok ? "" : ` — ${detail}`}`);
};

let browser;
try {
  const opened = JSON.parse(teaide("open", project, "--json")).project;
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  const shot = async (name) => {
    if (!shots) return;
    for (const [width, height] of [[1440, 900], [390, 844]]) { await page.setViewportSize({ width, height }); await pause(400); await page.screenshot({ path: join(shots, `running-${name}-${width}.png`) }); }
    await page.setViewportSize({ width: 1440, height: 900 });
  };
  const card = page.getByRole("region", { name: "Running now" });
  const ask = async (words) => { await page.locator("#ch-say").fill(words); await page.locator("#ch-say").press("Enter"); };
  await page.goto(opened.url);
  await page.locator('.hs-dock [data-dock="view:threads"]').click({ timeout: 30000 });
  await page.getByRole("button", { name: "New chat in shop", exact: true }).click({ timeout: 20000 });

  const row = (words) => page.locator(".ch-thread .ch-act").filter({ hasText: words });
  const step = (words) => card.getByRole("region", { name: words, exact: true });
  await ask("run: sh tests.sh as: Running the cart tests\nrun: sh other.sh as: Checking what the merge changed");
  const tests = step("Running the cart tests"), other = step("Checking what the merge changed");
  await tests.getByRole("button", { name: "Show all output" }).waitFor({ timeout: 20000 });
  check("two commands at once are both there, each by the agent's own words", (await other.count()) === 1 && (await card.getByRole("button", { name: "Skip this command" }).count()) === 2, await card.innerText());
  const log = tests.getByRole("log");
  const lines = async () => (await log.innerText()).split("\n");
  const first = await lines();
  check("under the words are the command and its last three lines, without colour codes", first.length === 3 && first.every((line) => /^ok test \d+$/.test(line)) && (await tests.locator("code").innerText()) === "sh tests.sh", JSON.stringify(first));
  await pause(2500);
  const later = await lines();
  check("the lines go on while the command writes", Number(later.at(-1).split(" ").at(-1)) > Number(first.at(-1).split(" ").at(-1)), JSON.stringify(later));
  await shot("two");
  await tests.getByRole("button", { name: "Show all output" }).click();
  for (let left = 30; left > 0 && (await lines())[0] !== "ok test 1"; left -= 1) await pause(100);
  check("all of them are there on request", (await lines())[0] === "ok test 1", JSON.stringify((await lines()).slice(0, 3)));
  await shot("all");
  await tests.getByRole("button", { name: "Skip this command" }).click();
  check("the press is answered at once", await tests.getByText("Skipping…").waitFor({ timeout: 700 }).then(() => true, () => false) || (await tests.count()) === 0, await card.innerText());
  await tests.waitFor({ state: "detached", timeout: 10000 });
  check("Skip ends one command and leaves the other running", (await other.count()) === 1 && (await row("you skipped it").count()) === 1, await page.locator(".ch-thread").innerText());
  await shot("one-left");
  await other.getByRole("button", { name: "Skip this command" }).click();
  const answer = page.locator(".ch-thread").getByText("I was told:");
  await answer.waitFor({ timeout: 10000 });
  const told = await answer.innerText();
  check("the turn goes on, told of both", /I ended this command while it ran: `?sh tests\.sh/.test(told) && /I ended this command while it ran: `?sh other\.sh/.test(told), told);
  const fold = page.locator(".ch-thread .ch-steps > summary");
  check("the finished work is one closed line over the answer", /^Worked for \d+ s, 2 steps$/.test(await fold.innerText()), await page.locator(".ch-thread").innerText());
  await fold.click();
  check("a row for each tells who ended it, not a failed run beside it", (await row("you skipped it").count()) === 2 && (await row("exit 143").count()) === 0, await page.locator(".ch-thread").innerText());
  await shot("skipped");

  await ask("run: sh quiet.sh as: Waiting for nothing");
  const quiet = step("Waiting for nothing");
  await quiet.waitFor({ timeout: 20000 });
  await quiet.getByText(/^It stopped doing anything 3\d s ago\. It may be waiting/).waitFor({ timeout: 50000 });
  check("a quiet command that does nothing for half a minute is said to do nothing", true);
  await shot("stuck");
  const before = sleeping();
  await quiet.getByRole("button", { name: "Skip this command" }).click();
  await page.locator(".ch-thread").getByText("I was told:").nth(1).waitFor({ timeout: 10000 });
  check("Skip ends the command's helpers too", before === 2 && sleeping() === 0, `${before} before, ${sleeping()} after`);
} catch (problem) {
  check("the suite runs to its end", false, problem.stack);
} finally {
  await browser?.close();
  try { teaide("daemon", "stop"); } catch {}
}
process.exit(failed === 0 ? 0 : 1);
