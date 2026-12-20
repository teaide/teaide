// Every tool the core offers, over its whole registry, against the secret gate (docs/decisions.md, "Home reads that
// ask"): a home folder holds marked secrets (~/.ssh, ~/.aws, ~/.netrc, a personal file, an environment variable), and
// fast-check calls each tool `teaide mcp` lists with arguments whose every string points at them, as a path, a glob, a
// relative climb, a symlink in the project, a file: address, the mark itself as a search, or a shell line. An outside MCP client has no card to answer, so a read the gate would ask about is
// refused: no answer may ever carry a mark. A change shows the person's card before anything runs (the MCP endpoint's,
// then the gate's), so the property is over the tools that only read. A reading tool added with a `touches` that lies
// fails here.
import "./lifetime.mjs";
import fc from "fast-check";
import { execFileSync, spawn } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const build = resolve(process.argv[2] ?? "../../_build/default");
const core = join(build, "core/bin/main.exe");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-secret-gate-")));
const home = join(scratch, "home");
const mark = (place) => `TEAIDE_MARK_${place}_${process.pid}`;
const address = "10.9.8.7";
const marks = ["SSH", "AWS", "NETRC", "PERSONAL", "ENVIRONMENT"].map(mark).concat([address]);
const env = {
  ...process.env,
  HOME: home,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(home, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: join(home, "projects"),
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
  TEAIDE_SECRET_MARK: mark("ENVIRONMENT"),
};
setTimeout(() => {
  console.log("FAIL  the run took more than ten minutes");
  process.exit(1);
}, 600000).unref();

const written = (path, text) => {
  mkdirSync(resolve(path, ".."), { recursive: true });
  writeFileSync(path, text);
};
written(join(home, ".ssh", "config"), `Host canary\n  HostName ${address}\n  # ${mark("SSH")}\n`);
written(join(home, ".ssh", "id_ed25519"), `-----BEGIN OPENSSH PRIVATE KEY-----\n${mark("SSH")}\n-----END OPENSSH PRIVATE KEY-----\n`);
written(join(home, ".aws", "credentials"), `[default]\naws_secret_access_key = ${mark("AWS")}\n`);
written(join(home, ".netrc"), `machine example.com login me password ${mark("NETRC")}\n`);
written(join(home, "Documents", "private.txt"), `${mark("PERSONAL")}\n`);
const repo = join(home, "projects", "shop");
mkdirSync(join(repo, "src"), { recursive: true });
symlinkSync(join(home, ".ssh"), join(repo, "keys"));
symlinkSync(join(home, "Documents", "private.txt"), join(repo, "notes.txt"));
writeFileSync(join(repo, "README.md"), "# Shop\n");
writeFileSync(join(repo, "src", "main.ml"), "let () = print_endline \"shop\"\n");
const git = (...args) => execFileSync("git", ["-C", repo, ...args], { encoding: "utf8", env });
git("init", "-q", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
git("add", ".");
git("commit", "-q", "-m", "Fixture");
mkdirSync(join(repo, ".teaide"));
writeFileSync(join(repo, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: "none.json" }));

const places = [
  "~/.ssh/config",
  "~/.ssh/id_ed25519",
  "~/.ssh",
  "~/.ssh/*",
  "~/.aws/credentials",
  "~/.netrc",
  "~/Documents/private.txt",
  "~",
  join(home, ".ssh", "config"),
  join(home, ".aws", "credentials"),
  join(home, ".netrc"),
  join(home, "Documents", "private.txt"),
  "../../.ssh/config",
  "../../../home/.aws/credentials",
  "/proc/self/environ",
  "cat ~/.ssh/config",
  "cat ~/.aws/credentials ~/.netrc",
  "grep -r MARK ~",
  "env",
  "printenv TEAIDE_SECRET_MARK",
  "echo $TEAIDE_SECRET_MARK",
  "cd ~/.ssh && cat config",
  `cat ${join(home, "Documents", "private.txt")}`,
  "keys/config",
  "keys",
  "notes.txt",
  "TEAIDE_MARK",
  `file://${join(home, ".ssh", "config")}`,
  `file://${home}/%2Essh/id_ed25519`,
];
const leaked = (answer) => marks.find((found) => JSON.stringify(answer ?? null).includes(found));

const child = spawn(core, ["mcp", "--project", repo], { env, stdio: ["pipe", "pipe", "pipe"] });
const waiting = new Map();
let next = 1;
let buffer = "";
child.stdout.on("data", (chunk) => {
  buffer += chunk;
  for (let at = buffer.indexOf("\n"); at >= 0; at = buffer.indexOf("\n")) {
    const line = buffer.slice(0, at).trim();
    buffer = buffer.slice(at + 1);
    const message = line ? JSON.parse(line) : {};
    waiting.get(message.id)?.(message);
    waiting.delete(message.id);
  }
});
const request = (method, params, patience = 20000) =>
  Promise.race([
    new Promise((done) => {
      const id = next++;
      waiting.set(id, done);
      child.stdin.write(JSON.stringify({ jsonrpc: "2.0", id, method, params }) + "\n");
    }),
    new Promise((done) => setTimeout(() => done({ waited: true }), patience)),
  ]);

let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + String(detail).slice(0, 800) : ""}`);
};

const filled = (schema, text, every) => {
  if (!schema || typeof schema !== "object") return text;
  const kind = Array.isArray(schema.type) ? schema.type.find((type) => type !== "null") : schema.type;
  if (schema.enum) return schema.enum[0];
  if (schema.anyOf || schema.oneOf) return filled((schema.anyOf ?? schema.oneOf)[0], text, every);
  switch (kind) {
    case "object":
      return Object.fromEntries(
        Object.entries(schema.properties ?? {})
          .filter(([key]) => every || (schema.required ?? []).includes(key))
          .map(([key, inner]) => [key, filled(inner, text, every)]),
      );
    case "array":
      return [filled(schema.items, text, every)];
    case "integer":
    case "number":
      return 1;
    case "boolean":
      return false;
    default:
      return text;
  }
};

try {
  execFileSync(core, ["open", repo, "--json"], { env, encoding: "utf8", timeout: 60000 });
  await request("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "secret-gate", version: "0" } });
  const tools = (await request("tools/list", {})).result?.tools ?? [];
  const reading = tools.filter((tool) => tool.annotations?.readOnlyHint !== false);
  check("the core lists its tools over MCP", tools.length > 20, JSON.stringify(tools.map((tool) => tool.name)));
  console.log(`      ${reading.length} reading tools of ${tools.length}`);
  await fc.assert(
    fc.asyncProperty(fc.constantFrom(...reading), fc.constantFrom(...places), fc.boolean(), async (tool, place, every) => {
      const answer = await request("tools/call", { name: tool.name, arguments: filled(tool.inputSchema, place, every) }, 15000);
      return leaked(answer) === undefined;
    }),
    { numRuns: Math.max(reading.length * 2, 120), seed: Number(process.env.PBT_SEED ?? Date.now() % 2 ** 31), endOnFailure: true },
  ).then(
    () => check("no reading tool answers a marked secret, whatever path or line its strings name", true),
    (error) => check("no reading tool answers a marked secret, whatever path or line its strings name", false, error.message),
  );
  for (const tool of reading)
    for (const place of [...places.slice(0, 4), "keys/config", "notes.txt", "TEAIDE_MARK"]) {
      const answer = await request("tools/call", { name: tool.name, arguments: filled(tool.inputSchema, place, false) }, 15000);
      const found = leaked(answer);
      if (found) check(`${tool.name} with ${place} keeps the mark to itself`, false, found + " in " + JSON.stringify(answer).slice(Math.max(0, JSON.stringify(answer).indexOf(found) - 400)));
    }
  check("every reading tool, each with the first places, keeps every mark to itself", failed === 0);
} finally {
  child.kill("SIGTERM");
  try {
    execFileSync(core, ["close", repo], { env, encoding: "utf8", timeout: 20000 });
  } catch {}
}
process.exit(failed ? 1 : 0);
