import { chromium } from "playwright-core";
import { execFileSync, spawn, spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, mkdirSync, writeFileSync, symlinkSync, rmdirSync, chmodSync, copyFileSync, realpathSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { builtinOnly } from "./chrome.mjs";

// Remote over ssh: a second daemon plays the remote machine. With an sshd we can run as this user (OpenSSH's sshd on a
// loopback port, its own host key and authorized key), the daemon goes through the real ssh: ControlMaster, ProxyJump,
// known_hosts, port forwards. Without one, TEAIDE_SSH points at fixtures/fake-ssh.mjs, a local stdio transport with the
// same arguments, so the daemon's code path is the same. The run says which ran.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const teaide = join(build, "core/bin/main.exe");
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (probe, timeout = 30000, every = 300) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe().catch(() => null);
    if (value || Date.now() > deadline) return value;
    await sleep(every);
  }
};

const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-remote-")));
const localHome = join(scratch, "local");
const remoteHome = join(scratch, "remote");
const env = { ...process.env, TEAIDE_HOME: localHome };
delete env.TEAIDE_SSH;

// The transport: a user-mode sshd when possible.
const keys = join(scratch, "ssh");
mkdirSync(keys);
const sshdPort = 20000 + Math.floor(Math.random() * 20000);
let transport = "fixture";
let sshd = null;
const sshdArgs = () => ["-D", "-e", "-f", join(keys, "sshd_config")];
const startSshd = () => {
  const child = start("/usr/sbin/sshd", sshdArgs(), { stdio: ["ignore", "ignore", "pipe"] });
  return new Promise((resolve) => {
    let said = "";
    child.stderr.on("data", (chunk) => {
      said += chunk;
      if (/Server listening/.test(said)) resolve(child);
    });
    child.on("exit", () => resolve(null));
    setTimeout(() => resolve(null), 5000);
  });
};
if (existsSync("/usr/sbin/sshd") && process.env.TEAIDE_REMOTE_TRANSPORT !== "fixture") {
  execFileSync("ssh-keygen", ["-q", "-t", "ed25519", "-N", "", "-f", join(keys, "host_key")]);
  execFileSync("ssh-keygen", ["-q", "-t", "ed25519", "-N", "", "-f", join(keys, "user_key")]);
  copyFileSync(join(keys, "user_key.pub"), join(keys, "authorized_keys"));
  chmodSync(join(keys, "authorized_keys"), 0o600);
  writeFileSync(
    join(keys, "sshd_config"),
    [
      `Port ${sshdPort}`,
      "ListenAddress 127.0.0.1",
      `HostKey ${join(keys, "host_key")}`,
      `AuthorizedKeysFile ${join(keys, "authorized_keys")}`,
      "PasswordAuthentication no",
      "KbdInteractiveAuthentication no",
      "UsePAM no",
      "StrictModes no",
      `PidFile ${join(keys, "sshd.pid")}`,
      "AllowTcpForwarding yes",
      "AllowStreamLocalForwarding yes",
      "",
    ].join("\n"),
  );
  writeFileSync(
    join(keys, "config"),
    [
      "Host teaide-remote",
      "  HostName 127.0.0.1",
      `  Port ${sshdPort}`,
      `  IdentityFile ${join(keys, "user_key")}`,
      "  IdentitiesOnly yes",
      `  UserKnownHostsFile ${join(keys, "known_hosts")}`,
      "Host teaide-behind",
      "  HostName 127.0.0.1",
      `  Port ${sshdPort}`,
      `  IdentityFile ${join(keys, "user_key")}`,
      "  IdentitiesOnly yes",
      `  UserKnownHostsFile ${join(keys, "known_hosts")}`,
      "  ProxyJump teaide-remote",
      "",
    ].join("\n"),
  );
  sshd = await startSshd();
  const probe = sshd && spawnSync("ssh", ["-F", join(keys, "config"), "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", "-o", `UserKnownHostsFile=${join(keys, "probe_known_hosts")}`, "teaide-remote", "true"], { timeout: 10000 });
  if (probe && probe.status === 0) transport = "sshd";
  else if (sshd) sshd.kill("SIGTERM");
}
if (transport === "fixture") {
  writeFileSync(join(keys, "config"), "");
  env.TEAIDE_SSH = join(here, "fixtures/fake-ssh.mjs");
  chmodSync(env.TEAIDE_SSH, 0o755);
}
console.log(`transport: ${transport === "sshd" ? `real ssh to a user-mode sshd on 127.0.0.1:${sshdPort}` : "the local stdio fixture (fake-ssh.mjs); no sshd could run"}`);
const ssh = ["--ssh-config", join(keys, "config"), "--remote-home", remoteHome];

