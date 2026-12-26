// A project nobody looks at, where nothing runs, stops its processes and starts again when someone comes: at the same
// address, so a page left open finds it. A project that is watched keeps running, and so does one where a chat still
// works, until its answer is written. The looks at a core come every 100 ms here, not every 30 s.
// Usage: node rest.mjs [build dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const core = join(build, "core/bin/main.exe");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-rest-")));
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
  TEAIDE_REST_LOOK_MS: "100",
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
const alive = (pid) => { try { process.kill(pid, 0); return true; } catch { return false; } };
const children = (pid) => { try { return execFileSync("pgrep", ["-P", String(pid)], { encoding: "utf8" }).trim().split("\n").filter(Boolean).map(Number); } catch { return []; } };
const pause = (ms) => new Promise((done) => setTimeout(done, ms));
const until = async (holds, ms) => { for (const end = Date.now() + ms; Date.now() < end; await pause(100)) if (await holds()) return true; return false; };
const projects = () => JSON.parse(teaide("ls", "--json")).projects;
const told = (id) => JSON.stringify(projects().find((project) => project.id === id));

let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok   " : "FAIL "} ${name}${ok ? "" : ` — ${detail}`}`);
};

let browser;
try {
  const [watched, left] = ["watched", "left"].map((name) => JSON.parse(teaide("open", folder(name), "--json")).project);
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  const seen = await context.newPage();
  await seen.goto(watched.url);
  await seen.locator('.hs-dock [data-dock="view:threads"]').waitFor({ timeout: 30000 });
  const helpers = children(left.pid);
  check("a project nobody opened stops, its helpers with it", await until(() => !alive(left.pid) && helpers.every((pid) => !alive(pid)), 20000), told(left.id));
  check("the one with a page open keeps running", alive(watched.pid));

  const page = await context.newPage();
  await page.goto(left.url);
  await page.locator('.hs-dock [data-dock="view:threads"]').click({ timeout: 30000 });
  check("its address opens it again", true);
  const again = JSON.parse(teaide("open", join(scratch, "left"), "--json")).project;
  check("at the same address, in a new process", again.url === left.url && again.pid !== left.pid && alive(again.pid), JSON.stringify({ left, again }));

  await page.getByRole("button", { name: "New chat in left", exact: true }).click();
  const say = page.locator("#ch-say");
  await say.fill("slow words");
  await say.press("Enter");
  await page.locator(".ch-thread").getByText("slow words", { exact: true }).first().waitFor({ timeout: 20000 });
  await pause(1500);
  await page.goto("about:blank");
  await pause(6000);
  check("a chat that still works keeps its project running with every page closed", alive(again.pid), told(left.id));
  writeFileSync(slow, "");
  const journal = () => readFileSync(join(scratch, "left/.teaide/log/events.jsonl"), "utf8");
  check("its answer is written", await until(() => journal().includes("The slow answer."), 20000));
  check("and then the project stops", await until(() => !alive(again.pid), 20000), told(left.id));

  check("someone can come back within a second", await until(() => page.goto(left.url).then(() => true, () => false), 1000), "its address is not held");
  await page.locator('.hs-dock [data-dock="view:threads"]').click({ timeout: 30000 });
  await page.locator(".ch-group", { hasText: "slow words" }).first().waitFor({ timeout: 20000 });
  check("the chat is there when the project comes back", true);

  const opened = JSON.parse(teaide("open", join(scratch, "left"), "--json")).project;
  const called = (integration, tool, args) =>
    page.evaluate(
      ([token, integration, tool, args]) =>
        new Promise((done, failed) => {
          const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
          socket.onopen = () => socket.send(JSON.stringify({ kind: "tool.call", payload: { call: "rest-1", integration, tool, arguments: args } }));
          socket.onerror = () => failed(new Error("no socket"));
          socket.onmessage = ({ data }) => {
            const { reply } = JSON.parse(data);
            if (reply?.payload?.call !== "rest-1") return;
            socket.close();
            if (reply.kind === "tool.answered") done(reply.payload); else failed(new Error(JSON.stringify(reply)));
          };
        }),
      [left.token, integration, tool, args],
    );
  const terminal = (await called("terminal", "pty_open", { command: "sleep 600" })).result;
  const shell = (await called("terminal", "pty_open", {})).result;
  await seen.waitForTimeout(500);
  await page.goto("about:blank");
  await pause(5000);
  check("a program running in a terminal keeps its project running", alive(opened.pid), JSON.stringify({ terminal, shell }));
  await page.goto(left.url);
  await called("terminal", "pty_close", { id: terminal.id });
  const { schedule } = (await called("agents", "schedule_goal", { text: "look at the build", every_minutes: 600 })).result;
  await page.goto("about:blank");
  await pause(5000);
  check("so does a goal that starts again later", alive(opened.pid), JSON.stringify(schedule));
  await page.goto(left.url);
  await called("agents", "delete_schedule", { schedule });
  await seen.goto("about:blank");
  await page.goto("about:blank");
  check("with every page closed both stop, a terminal at its prompt or not", await until(() => !alive(opened.pid) && !alive(watched.pid), 20000), JSON.stringify(projects()));
  teaide("daemon", "stop");
  const daemonless = JSON.parse(teaide("open", join(scratch, "left"), "--json")).project;
  check("and a new daemon opens one as before", alive(daemonless.pid));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
  console.log("scratch:", scratch);
} finally {
  await browser?.close();
  try { teaide("daemon", "stop"); } catch (error) { console.log("left running:", error.message); }
}
console.log(failed === 0 ? "rest: all passed" : `rest: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
