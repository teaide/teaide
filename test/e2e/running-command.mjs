// The command an agent runs now, in its chat (board `long`): its last lines as it writes them, all of them on request,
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
  const log = card.getByRole("log");
  const ask = async (words) => { await page.locator("#ch-say").fill(words); await page.locator("#ch-say").press("Enter"); };
  await page.goto(opened.url);
  await page.locator('.hs-dock [data-dock="view:threads"]').click({ timeout: 30000 });
  await page.getByRole("button", { name: "New chat in shop", exact: true }).click({ timeout: 20000 });

  await ask("run: sh tests.sh");
  await log.waitFor({ timeout: 20000 });
  await card.getByRole("button", { name: "Show all output" }).waitFor({ timeout: 20000 });
  const lines = async () => (await log.innerText()).split("\n");
  const first = await lines();
  check("the card names the command and shows its last six lines, without colour codes", first.length === 6 && first.every((line) => /^ok test \d+$/.test(line)) && (await card.locator("code").innerText()) === "sh tests.sh", JSON.stringify(first));
  await pause(2500);
  const later = await lines();
  check("the lines go on while the command writes", Number(later.at(-1).split(" ").at(-1)) > Number(first.at(-1).split(" ").at(-1)), JSON.stringify(later));
  await shot("output");
  await card.getByRole("button", { name: "Show all output" }).click();
  check("all of them are there on request", (await lines())[0] === "ok test 1", JSON.stringify((await lines()).slice(0, 3)));
  await shot("all");
  await card.getByRole("button", { name: "Skip this command" }).click();
  const answer = page.locator(".ch-thread").getByText("I was told:");
  await answer.waitFor({ timeout: 10000 });
  const thread = await page.locator(".ch-thread").innerText();
  check("Skip ends the command and the turn goes on, told what happened", thread.includes("You skipped sh tests.sh after") && /I ended this command while it ran: `?sh tests\.sh/.test(thread), thread.slice(-600));
  check("one line tells of it, not a failed run beside it", !thread.includes("exit 143"), thread.slice(-600));
  await shot("skipped");

  await ask("run: sh quiet.sh");
  await card.getByText("No output yet, but it is working").waitFor({ timeout: 20000 });
  await shot("quiet");
  await card.getByText("No output, and it does nothing. It may be waiting for something").waitFor({ timeout: 45000 });
  const lasted = await card.innerText();
  check("a quiet command that does nothing for half a minute is said to do nothing", /3\d s/.test(lasted), lasted);
  await shot("stuck");
  const before = sleeping();
  await card.getByRole("button", { name: "Skip this command" }).click();
  await page.locator(".ch-thread").getByText("I was told:").nth(1).waitFor({ timeout: 10000 });
  check("Skip ends the command's helpers too", before === 2 && sleeping() === 0, `${before} before, ${sleeping()} after`);
} catch (problem) {
  check("the suite runs to its end", false, problem.stack);
} finally {
  await browser?.close();
  try { teaide("daemon", "stop"); } catch {}
}
process.exit(failed === 0 ? 0 : 1);