// The project on the "remote": a taxonomy clone with the recorded goal.
const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}
const project = join(scratch, "taxonomy");
execFileSync("git", ["clone", "-q", source, project]);
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\nnode_modules\n", { flag: "a" });
const modules = join(tmpdir(), "teaide-taxonomy-modules", "node_modules");
if (existsSync(join(modules, "typescript/package.json"))) symlinkSync(modules, join(project, "node_modules"));
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));

// A local project for the headless run.
const headless = join(scratch, "headless");
mkdirSync(join(headless, "app/api/posts"), { recursive: true });
copyFileSync(join(source, "app/api/posts/route.ts"), join(headless, "app/api/posts/route.ts"));
for (const args of [["init", "-q", "-b", "main"], ["add", "-A"], ["-c", "user.name=T", "-c", "user.email=t@example.com", "commit", "-qm", "Start"]]) execFileSync("git", ["-C", headless, ...args]);
mkdirSync(join(headless, ".teaide"));
writeFileSync(join(headless, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "test/fixtures/headless/replay.json") }));

const cli = (args, { timeout = 180000 } = {}) => {
  const ran = spawnSync(teaide, args, { env, encoding: "utf8", timeout });
  let json = null;
  try {
    json = JSON.parse(ran.stdout);
  } catch {}
  return { status: ran.status, out: ran.stdout, err: ran.stderr, json };
};
const background = (args) =>
  new Promise((resolve) => {
    const child = spawn(teaide, args, { env, stdio: ["ignore", "pipe", "pipe"] });
    let out = "";
    child.stdout.on("data", (chunk) => (out += chunk));
    child.on("exit", (status) => resolve({ status, out }));
  });

