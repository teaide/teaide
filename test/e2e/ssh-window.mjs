// A project on a host over SSH is the host's: its chat is answered by the Claude Code on the host, in the host's
// folder, and kept in the host's journal; this machine's Claude Code is never started. The host is a second home
// folder behind a stand-in for ssh (fixtures/fake-ssh.mjs), with its own claude on its login shell's PATH.
// Once nobody looks at it the host's project rests; a page left open here while the connection was lost finds it again.
// Usage: node ssh-window.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const here = dirname(fileURLToPath(import.meta.url));
const build = resolve(process.argv[2] ?? join(here, "../../_build/default"));
const shots = process.argv[3];
const core = join(build, "core/bin/main.exe");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-ssh-window-")));
const written = (path, text, mode) => {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, text, { mode });
};
const place = (name) => {
  const home = join(scratch, name);
  const asked = join(home, "claude-asked");
  const works = [{ work: "new", words: "who answers here", brief: "who answers here (brief)", files: {}, done: `Claude of ${name}.` }];
  written(join(home, "bin", "claude"), `#!/bin/sh\n[ "$1" = auth ] && exec echo '{"loggedIn":true,"email":"${name}@example.invalid"}'\necho "$(pwd) $*" >> '${asked}'\nFAKE_WORK='${JSON.stringify(works)}' exec '${process.execPath}' '${join(here, "fake-claude-work.mjs")}' "$@"\n`, 0o755);
  for (let n = 10; n < 30; n += 1) mkdirSync(join(home, `folder-${n}`), { recursive: true });
  written(join(home, ".profile"), `export PATH="${home}/bin:$PATH"\n`);
  const project = join(home, "api");
  written(join(project, "README.md"), `${name}\n`);
  written(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "claude", model: "claude-opus-5-5" }));
  const git = (...args) => execFileSync("git", ["-C", project, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", ...args], { stdio: "ignore" });
  git("init", "-b", "main");
  git("add", "README.md");
  git("commit", "-m", "Fixture");
  return { home, project, asked };
};
const mac = place("mac");
const host = place("host");
written(join(mac.home, ".ssh", "config"), "Host devbox\n  HostName devbox.lan\n  User dev\n");
const ssh = join(scratch, "ssh");
written(
  ssh,
  `#!/bin/sh\nfor given in "$@"; do [ "$given" = "-G" ] && exec /usr/bin/ssh "$@"; done\nunset TEAIDE_HOME TEAIDE_PROJECTS\nexport HOME='${host.home}' SHELL=/bin/sh TEAIDE_CONFIG='${host.home}/.config/teaide' XDG_CONFIG_HOME='${host.home}/.config' TEAIDE_PROJECT_SEARCH_ROOTS='${host.home}' PATH='${dirname(process.execPath)}:/usr/bin:/bin:/usr/sbin:/sbin'\nexec '${process.execPath}' '${join(here, "fixtures/fake-ssh.mjs")}' "$@"\n`,
  0o755,
);
const lost = join(scratch, "connection-lost");
const env = {
  ...process.env,
  HOME: mac.home,
  PATH: join(mac.home, "bin") + ":" + process.env.PATH,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: mac.home,
  TEAIDE_SSH: ssh,
  TEAIDE_FAKE_SSH_DOWN: lost,
  TEAIDE_REST_LOOK_MS: "100",
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "memory",
};
const teaide = (...args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 90000 });

