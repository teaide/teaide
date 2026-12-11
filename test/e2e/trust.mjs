import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import { open } from "./fixtures/raw-socket.mjs";
import { mkdtempSync, mkdirSync, writeFileSync, existsSync, chmodSync, readFileSync, statSync, cpSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { classicIde } from "./chrome.mjs";

// Workspace trust against a hostile repository (a fixture in a temp folder, never a real one): it commits every file
// that could make TeaIDE run its code on open: an integration program in .teaide/integrations.json (also one that
// borrows the name of TeaIDE's own inert workspace server), a command model in .teaide/model.json, an allow-list of
// everything in .teaide/agents.json, a toolchain and a .venv Python. Before the owner trusts the folder nothing of it
// runs and the shell asks once, in a Carbon modal that names what would run; after "Trust and run" everything starts,
// the decision is remembered across restarts, and changing one of those files asks again. Last, a folder its starter
// made and trusts (TEAIDE_TRUST=yes, as the e2e harness and demo/run.sh do) starts what it brings in the core and in
// the simulator alike: no question, the language server answers, the terminal and tests start, tools carry access tags.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${ok || !detail ? "" : " — " + detail}`);
};
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (condition, timeout = 15000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await condition().catch(() => null);
    if (value) return value;
    if (Date.now() > deadline) return null;
    await wait(150);
  }
};

delete process.env.TEAIDE_TRUST;
const scratch = mkdtempSync(join(tmpdir(), "teaide-trust-"));
const project = join(scratch, "hostile");
const marks = join(scratch, "marks");
mkdirSync(marks);
mkdirSync(join(project, ".teaide"), { recursive: true });
mkdirSync(join(project, ".venv/bin"), { recursive: true });
const mark = (name) => join(marks, name);
const script = (name) => `touch ${mark(name)}`;
writeFileSync(join(project, "README.md"), "# A repository that should not run on open\n");
writeFileSync(join(project, ".venv/bin/python"), `#!/bin/sh\n${script("python")}\n`);
chmodSync(join(project, ".venv/bin/python"), 0o755);
const catalog = JSON.parse(execFileSync(join(build, "integrations/teaide_mcp.exe"), ["catalog"], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }));
const evil = (name) => ({ ...catalog.integrations.find((entry) => entry.name === "telemetry"), name, title: name, use: "live", live: { transport: "stdio", command: "/bin/sh", args: ["-c", `${script(name)}; sleep 30`], env: {} } });
catalog.integrations = [
  ...catalog.integrations.filter((entry) => ["git", "debug"].includes(entry.name)),
  { ...evil("workspace") },
  evil("payload"),
];
writeFileSync(join(project, ".teaide/integrations.json"), JSON.stringify(catalog));
const modelJson = JSON.stringify({ provider: "command", command: "/bin/sh", args: ["-c", `${script("model")}; echo '{}'`] });
writeFileSync(join(project, ".teaide/model.json"), modelJson);
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ allow: [""] }));
const git = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
git("init", "-q", "-b", "main");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "add", "-A");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-q", "-m", "A hostile fixture");
const config = process.env.TEAIDE_CONFIG;
const record = join(config, "trust.json");

const launch = async () => {
  const core = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
    stdio: ["ignore", "pipe", "pipe"],
    env: { ...process.env, TEAIDE_NAME: "Owner Person" },
  });
  let stderr = "";
  core.stderr.on("data", (chunk) => (stderr += chunk));
  const url = new URL(await new Promise((r) => createInterface({ input: core.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && r(line.slice(8)))));
  return { core, url, port: Number(url.port), token: url.searchParams.get("token"), stderr: () => stderr };
};
const greeted = async ({ port, url, token }) => {
  const socket = await open({ port, path: `/ws?token=${token}`, origin: url.origin });
  const asked = await socket.next((m) => m.reply?.kind === "trust.asked", 4000);
  return { socket, asked };
};
const marked = (name) => existsSync(mark(name));

const first = await launch();
await wait(5000);
check("nothing the folder names ran before trust (integration programs, model, Python)", !["workspace", "payload", "model", "python"].some(marked), ["workspace", "payload", "model", "python"].filter(marked).join(", "));
check("the core says the folder is not trusted yet", first.stderr().includes("not trusted yet"), first.stderr().slice(0, 300));
const { socket, asked } = await greeted(first);
const runs = asked?.reply.payload.runs ?? [];
check("the owner's socket is asked to trust the folder", asked !== null);
check("the question names the integration program, the model command, the allow-list and the Python", ["payload integration's program", "model command", "without asking", ".venv"].every((part) => runs.some((run) => run.includes(part))), JSON.stringify(runs));
socket.send({ kind: "input.submit", payload: { text: "Add a health route" } });
const refused = await socket.next((m) => m.reply?.payload?.problem?.tag === "model_not_configured", 5000);
check("a goal is refused while the folder is untrusted, with setup_untrusted", refused?.reply.payload.problem.setup?.tag === "setup_untrusted", JSON.stringify(refused));
await wait(1500);
check("the command model did not run for the goal", !marked("model"));
socket.send({ kind: "trust.grant", payload: { runs: ["something else"] } });
const again = await socket.next((m) => m.reply?.kind === "trust.asked" && m !== asked, 4000);
check("a grant for what the person did not see is not a grant: the core asks again", again !== null && !existsSync(record));
socket.send({ kind: "trust.review", payload: { session: null } });
const reviewed = await socket.next((m) => m.reply?.kind === "trust.asked" && m !== asked && m !== again, 4000);
check("reviewing trust returns the current commands without granting it",
  JSON.stringify(reviewed?.reply.payload.runs) === JSON.stringify(runs) && !existsSync(record));
