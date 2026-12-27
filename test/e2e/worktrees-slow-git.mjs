// A project's worktrees are told in a few seconds however slow git is in them: the trees where git answered in time with
// their changes, the others said to be too slow, and no git left running. Replay only, a scratch home.
// Usage: node worktrees-slow-git.mjs [build dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const build = resolve(process.argv[2] ?? "../../_build/default");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-worktrees-slow-")));
const core = join(build, "core/bin/main.exe");
const real = execFileSync("which", ["git"], { encoding: "utf8" }).trim();
const repo = join(scratch, "repo"), bin = join(scratch, "bin"), slow = join(scratch, "slow-tree");
mkdirSync(repo);
mkdirSync(bin);
const git = (...args) => execFileSync(real, ["-C", repo, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", ...args]);
git("init", "-q", "-b", "main");
writeFileSync(join(repo, "a.txt"), "a\n");
git("add", ".");
git("commit", "-q", "-m", "Fixture");
git("worktree", "add", "-q", "-b", "slow", slow);
git("worktree", "add", "-q", "-b", "quick", join(scratch, "quick-tree"));
writeFileSync(join(scratch, "quick-tree/a.txt"), "b\n");
writeFileSync(join(bin, "git"), `#!/bin/sh\ncase "$PWD $*" in "${slow} "*status*|"${slow} "*diff*) exec sleep 47;; esac\nexec "${real}" "$@"\n`);
chmodSync(join(bin, "git"), 0o755);
const env = {
  ...process.env,
  PATH: `${bin}:${process.env.PATH}`,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 25000 });
try {
  const url = new URL(JSON.parse(invoke(["open", repo, "--json"])).project.url);
  const began = Date.now();
  const answer = await new Promise((done, failed) => {
    const socket = new WebSocket(`ws://${url.host}/ws?token=${url.searchParams.get("token")}`, { headers: { origin: url.origin } });
    setTimeout(() => failed(new Error("no answer in 30 s")), 30000).unref();
    socket.onopen = () => socket.send(JSON.stringify({ kind: "tool.call", payload: { call: "trees-1", integration: "node", tool: "worktrees", arguments: {} } }));
    socket.onerror = () => failed(new Error("no socket"));
    socket.onmessage = ({ data }) => {
      const { reply } = JSON.parse(data);
      if (reply?.payload?.call !== "trees-1") return;
      socket.close();
      if (reply.kind === "tool.answered") done(reply.payload.result);
      else failed(new Error(JSON.stringify(reply)));
    };
  });
  const took = Date.now() - began;
  const told = Object.fromEntries(answer.worktrees.map((tree) => [tree.branch, tree]));
  assert.equal(told.slow.told, "too_slow");
  assert.equal(told.quick.told, "told");
  assert.deepEqual(told.quick.changes, [{ status: "M", path: "a.txt" }]);
  assert.ok(took < 5000, `${took} ms`);
  console.log(`ok    the worktrees are told in ${took} ms, the slow one without its changes`);
  const left = execFileSync("ps", ["-axo", "command"], { encoding: "utf8" }).split("\n").filter((line) => line.trim() === "sleep 47");
  assert.deepEqual(left, []);
  console.log("ok    no git goes on running for them");
} finally {
  try { invoke(["daemon", "stop"]); } catch {}
}
