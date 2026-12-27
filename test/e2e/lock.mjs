// Two cores on one project (D51): the first holds .teaide/core.lock with its pid, address and start time; a second
// one attaches to it, printing the first one's address, and writes nothing; it leaves when the first is gone. A lock
// left by a dead core is stale and taken over; one told to stop gives it back. A log with a stray line from another core opens anyway: the stray is
// dropped, the file as it was is backed up, and log.repaired is journaled.
// Usage: node lock.mjs [build dir].
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, writeFileSync, readFileSync, existsSync, appendFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-lock-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# A project\n");
repo("add", "-A");
repo("commit", "-qm", "Start");
const logFile = join(project, ".teaide/log/events.jsonl");
const lockFile = join(project, ".teaide/core.lock");
const lines = () => (existsSync(logFile) ? readFileSync(logFile, "utf8").split("\n").filter(Boolean) : []);
const events = () => lines().map((line) => JSON.parse(line));
const valid = () => events().every((event, index) => event.seq === index + 1);
const lock = () => (existsSync(lockFile) ? JSON.parse(readFileSync(lockFile, "utf8")) : null);
const until = async (probe, timeout = 30000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve(probe()).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((later) => setTimeout(later, 100));
  }
};
const core = () => {
  const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "pipe"] });
  const said = { err: "", exited: null };
  child.stderr.on("data", (chunk) => (said.err += chunk));
  child.on("exit", (code) => (said.exited = code ?? -1));
  const url = new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
  return { child, said, url };
};
const stopped = async ({ child, said }, signal = "SIGTERM") => {
  process.kill(-child.pid, signal);
  return until(() => said.exited !== null, 10000);
};
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const first = core();
const firstUrl = await first.url;
const held = await until(() => lock()?.address === firstUrl && lock(), 5000);
check("the first core holds the lock with its pid, address and start time", held?.pid === first.child.pid && typeof held?.since === "number", JSON.stringify(lock()));
await until(() => lines().length > 0, 5000);

const second = core();
const secondUrl = await Promise.race([second.url, new Promise((late) => setTimeout(() => late(null), 10000))]);
check("a second core attaches: it prints the running core's address", secondUrl === firstUrl, `${secondUrl} vs ${firstUrl}`);
check("and says where the running core is", /already runs on .* \(pid \d+/.test(second.said.err), second.said.err);
await new Promise((later) => setTimeout(later, 1500));
const sessions = new Set(events().map((event) => event.session));
check("the second core stays while the first runs, and writes nothing to the log", second.said.exited === null && sessions.size === 1 && valid(), `${second.said.exited} ${[...sessions]}`);
check("the lock still names the first core", lock()?.pid === first.child.pid);

await stopped(first, "SIGKILL");
check("when the first core is gone, the attached one leaves too", !!(await until(() => second.said.exited !== null, 5000)), second.said.err);
check("a dead core's lock is left behind", lock()?.pid === first.child.pid);

const third = core();
const thirdUrl = await third.url;
check("a stale lock is taken over by the next core", thirdUrl !== firstUrl && (await until(() => lock()?.pid === third.child.pid && lock()?.address === thirdUrl, 5000)), JSON.stringify(lock()));
check("the log stays valid through all three", valid());
await stopped(third);
check("a core that is told to stop gives the lock back", lock() === null || lock() === undefined, JSON.stringify(lock()));

const kept = lines();
const stray = { ...JSON.parse(kept[2]), session: "s_other" };
appendFileSync(logFile, JSON.stringify(stray) + "\n");
const fourth = core();
await fourth.url;
const repaired = await until(() => events().find((event) => event.kind === "log.repaired"), 5000);
check("a stray line from another core is dropped and the repair is journaled", !!repaired && JSON.stringify(repaired.payload.lines) === JSON.stringify([kept.length + 1]), JSON.stringify(repaired));
check("the file as it was is backed up", !!repaired && existsSync(repaired.payload.backup) && readFileSync(repaired.payload.backup, "utf8").trim().split("\n").length === kept.length + 1);
check("the repaired log is valid and keeps every line it had", valid() && lines().slice(0, kept.length).join("\n") === kept.join("\n"));
check("the core says what it mended", /stray line/.test(fourth.said.err), fourth.said.err);
await stopped(fourth);

const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