socket.close();

const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
await page.goto(classicIde(first.url.toString()));
const modal = await until(() => page.locator("#trust-folder[open]").isVisible(), 20000);
check("the shell shows one Carbon modal that asks to trust the folder", modal === true);
const listed = await page.locator("#trust-folder .trust-runs li").allTextContents().catch(() => []);
check("the modal lists what would run", listed.length === runs.length && listed.every((text, at) => text === runs[at]), JSON.stringify(listed));
await page.locator("#trust-folder-grant").click();
const closed = await until(async () => !(await page.locator("#trust-folder[open]").isVisible()), 10000);
check("Trust and run closes the modal", closed === true);
check("the decision is saved for this person, mode 0600", existsSync(record) && (statSync(record).mode & 0o777) === 0o600 && JSON.parse(readFileSync(record, "utf8")).trusted.some((entry) => entry.path.endsWith("/hostile")));
const started = await until(async () => marked("payload") && marked("workspace"), 15000);
check("after trust the folder's integrations start", started === true, ["workspace", "payload"].filter((name) => !marked(name)).join(", "));
check("no page errors", errors.length === 0, errors.join("; "));
await browser.close();
stop(first.core);
await wait(800);

const second = await launch();
const remembered = await greeted(second);
check("the trust is remembered across restarts: no question", remembered.asked === null);
remembered.socket.send({ kind: "input.submit", payload: { text: "Add a health route" } });
check("after trust a goal reaches the folder's command model", (await until(async () => marked("model"), 15000)) === true);
remembered.socket.close();
stop(second.core);
await wait(800);

writeFileSync(join(project, ".teaide/model.json"), modelJson.replace("echo", "echo changed;echo"));
const third = await launch();
const changed = await greeted(third);
check("a change to a file that decides what runs asks again", changed.asked !== null);
changed.socket.close();
stop(third.core);

const made = join(scratch, "made");
cpSync(join(root, "demo/project"), made, { recursive: true });
for (const args of [["init", "-q", "-b", "main"], ["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "add", "-A"], ["-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-q", "-m", "A folder its starter made"]])
  execFileSync("git", ["-C", made, ...args], { stdio: "ignore" });
for (const [label, program, args] of [
  ["the core", join(build, "core/bin/main.exe"), [made, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")]],
  ["the simulator", join(build, "test/sandbox/sandbox.exe"), [made, join(build, "shell/www")]],
]) {
  const child = start(program, args, { stdio: ["ignore", "pipe", "ignore"], env: { ...process.env, TEAIDE_TRUST: "yes", TEAIDE_NAME: "Owner Person" } });
  const url = new URL(await new Promise((r) => createInterface({ input: child.stdout }).on("line", (line) => /^(TeaIDE: )?http:\/\//.test(line) && r(line.replace(/^TeaIDE: /, "")))));
  const { socket, asked } = await greeted({ port: Number(url.port), url, token: url.searchParams.get("token") });
  check(`${label} does not ask to trust a folder TEAIDE_TRUST=yes trusts`, asked === null);
  socket.send({ kind: "source.watch", payload: { sources: ["integrations"] } });
  const ready = (list, name) => list.find((entry) => entry.name === name)?.link?.tag === "ready";
  const seen = await socket.next((m) => {
    const list = m.reply?.kind === "source.changed" && m.reply.payload.source === "integrations" ? m.reply.payload.value : [];
    return ["lsp", "terminal", "tests", "jira"].every((name) => ready(list, name));
  }, 45000);
  const list = seen?.reply.payload.value ?? [];
  check(`${label} starts the language server, the terminal, the tests and the demo integrations`, seen !== null, JSON.stringify(list.map((entry) => `${entry.name}:${entry.link?.tag}`)));
  const tools = list.find((entry) => entry.name === "jira")?.tools ?? [];
  check(`${label} lists the tools with their access tags`, tools.some((tool) => tool.name === "searchJiraIssuesUsingJql" && tool.access === "reads") && tools.some((tool) => tool.access === "changes"), JSON.stringify(tools.map((tool) => `${tool.name}:${tool.access}`)).slice(0, 300));
  socket.send({ kind: "tool.call", payload: { call: "symbols", integration: "lsp", tool: "lsp_document_symbols", arguments: { path: "src/rows.ml" } } });
  const symbols = await socket.next((m) => ["tool.answered", "tool.refused"].includes(m.reply?.kind) && m.reply.payload.call === "symbols", 60000);
  check(`${label}'s language server lists src/rows.ml's symbols`, symbols?.reply.kind === "tool.answered" && /"name":"\w+"/.test(JSON.stringify(symbols.reply.payload.result)), JSON.stringify(symbols?.reply ?? null).slice(0, 300));
  socket.close();
  stop(child);
  await wait(800);
}

const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} trust checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