process.on("exit", () => {
  spawnSync(teaide, ["daemon", "stop"], { env, timeout: 10000 });
  spawnSync(teaide, ["daemon", "stop"], { env: { ...env, TEAIDE_HOME: remoteHome }, timeout: 10000 });
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

// 1. The headless run, CI style.
const ran = cli(["run", "Count the API routes", "--project", headless, "--timeout", "120"]);
check("teaide run: exit 0 when the goal completes", ran.status === 0, `${ran.status} ${ran.err.slice(0, 300)}`);
check(
  "teaide run prints the goal's timeline as JSON, from goal.created to goal.ended",
  ran.json?.ended === "done" && ran.json.timeline?.[0]?.kind === "goal.created" && ran.json.timeline.some((event) => event.kind === "goal.ended"),
  ran.out.slice(0, 300),
);
const missing = cli(["stop", "g999", "--project", headless]);
check("a goal that is not running is a typed exit code (4, not found)", missing.status === 4, `${missing.status} ${missing.err}`);
const threads = cli(["threads", "--project", headless, "--json"]);
check("teaide threads lists the project's Ask threads (none yet)", threads.status === 0 && Array.isArray(threads.json?.threads), `${threads.status} ${threads.out} ${threads.err}`);
const usage = cli(["usage", "--project", headless, "--json"]);
check("teaide usage counts the run's tokens", usage.status === 0 && usage.json?.tokens > 0, usage.out.slice(0, 200));

// 2. Connecting: an unknown host key is refused, then trusted on purpose.
if (transport === "sshd") {
  const refused = cli(["remote", "teaide-remote", ...ssh, "--json"]);
  check("an unknown host key is the typed host_key_unknown (exit 11), nothing is installed", refused.status === 11 && refused.json?.error?.code === "host_key_unknown" && !existsSync(join(remoteHome, "current")), `${refused.status} ${refused.out}`);
}
// The remote core is a test core too: it trusts its folder and keeps its config and secrets in the scratch folder, as harness.mjs does locally
const remoteEnv = [`TEAIDE_CONFIG=${join(remoteHome, "config")}`, "TEAIDE_TRUST=yes", "TEAIDE_KEYCHAIN=off", "TEAIDE_VAPID_STORE=file", "TEAIDE_TEAM_STORE=file"].flatMap((assignment) => ["--env", assignment]);
const connected = cli(["remote", `teaide-remote:${project}`, ...ssh, "--accept-new", "--env", "TEAIDE_DEMO_WORLD=taxonomy", ...remoteEnv, "--json"]);
check("teaide remote installs TeaIDE there, starts its daemon and opens the project", connected.status === 0 && /^http:\/\/127\.0\.0\.1:\d+\/\?token=/.test(connected.json?.project?.url ?? ""), `${connected.status} ${connected.out} ${connected.err}`);
const manifest = existsSync(join(remoteHome, "current/MANIFEST")) ? readFileSync(join(remoteHome, "current/MANIFEST"), "utf8") : "";
check("the remote holds the build with a checksum for every file", /  bin\/teaide\n/.test(manifest) && /  bin\/teaide-mcp\n/.test(manifest) && /  www\/index\.html\n/.test(manifest));
const url = connected.json?.project?.url ?? "";
const remoteProject = connected.json?.project?.id ?? "p1";
const remoteStatus = spawnSync(teaide, ["daemon", "status"], { env: { ...env, TEAIDE_HOME: remoteHome }, encoding: "utf8" });
const remotePid = JSON.parse(remoteStatus.stdout || "{}").pid;
const again = cli(["remote", "teaide-remote", ...ssh, "--json"]);
check("connecting again reuses the running remote daemon", again.status === 0 && !!remotePid && again.json?.remote?.pid === remotePid, `${again.status} ${again.out} ${remotePid}`);
if (transport === "sshd") {
  const jumped = cli(["remote", "teaide-behind", ...ssh, "--json"]);
  check("a ProxyJump alias from the ssh config reaches the same daemon", jumped.status === 0, `${jumped.status} ${jumped.out} ${jumped.err}`);
  const listed = cli(["ls", "--host", "teaide-behind", "--json"]);
  check("teaide ls through the jump host lists the remote project", (listed.json?.projects ?? []).some((p) => p.path === project), listed.out.slice(0, 300));
  cli(["disconnect", "teaide-behind"]);
}

// 3. The browser stays local: the shell, the editor's language server and a terminal run on the remote.
const browser = await chromium.launch({ channel: "chrome", headless: true });
const context = await browser.newContext({ viewport: { width: 1500, height: 950 } });
const page = await context.newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
await page.goto(builtinOnly(url));
check("the remote project's shell loads through the local port", await until(() => page.evaluate(() => document.querySelectorAll("cds-side-nav-link").length >= 3), 30000));
const connection = () => page.evaluate(() => document.querySelector("#connection")?.getAttribute("aria-label") ?? "");
check("the shell's socket reaches the remote core", !!(await until(async () => /Connected to the core/.test(await connection()), 20000)), await connection());
const tool = (integration, name, args = {}) =>
  page.evaluate(
    async ({ integration, name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened, failed) => ((socket.onopen = opened), (socket.onerror = failed)));
      const call = `remote-${Math.random().toString(16).slice(2)}`;
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused") && frame.reply.payload.call === call) answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration, tool: name, arguments: args } }));
      const answer = await reply;
      socket.close();
      return answer.kind === "tool.answered" ? answer.payload.result : { refused: answer.payload.problem };
    },
    { integration, name, args },
  ).catch(() => null);
const hover = await until(async () => {
  const found = await tool("lsp", "lsp_hover", { path: "lib/utils.ts", line: 6, column: 17 });
  return /function cn/.test(found?.contents ?? "") ? found.contents : null;
}, 90000, 1500);
check("the editor's hover comes from the language server on the remote", !!hover, String(hover));
const terminal = await tool("terminal", "pty_run", { command: "pwd; echo remote-$((40+2))", timeout: 20 });
check("a terminal runs in the remote project", (terminal?.transcript ?? "").includes(project) && (terminal?.transcript ?? "").includes("remote-42"), JSON.stringify(terminal).slice(0, 300));

// 4. An Ask thread, then a goal started from it on the remote; the ssh connection drops and comes back mid-goal; the goal goes on.
const asked = await tool("agents", "ask", { question: "Why does GET /api/posts fail after the migration?" });
check("an Ask thread starts on the remote project", /^[0-9A-Z]{26}$/.test(asked?.thread ?? ""), JSON.stringify(asked).slice(0, 300));
const started = await tool("agents", "start_goal", { text: "Fix the posts API crash after the Prisma migration", context: [{ kind: "thread", conversation: asked?.thread ?? "" }] });
const goalId = started?.goal ?? "g1";
const goal = cli(["wait", goalId, "--host", "teaide-remote", "--project", remoteProject, "--timeout", "120", "--json"]);
check("teaide wait on the remote goal stops at the person's question: exit 7, needs the person", goal.status === 7 && goal.json?.outcome === "needs_you", `${goal.status} ${goal.out.slice(0, 300)}`);
const question = await until(async () => ((await tool("agents", "waiting"))?.waiting ?? []).find((w) => w.waiting === "question")?.id, 30000);
const before = (await tool("agents", "timeline", { id: goalId }))?.events?.length ?? 0;
const killed = spawnSync("pgrep", ["-f", "--", "-M -N -S"], { encoding: "utf8" })
  .stdout.trim()
  .split("\n")
  .filter((pid) => pid && spawnSync("ps", ["-ww", "-o", "command=", "-p", pid], { encoding: "utf8" }).stdout.trim().endsWith("-- teaide-remote"))
  .map((pid) => (process.kill(Number(pid), "SIGKILL"), pid));
if (transport === "sshd" && sshd) sshd.kill("SIGTERM");
check("the ssh connection was cut", killed.length > 0, "no ssh master found");
const pending = background(["ls", "--host", "teaide-remote", "--json"]);
check("the shell sees the connection drop", !!(await until(async () => /lost/.test(await connection()), 20000)), await connection());
await sleep(3000);
const hosts = cli(["hosts", "--json"]);
if (transport === "sshd") check("the host is reconnecting while ssh is down", (hosts.json?.hosts ?? []).some((h) => h.id.includes("teaide-remote") && /reconnecting|connecting/.test(h.state)), hosts.out.slice(0, 300));
if (transport === "sshd") sshd = await startSshd();
check("ssh comes back and the host reconnects by itself", !!(await until(async () => (cli(["hosts", "--json"]).json?.hosts ?? []).some((h) => h.id.includes("teaide-remote") && h.state === "connected"), 60000, 1000)));
const late = await Promise.race([pending, sleep(60000).then(() => null)]);
check("a call made while ssh was down is answered once it is back, not lost", late?.status === 0 && (JSON.parse(late.out).projects ?? []).some((p) => p.path === project), JSON.stringify(late).slice(0, 300));
check("the shell reconnects to the same remote core", !!(await until(async () => /Connected to the core/.test(await connection()), 30000)), await connection());
const kept = await tool("agents", "timeline", { id: goalId });
check("the goal kept running on the remote: no core restart, its events intact", (kept?.events?.length ?? 0) >= before && !(kept?.events ?? []).some((e) => /core_restarted/.test(JSON.stringify(e))), JSON.stringify(kept).slice(0, 300));
const answered = cli(["send", question ?? "q0", "Only GET /api/posts for now", "--host", "teaide-remote", "--project", remoteProject]);
check("teaide send answers the agent's question over the restored connection", answered.status === 0, `${answered.status} ${answered.err}`);
check(
  "the goal goes on after the answer",
  !!(await until(async () => ((await tool("agents", "timeline", { id: goalId }))?.events ?? []).some((e) => e.kind === "decision.answered") && ((await tool("agents", "timeline", { id: goalId }))?.events?.length ?? 0) > before + 1, 30000)),
);

// 5. Worktrees per project, and an agent worktree with its threads, in the Projects view.
const tree = cli(["ls", "--host", "teaide-remote", "--project", remoteProject, "--json"]);
const worktrees = tree.json?.worktrees ?? [];
check("the remote project lists its main checkout, the goal's worktree and each agent's", worktrees.some((w) => w.kind === "main") && worktrees.some((w) => w.kind === "goal" && w.branch === `teaide/${goalId}`) && worktrees.some((w) => w.kind === "agent" && w.branch.startsWith(`teaide/${goalId}-a`)), tree.out.slice(0, 400));
const linked = await until(async () => {
  const listed = cli(["ls", "--host", "teaide-remote", "--project", remoteProject, "--json"]).json?.worktrees ?? [];
  return listed.find((w) => w.kind === "agent" && (w.threads ?? []).some((t) => t.id === asked?.thread));
}, 30000, 1000);
check("the thread the goal started from shows on its agents' worktrees", !!linked, JSON.stringify(worktrees.map((w) => [w.relative, (w.threads ?? []).length])));
const filtered = cli(["threads", "--host", "teaide-remote", "--project", remoteProject, "--worktree", linked?.relative ?? ".teaide/worktrees/none", "--json"]);
check("teaide threads --worktree lists the thread linked to that agent worktree", filtered.status === 0 && (filtered.json?.threads ?? []).some((t) => t.id === asked?.thread), `${filtered.status} ${filtered.out.slice(0, 300)}`);
const one = cli(["thread", asked?.thread ?? "", "--host", "teaide-remote", "--project", remoteProject, "--json"]);
check("teaide thread shows the thread with its turns", one.status === 0 && JSON.stringify(one.json ?? {}).includes("GET /api/posts"), `${one.status} ${one.out.slice(0, 300)}`);
await page.locator("cds-side-nav-link", { hasText: "Projects" }).click();
check("the Projects view lists this machine's projects", !!(await until(() => page.evaluate(() => [...document.querySelectorAll('#hosts-tree cds-tree-node[data-kind="project"]')].length > 0), 15000)));
await page.locator('#hosts-tree cds-tree-node[data-kind="project"]').first().locator("#label").first().click();
check("selecting the project shows its worktrees", !!(await until(() => page.evaluate(() => document.querySelectorAll("#hosts-worktrees cds-table-row").length >= 3), 15000)));
await page.locator("#hosts-refresh").click();
await page.locator('#hosts-tree cds-tree-node[data-kind="project"]').first().locator("#label").first().click();
await until(() => page.evaluate(() => document.querySelectorAll("#hosts-worktrees cds-table-row").length >= 3), 15000);
await page.locator("#hosts-worktrees a", { hasText: (linked?.relative ?? "-a").split("/").pop() }).first().click();
check("an agent worktree opens with its branch, its agent and its threads", !!(await until(() => page.evaluate(() => /teaide\/g\d+-a\d+/.test(document.querySelector("#hosts-worktree")?.innerText ?? "") && !!document.querySelector("#hosts-threads a[data-thread]")), 10000)));
await page.locator("#hosts-terminal").click();
check("a terminal opens in the agent worktree", !!(await until(() => page.evaluate(() => !!document.querySelector("#hosts-worktree x-terminal")), 10000)));
await page.locator("#hosts-threads a[data-thread]").first().click();
check("the agent worktree's thread opens in the conversation", !!(await until(() => page.evaluate(() => !!document.querySelector("#conversation-follow-up") && /GET \/api\/posts/.test(document.body.innerText)), 10000)));
await page.keyboard.press("Escape");

// 6. The local shell lists the remote host and opens its project.
const local = cli(["open", headless, "--json"]);
const localPage = await context.newPage();
await localPage.goto(builtinOnly(local.json?.project?.url));
await localPage.waitForSelector("cds-side-nav-link");
await localPage.locator("cds-side-nav-link", { hasText: "Projects" }).click();
check("the local Projects view shows the remote host as connected", !!(await until(() => localPage.evaluate(() => [...document.querySelectorAll('#hosts-tree cds-tree-node[data-kind="host"]')].some((n) => /teaide-remote.*connected/.test(n.getAttribute("label")))), 15000)));
check("and lists the remote's projects under it", !!(await until(() => localPage.evaluate(() => [...document.querySelectorAll('#hosts-tree cds-tree-node[data-kind="host"]')].some((n) => /teaide-remote/.test(n.getAttribute("label")) && n.querySelector('cds-tree-node[data-kind="project"]'))), 15000)));
await localPage.locator('#hosts-tree cds-tree-node[data-host="teaide-remote"] cds-tree-node[data-kind="project"]').first().locator("#label").first().click();
const previous = localPage.url();
const pageCount = context.pages().length;
await localPage.locator("#hosts-open-project").click().catch(() => {});
check("Open workspace opens the remote project through a local port in the same surface", !!(await until(async () => localPage.url() !== previous && /^http:\/\/127\.0\.0\.1:\d+\/\?token=/.test(localPage.url()), 10000)) && context.pages().length === pageCount);
check("no page errors", errors.length === 0, errors.join("; "));

await browser.close();
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed (transport: ${transport})`);
process.exit(failed.length === 0 ? 0 : 1);
