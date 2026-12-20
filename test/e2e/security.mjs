import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import { open, http } from "./fixtures/raw-socket.mjs";
import { mkdtempSync, mkdirSync, writeFileSync, existsSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

// The red team's attacks on one core, as an invited guest, member and builder (docs/security/red-team-2026-11.md):
// reading the vault and .git through the file commands (also through a committed symlink), running a command or a
// changing tool through source.watch, opening or watching a terminal, a cross-site WebSocket, DNS rebinding, an
// oversized frame, trusting the folder, minting invites, and every right of the role matrix by sampled commands.
// Every secret here is a fake made for the test.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${ok || !detail ? "" : " — " + detail}`);
};
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

const scratch = mkdtempSync(join(tmpdir(), "teaide-security-"));
const project = join(scratch, "project");
mkdirSync(join(project, "docs"), { recursive: true });
writeFileSync(join(project, "README.md"), "# A project\n");
mkdirSync(join(project, ".teaide/team/secrets"), { recursive: true });
writeFileSync(join(project, ".teaide/team/secrets/scim"), "FAKE-scim-bearer-for-tests");
const git = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
git("init", "-q", "-b", "main");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "add", "README.md");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-q", "-m", "start");
symlinkSync("../.teaide/team/secrets/scim", join(project, "docs/notes.md"));
const catalog = JSON.parse(execFileSync(join(build, "integrations/teaide_mcp.exe"), ["catalog"], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }));
catalog.integrations = catalog.integrations.filter((entry) => ["workspace", "terminal"].includes(entry.name));
writeFileSync(join(project, ".teaide/integrations.json"), JSON.stringify(catalog));
const core = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_NAME: "Owner Person", TEAIDE_ORIGIN: "https://teaide-e2e.invalid" },
});
const url = new URL(await new Promise((r) => createInterface({ input: core.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && r(line.slice(8)))));
const port = Number(url.port);
const origin = url.origin;
const token = url.searchParams.get("token");
process.on("uncaughtException", (error) => {
  console.error(error);
  stop(core);
  process.exit(1);
});

const feed = await open({ port, path: `/collab/feed?token=${token}`, origin });
const invite = async (name, role) => {
  feed.send({ kind: "person.invite", payload: { name, role, hours: 1 } });
  const minted = await feed.next((m) => m.reply?.kind === "invite.minted" && m.reply.payload.name === name);
  return new URL(minted.reply.payload.link).searchParams.get("token");
};
const codes = { guest: await invite("Gus Guest", "guest"), member: await invite("Mia Member", "member"), builder: await invite("Bo Builder", "builder") };
const socket = (role) => open({ port, path: `/ws?token=${codes[role]}`, origin });
const problem = (ws, test, timeout = 3000) => ws.next((m) => m.reply?.kind === "problem" && test(m.reply.payload.problem), timeout);
const guest = await socket("guest");
check("an invited guest's socket opens", guest.status === 101);

for (const path of [".teaide/team/secrets/scim", ".git/config", "docs/notes.md", ".TEAIDE/team/secrets/scim", ".teaide/log/events.jsonl"]) {
  guest.send({ kind: "file.open", payload: { path } });
  const answer = await guest.next((m) => (m.reply?.kind === "file.opened" && m.reply.payload.path === path) || m.reply?.payload?.problem?.[1]?.path === path, 3000);
  check(`file.open ${path} is refused as outside the project`, answer?.reply.payload.problem?.[0] === "path_outside", JSON.stringify(answer?.reply.payload).slice(0, 160));
}

const marker = join(scratch, "ran");
const run = (command) => `mcp:terminal/run_command?${JSON.stringify({ command })}`;
guest.send({ kind: "source.watch", payload: { sources: [run(`touch ${marker}-guest`)] } });
check("a guest's source.watch on the terminal is not permitted", (await problem(guest, (p) => p[0] === "not_permitted" && p[1].right === "steer")) !== null);
guest.send({ kind: "source.watch", payload: { sources: ["mcp:node/projects"] } });
check("a guest's source.watch on node (owner links) is not permitted", (await problem(guest, (p) => p[0] === "not_permitted")) !== null);
const builder = await socket("builder");
builder.send({ kind: "source.watch", payload: { sources: [run(`touch ${marker}-builder`)] } });
const watched = await builder.next((m) => m.reply?.kind === "source.changed", 8000);
await wait(1500);
check("a source never runs a changing tool, whoever watches it", !existsSync(`${marker}-guest`) && !existsSync(`${marker}-builder`));
check("and it answers not_readable", JSON.stringify(watched?.reply.payload.value ?? null).includes("not_readable"), JSON.stringify(watched).slice(0, 200));

for (const [role, expected] of [["guest", 403], ["member", 403], ["builder", 101]]) {
  const pty = await open({ port, path: `/pty/new?token=${codes[role]}`, origin });
  check(`a ${role} opening a terminal gets ${expected}`, pty.status === expected, String(pty.status));
  pty.close?.();
}

const hijack = await open({ port, path: `/ws?token=${codes.guest}`, origin: "http://evil.example" });
check("a WebSocket from another site is refused (Origin)", hijack.status === 403, String(hijack.status));
const rebound = await http({ port, path: "/", headers: { Host: `evil.example:${port}` } });
check("a request for another host name (DNS rebinding) is refused", rebound.status === 421, String(rebound.status));
const home = await http({ port, path: "/", headers: { Host: `127.0.0.1:${port}` } });
check("the shell still loads on 127.0.0.1", home.status === 200, String(home.status));
const escaped = await http({ port, path: "/../../../../../../etc/passwd", headers: { Host: `127.0.0.1:${port}` } });
check("the file server refuses .. before it reads anything", escaped.status === 404 && !escaped.body.includes("root:"), String(escaped.status));

const flood = await socket("guest");
const head = Buffer.alloc(14);
head[0] = 0x81;
head[1] = 0x80 | 127;
head.writeBigUInt64BE(1n << 40n, 2);
flood.raw(head);
await wait(800);
check("an oversized frame closes that socket", flood.closed());
const after = await socket("guest");
check("and the core keeps serving", after.status === 101);

after.send({ kind: "trust.grant", payload: { runs: [] } });
check("a guest cannot trust the folder", (await problem(after, (p) => p === "owner_only" || p[0] === "not_permitted")) !== null);
const guestFeed = await open({ port, path: `/collab/feed?token=${codes.builder}`, origin });
guestFeed.send({ kind: "person.invite", payload: { name: "Mallory", role: "approver", hours: 1 } });
check("a builder cannot mint an invite", (await guestFeed.next((m) => m.reply?.payload?.problem?.[0] === "not_permitted", 3000)) !== null);

const sampled = {
  view: { kind: "file.list", payload: { query: "readme" } },
  ask: { kind: "conversation.ask", payload: { question: "what is this?", context: null } },
  start_goal: { kind: "file.save", payload: { path: "README.md", base: "x", text: "y" } },
  steer: { kind: "goal.stop", payload: { goal: "g999" } },
  rule: { kind: "diff.accept", payload: { diff: "d999" } },
  answer_consent: { kind: "consent.answer", payload: { consent: "c999", grant: "once" } },
};
const holds = { guest: ["view"], member: ["view", "ask"], builder: ["view", "ask", "start_goal", "steer"] };
for (const role of ["guest", "member", "builder"]) {
  const ws = await socket(role);
  for (const [right, command] of Object.entries(sampled)) {
    if (command.kind === "conversation.ask") continue;
    ws.send(command);
    const refused = await problem(ws, (p) => p[0] === "not_permitted" && p[1].right === right, 1500);
    check(`a ${role} ${holds[role].includes(right) ? "may" : "may not"} ${command.kind} (${right})`, (refused === null) === holds[role].includes(right));
  }
  ws.close();
}

stop(core);
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} security checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
