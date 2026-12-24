// A TeaIDE of another build never keeps running beside a new one. An "old" TeaIDE (the same program with other bytes
// in its shell, so another build) runs its daemon and a core on a project in a scratch home. Then the new TeaIDE opens
// a project in the same home: it stops the old daemon and its core, and their teaide-mcp children end with them; its
// own daemon answers with its own build, Home renders, and the old project opens again on a new core.
// Usage: node daemon-upgrade.mjs [build dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { appendFileSync, chmodSync, copyFileSync, cpSync, mkdtempSync, mkdirSync, realpathSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-upgrade-")));
const core = join(build, "core/bin/main.exe");
const old = join(scratch, "old");
mkdirSync(join(old, "bin"), { recursive: true });
copyFileSync(core, join(old, "bin", "teaide"));
copyFileSync(join(build, "../install/default/bin/teaide-mcp"), join(old, "bin", "teaide-mcp"));
cpSync(join(build, "shell/www"), join(old, "www"), { recursive: true, dereference: true });
chmodSync(join(old, "www", "index.html"), 0o644);
appendFileSync(join(old, "www", "index.html"), "\n<!-- an older build -->\n");
symlinkSync(join(build, "packs"), join(old, "packs"));
const env = {
  ...process.env,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const run = (program, args) => execFileSync(program, args, { env, encoding: "utf8", timeout: 60000 });
const folder = (name) => {
  const path = join(scratch, name);
  mkdirSync(path, { recursive: true });
  execFileSync("git", ["-C", path, "init", "-q", "-b", "main"]);
  writeFileSync(join(path, "README.md"), name + "\n");
  return path;
};
const alive = (pid) => { try { process.kill(pid, 0); return true; } catch { return false; } };
const pids = (pattern) => { try { return execFileSync("pgrep", ["-f", pattern], { encoding: "utf8" }).trim().split("\n").filter(Boolean).map(Number); } catch { return []; } };
const ours = (pid) => { try { return execFileSync("ps", ["eww", "-o", "command=", "-p", String(pid)], { encoding: "utf8" }).includes(env.TEAIDE_HOME); } catch { return false; } };

let failed = 0;
let browser;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
try {
  const first = folder("first");
  const opened = JSON.parse(run(join(old, "bin", "teaide"), ["open", first, "--json"]));
  const oldDaemon = pids(join(old, "bin", "teaide") + " daemon run");
  const oldCore = opened.project.pid;
  await new Promise((done) => setTimeout(done, 3000));
  const oldMcp = (() => { try { return execFileSync("pgrep", ["-P", String(oldCore)], { encoding: "utf8" }).trim().split("\n").filter(Boolean).map(Number); } catch { return []; } })();
  check("the old TeaIDE runs its daemon, a core and its teaide-mcp children", oldDaemon.length === 1 && alive(oldCore) && oldMcp.length > 0, JSON.stringify({ oldDaemon, oldCore, oldMcp }));

  const second = folder("second");
  const fresh = JSON.parse(run(core, ["open", second, "--json"]));
  check("the old daemon is gone", oldDaemon.every((pid) => !alive(pid)), JSON.stringify(oldDaemon));
  check("its core is gone", !alive(oldCore));
  await new Promise((done) => setTimeout(done, 2000));
  check("and the core's teaide-mcp children ended with it", oldMcp.every((pid) => !alive(pid)), JSON.stringify(oldMcp.filter(alive)));
  check("the daemon now is the new one", pids(join(old, "bin", "teaide")).length === 0 && pids(core + " daemon run").filter(ours).length === 1);

  const again = JSON.parse(run(core, ["open", first, "--json"]));
  check("the old project opens again, on a new core", again.project.pid !== oldCore && alive(again.project.pid), JSON.stringify(again.project));

  const address = new URL(fresh.project.url);
  address.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').waitFor({ timeout: 30000 });
  check("Home renders", true);
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
} finally {
  if (browser) await browser.close();
  try { run(core, ["daemon", "stop"]); } catch {}
  for (const pid of pids(join(old, "bin", "teaide"))) try { process.kill(pid, "SIGKILL"); } catch {}
}
console.log(failed === 0 ? "daemon-upgrade: all passed" : `daemon-upgrade: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
