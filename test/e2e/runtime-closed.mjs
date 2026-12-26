// A chat on the person's own Claude Code that cannot answer says why: a Claude Code that exits names its version and
// shows its own words, one that is not installed is told as such, and once it is put right the same chat goes on.
// The Claude Code is a script that knows only the options of 2.1.59. Scratch home, no network, no model.
// Usage: node runtime-closed.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const core = join(build, "core/bin/main.exe");
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-runtime-closed-")));
const bin = join(scratch, "bin");
const project = join(scratch, "projects", "demo");
const config = join(scratch, "config");
for (const folder of [bin, config, join(project, ".teaide")]) mkdirSync(folder, { recursive: true });
for (const [name, path] of [["node", process.execPath], ["git", execFileSync("/usr/bin/which", ["git"], { encoding: "utf8" }).trim()]]) symlinkSync(path, join(bin, name));
const PATH = `${bin}:/usr/bin:/bin`;
const env = { ...process.env, PATH, TEAIDE_LOGIN_PATH: PATH, TEAIDE_HOME: join(scratch, "state"), TEAIDE_CONFIG: config, XDG_CONFIG_HOME: join(scratch, "xdg"), TEAIDE_PROJECTS: join(scratch, "projects"), TEAIDE_PROJECT_SEARCH_ROOTS: scratch, TEAIDE_TRUST: "yes", TEAIDE_KEYCHAIN: "off" };
const model = JSON.stringify({ provider: "claude", model: "claude-opus-5-5" });
writeFileSync(join(config, "model.json"), model);
writeFileSync(join(project, ".teaide", "model.json"), model);
execFileSync("git", ["-C", project, "init", "-q"]);

const claude = join(bin, "claude");
const written = (body) => {
  writeFileSync(claude, `#!${process.execPath}\nif (process.argv.includes("--version")) { console.log("2.1.59 (Claude Code)"); process.exit(0); }\n${body}`);
  chmodSync(claude, 0o755);
};
const why = "error: the settings file is damaged at line 3";
const failing = `console.error(${JSON.stringify(why)}); process.exit(1);`;
const answering = `
const known = "-p --setting-sources --settings --strict-mcp-config --permission-prompt-tool --tools --mcp-config --allowedTools --model --fallback-model --effort --system-prompt-file --input-format --replay-user-messages --output-format --include-partial-messages --verbose --session-id --resume --fork-session --resume-session-at".split(" ");
const unknown = process.argv.slice(2).find((word) => word.startsWith("--") && !known.includes(word));
if (unknown) { console.error("error: unknown option '" + unknown + "'"); process.exit(1); }
const session = process.argv[process.argv.indexOf("--session-id") + 1];
const say = (line) => console.log(JSON.stringify({ session_id: session, ...line }));
require("node:readline").createInterface({ input: process.stdin }).on("line", (line) => {
  say({ ...JSON.parse(line), isReplay: true });
  say({ type: "assistant", uuid: "19179bd2-a995-42e9-8b56-bc450953ec06", parent_tool_use_id: null, message: { role: "assistant", content: [{ type: "text", text: "Alive and well." }] } });
  say({ type: "result", subtype: "success", is_error: false, result: "Alive and well.", usage: { input_tokens: 1, output_tokens: 1 }, total_cost_usd: 0 });
});`;

let failures = 0;
const check = (name, holds, detail = "") => {
  console.log(`${holds ? "ok   " : "FAIL "} ${name}${holds ? "" : ` — ${detail}`}`);
  if (!holds) failures += 1;
};
written(failing);
const url = new URL(JSON.parse(execFileSync(core, ["open", project, "--json"], { env, encoding: "utf8", timeout: 30000 })).project.url);
url.searchParams.set("workspace", "home");
const browser = await chromium.launch({ channel: "chrome", headless: true });
try {
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  page.setDefaultTimeout(15000);
  await page.goto(url.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.locator("button").filter({ hasText: /New chat/ }).last().click();
  const say = async (words) => {
    await page.locator("#ch-say").fill(words);
    await page.locator("#ch-say").press("Enter");
  };
  const shot = async (name) => {
    if (!shots) return;
    mkdirSync(shots, { recursive: true });
    for (const width of [1440, 390]) {
      await page.setViewportSize({ width, height: 844 });
      await page.waitForTimeout(400);
      await page.screenshot({ path: join(shots, `${name}-${width}.png`) });
    }
    await page.setViewportSize({ width: 1440, height: 900 });
  };
  const notice = page.locator(".ch-blocked").last();
  await say("are you there?");
  await notice.waitFor();
  const closed = await notice.innerText();
  check("the notice names Claude Code and its version", closed.includes("Claude Code 2.1.59 closed before it answered"), closed);
  check("it shows Claude Code's own words", closed.includes(why), closed);
  await shot("closed");
  rmSync(claude);
  await say("and now?");
  await page.locator(".ch-blocked", { hasText: "Claude Code is not installed" }).waitFor().catch(() => {});
  const missing = await notice.innerText();
  check("a Claude Code that is not there is told as not installed", missing.includes("Claude Code is not installed"), missing);
  await shot("missing");
  const refusal = "API Error: 400 " + JSON.stringify({ type: "error", error: { type: "invalid_request_error", message: "Claude Code 2.1.59 does not support this model; version 2.1.280 or newer is required" } });
  written(`
const say = (line) => console.log(JSON.stringify({ session_id: process.argv[process.argv.indexOf("--session-id") + 1], ...line }));
require("node:readline").createInterface({ input: process.stdin }).on("line", (line) => {
  say({ ...JSON.parse(line), isReplay: true });
  say({ type: "assistant", uuid: "19179bd2-a995-42e9-8b56-bc450953ec07", parent_tool_use_id: null, message: { model: "<synthetic>", role: "assistant", content: [{ type: "text", text: ${JSON.stringify(refusal)} }] } });
  say({ type: "result", subtype: "success", is_error: true, result: ${JSON.stringify(refusal)}, usage: { input_tokens: 0, output_tokens: 0 }, total_cost_usd: 0 });
});`);
  await say("is it too old?");
  await page.locator(".ch-blocked", { hasText: "is too old for this model" }).waitFor().catch(() => {});
  const old = await notice.innerText();
  check("a Claude Code too old for the model says both versions", old.includes("Claude Code 2.1.59 is too old for this model") && old.includes("2.1.280 or newer"), old);
  const raw = await page.locator(".ch-main").innerText();
  check("the raw error is nowhere in the chat", !raw.includes("API Error") && !raw.includes("invalid_request_error"), raw);
  await shot("outdated");
  written(answering);
  await say("try again");
  await page.getByText("Alive and well.").first().waitFor().catch(() => {});
  const talk = await page.locator(".ch-main").innerText();
  check("once it is put right, the same chat answers, on a Claude Code as old as 2.1.59", talk.includes("Alive and well."), talk);
} finally {
  await browser.close();
  try { execFileSync(core, ["daemon", "stop"], { env, stdio: "ignore", timeout: 15000 }); } catch {}
}
process.exit(failures === 0 ? 0 : 1);
