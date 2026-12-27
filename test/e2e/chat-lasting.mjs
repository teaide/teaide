// The live line of a chat counts the seconds its step has run by the clock, not by its own ticks: a window that another
// one covers has its timers held by the system, and when it is seen again the seconds are the true ones.
// Usage: node chat-lasting.mjs [build dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const core = join(build, "core/bin/main.exe");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-lasting-")));
const bin = join(scratch, "bin");
mkdirSync(bin);
const works = [{ work: "new", words: "slow words", brief: "slow words (brief)", files: {}, done: "The slow answer." }];
const slow = join(scratch, "slow");
writeFileSync(join(bin, "claude"), `#!/bin/sh\n[ "$1" = auth ] && exec echo '{"loggedIn":true,"email":"rest@example.invalid"}'\nFAKE_WORK='${JSON.stringify(works)}' '${process.execPath}' '${resolve("fake-claude-work.mjs")}' "$@" | while IFS= read -r line; do case "$line" in *'"result"'*|*'The slow answer'*) while [ ! -e '${slow}' ]; do sleep 0.2; done;; esac; printf '%s\\n' "$line"; done\n`, { mode: 0o755 });
const env = {
  ...process.env,
  PATH: bin + ":" + process.env.PATH,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const teaide = (...args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 60000 });
const folder = (name) => {
  const path = join(scratch, name);
  mkdirSync(join(path, ".teaide"), { recursive: true });
  writeFileSync(join(path, "README.md"), name + "\n");
  writeFileSync(join(path, ".teaide", "model.json"), JSON.stringify({ provider: "claude", model: "claude-opus-5-5" }));
  const git = (...args) => execFileSync("git", ["-C", path, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", ...args], { stdio: "ignore" });
  git("init", "-b", "main");
  git("add", "README.md");
  git("commit", "-m", "Fixture");
  return path;
};
const pause = (ms) => new Promise((done) => setTimeout(done, ms));

let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok   " : "FAIL "} ${name}${ok ? "" : ` — ${detail}`}`);
};

let browser;
try {
  const [here, there] = ["here", "there"].map((name) => JSON.parse(teaide("open", folder(name), "--json")).project);
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.addInitScript(() => {
    const every = window.setInterval;
    window.setInterval = (work, ...rest) => every(() => { if (!window.covered) work(); }, ...rest);
  });
  await page.goto(here.url);
  await page.locator('.hs-dock [data-dock="view:threads"]').click({ timeout: 30000 });
  await page.getByRole("button", { name: "New chat in there", exact: true }).waitFor({ timeout: 20000 });
  await page.getByRole("button", { name: "New chat in there", exact: true }).click();
  await page.locator("#ch-say").fill("slow words");
  await page.locator("#ch-say").press("Enter");
  const lasted = page.locator(".ch-thread .ch-lasted");
  await lasted.waitFor({ timeout: 20000 });
  await pause(2000);
  const read = async () => Number((await lasted.innerText()).replace(/\D/g, ""));
  const lastsFor = async (ms) => {
    const first = await read(), began = Date.now();
    await pause(ms);
    return async () => { const last = await read(), passed = (Date.now() - began) / 1000; return [Math.abs(last - first - passed) <= 1.5, `${first} s, then ${last} s after ${passed} s`]; };
  };
  check("the seconds go on while the step does", ...(await (await lastsFor(3000))()));
  await page.evaluate(() => (window.covered = true));
  const seen = await lastsFor(8000);
  await page.evaluate(() => (window.covered = false));
  await pause(1300);
  check("and are the true ones after the window was covered", ...(await seen()));
} finally {
  writeFileSync(slow, "");
  await browser?.close();
  try { teaide("daemon", "stop"); } catch {}
}
process.exit(failed ? 1 : 0);