let browser;
try {
  const local = JSON.parse(teaide("open", mac.project, "--json")).project.url;
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  const window = await context.newPage();
  await window.goto(local);
  const ask = window.locator("#hs-ask-top");
  await ask.fill("connect ssh", { timeout: 40000 });
  await ask.press("Enter");
  await window.locator(".cs-row", { hasText: "devbox" }).dblclick({ timeout: 15000 });
  const sheet = window.getByRole("dialog", { name: "Connected to devbox", exact: true });
  await sheet.waitFor({ timeout: 60000 });
  await sheet.getByText("signed in as host@example.invalid", { exact: true }).waitFor({ timeout: 15000 });
  const claudeRow = await sheet.locator(".cs-row", { hasText: "Claude Code on devbox" }).boundingBox();
  const footer = await sheet.locator(".cs-foot").boundingBox();
  assert.ok(claudeRow.height >= 40 && claudeRow.y + claudeRow.height <= footer.y, "Whose Claude it is stays in sight above many folders.");
  assert.ok(await sheet.getByText("signed in as host@example.invalid").evaluate((node) => { const at = node.getBoundingClientRect(); return node.contains(document.elementFromPoint(at.x + 4, at.y + at.height / 2)); }), "Nothing cuts it off.");
  await sheet.locator(".cs-row", { hasText: "api" }).click();
  if (shots) await window.screenshot({ path: join(shots, "ssh-connected-1440.png") });
  await window.setViewportSize({ width: 390, height: 844 });
  if (shots) await window.screenshot({ path: join(shots, "ssh-connected-390.png") });
  await window.setViewportSize({ width: 1440, height: 900 });
  const askedHere = () => (existsSync(mac.asked) ? readFileSync(mac.asked, "utf8") : "");
  const before = askedHere();
  assert.doesNotMatch(before, /\/mac\/api /, "This machine's window asked its own Claude Code for its models at most.");
  const opens = context.waitForEvent("page", { timeout: 60000 });
  await sheet.getByRole("button", { name: "Open in a new window", exact: true }).click();
  const starting = window.getByRole("dialog", { name: "Opening api on devbox", exact: true });
  await starting.waitFor({ timeout: 1000 });
  if (shots) await window.screenshot({ path: join(shots, "ssh-opening-1440.png") });
  const page = await opens;
  await starting.waitFor({ state: "detached" });
  await sheet.waitFor({ state: "detached" });
  console.log("ok    connecting shows the host's folders and whose Claude is there, and a folder opens in a window of its own");
  await page.locator('.hs-dock [data-dock="view:threads"]').click({ timeout: 40000 });
  await page.getByRole("button", { name: "New chat in api", exact: true }).click();
  const say = page.locator("#ch-say");
  await say.fill("who answers here");
  await say.press("Enter");
  await page.locator(".ch-thread").getByText("Claude of host.", { exact: true }).waitFor({ timeout: 40000 });
  await page.locator('.hs-appbar [data-host="devbox"]').waitFor();
  assert.match(await page.locator("#ms-chat").innerText(), / on devbox/);
  assert.equal(await window.locator("[data-host]").count(), 0, "This machine's window names no host.");
  if (shots) await page.screenshot({ path: join(shots, "ssh-window-1440.png") });
  assert.ok(existsSync(host.asked), "The host's Claude Code was started.");
  assert.equal(askedHere(), before, "This machine's Claude Code was not started for the host's window.");
  assert.match(readFileSync(join(host.project, ".teaide/log/events.jsonl"), "utf8"), /who answers here/);
  assert.doesNotMatch(readFileSync(join(mac.project, ".teaide/log/events.jsonl"), "utf8"), /who answers here/);
  await page.locator(".ch-group", { hasText: "Without a workspace" }).getByRole("button").first().click();
  await say.fill("who answers here");
  await say.press("Enter");
  await page.waitForTimeout(500);
  await page.locator(".ch-thread").getByText("Claude of host.", { exact: true }).waitFor({ timeout: 40000 });
  assert.equal(askedHere(), before, "Nor for a chat without a workspace.");
  console.log("ok    a chat in the host's project is answered by the host's Claude Code and kept on the host");

  const cores = () => { try { return execFileSync("pgrep", ["-f", `core --shell .* ${host.project}$`], { encoding: "utf8" }).trim().split("\n").map(Number); } catch { return []; } };
  const until = async (holds, ms) => { for (const end = Date.now() + ms; Date.now() < end; await new Promise((next) => setTimeout(next, 100))) if (holds()) return true; return false; };
  assert.equal(cores().length, 1, "The host runs the project while its window is open.");
  writeFileSync(lost, "");
  execFileSync("pkill", ["-P", String(JSON.parse(teaide("daemon", "status")).pid), "-f", "fake-ssh.mjs -M"]);
  assert.ok(await until(() => cores().length === 0, 20000), "With the connection lost and nothing running, the host's project rests.");
  rmSync(lost);
  assert.ok(await until(() => cores().length === 1, 60000), "The page left open brings it back when the connection returns.");
  await page.locator(".ch-thread").getByText("Claude of host.", { exact: true }).waitFor({ timeout: 20000 });
  await say.fill("who answers here");
  for (let sent = 0; sent < 40 && (await say.inputValue()) !== ""; sent += 1) {
    await say.press("Enter");
    await page.waitForTimeout(500);
  }
  await page.locator(".ch-thread").getByText("Claude of host.", { exact: true }).nth(1).waitFor({ timeout: 40000 });
  console.log("ok    the host's project rests when the connection is lost, and the page left open goes on when it returns");
} catch (error) {
  if (browser) console.log(await browser.contexts()[0]?.pages().at(-1)?.locator(".ch-thread details").allTextContents().catch(() => []));
  if (browser) await browser.contexts()[0]?.pages().at(-1)?.screenshot({ path: join(scratch, "failed.png") }).catch(() => {});
  console.log("scratch:", scratch);
  throw error;
} finally {
  await browser?.close();
  try { teaide("disconnect", "devbox"); } catch (left) { console.log("left running:", left.message); }
  try { teaide("daemon", "stop"); } catch (left) { console.log("left running:", left.message); }
  try { execFileSync(join(host.home, ".teaide/current/bin/teaide"), ["daemon", "stop"], { env: { ...process.env, HOME: host.home, TEAIDE_HOME: join(host.home, ".teaide") }, timeout: 30000 }); } catch (left) { console.log("left running:", left.message); }
}
