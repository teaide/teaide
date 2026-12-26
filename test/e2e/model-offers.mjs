// The menu lists what Claude Code and Codex on this machine say they offer, not a list of TeaIDE's own.
import assert from "node:assert/strict";
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-model-offers-")));
const project = join(scratch, "Work", "shop");
const programs = mkdtempSync(join(tmpdir(), "teaide-model-programs-"));
const program = (name, body) =>
  writeFileSync(
    join(programs, name),
    `#!/usr/bin/env node
const say = (line) => process.stdout.write(JSON.stringify(line) + "\\n");
require("node:readline").createInterface({ input: process.stdin }).on("line", (line) => { const asked = JSON.parse(line); ${body} });
`,
    { mode: 0o755 },
  );
program(
  "claude",
  `if (asked.request?.subtype === "initialize") say({ type: "control_response", response: { subtype: "success", request_id: asked.request_id, response: { models: [
    { value: "default", resolvedModel: "claude-opus-9-1", displayName: "Default (recommended)" },
    { value: "opus", resolvedModel: "claude-opus-9-1", displayName: "Opus 9.1" },
    { value: "sonnet", resolvedModel: "claude-sonnet-9", displayName: "Sonnet 9" },
    { value: "claude-opus-8", resolvedModel: "claude-opus-8", displayName: "Opus 8", overflow: true } ] } } });`,
);
program(
  "codex",
  `if (asked.method === "initialize") say({ id: asked.id, result: {} });
   if (asked.method === "model/list") say({ id: asked.id, result: { data: [
    { id: "s", model: "gpt-9-sol", displayName: "GPT-9 Sol", hidden: false, isDefault: false },
    { id: "a", model: "gpt-9-astra", displayName: "GPT-9 Astra", hidden: false, isDefault: true } ], nextCursor: null } });`,
);
mkdirSync(join(project, ".teaide"), { recursive: true });
writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "claude", model: "claude-opus-8" }));

const env = {
  ...process.env,
  PATH: programs + ":" + process.env.PATH,
  HOME: scratch,
  SHELL: "/bin/sh",
  TEAIDE_HOME: join(scratch, "home"),
  TEAIDE_CONFIG: join(scratch, "config"),
  TEAIDE_PROJECTS: join(scratch, "Work"),
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(join(build, "core/bin/main.exe"), args, { env, encoding: "utf8", timeout: 30000 });

let browser;
try {
  const address = new URL(JSON.parse(invoke(["open", project, "--json"])).project.url);
  address.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome" });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  page.setDefaultTimeout(15000);
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.locator("[data-chat-new]").click();
  await page.locator(".ms-chip").first().click();
  const menu = page.getByRole("dialog", { name: "Model for this chat" });
  await menu.getByRole("button", { name: "Claude Opus 9.1" }).waitFor();
  const offered = async () => (await menu.locator(".ms-option").allInnerTexts()).map((words) => words.split("\n")[0].trim());
  assert.deepEqual((await offered()).filter((words) => words.startsWith("Claude")), ["Claude Opus 9.1", "Claude Sonnet 9", "Claude Opus 8"]);
  if (shots) {
    await page.screenshot({ path: join(shots, "model-offers-1440.png") });
    await page.setViewportSize({ width: 390, height: 844 });
    await page.screenshot({ path: join(shots, "model-offers-390.png") });
  }
  console.log("ok   the menu lists the current models Claude Code offers, and the older one this project uses");
} catch (problem) {
  console.log("FAIL " + problem.stack);
  process.exitCode = 1;
} finally {
  await browser?.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
