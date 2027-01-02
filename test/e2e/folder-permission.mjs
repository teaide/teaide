// A search that needs a folder opened asks in the chat it runs in. A chat deleted while it asked leaves nobody waiting:
// the next chat asks for itself, and a yes said in one chat lets every chat that waits for that folder go on.
// Replay only, a scratch home.
// Usage: node folder-permission.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-permission-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "home");
const apart = join(scratch, "apart");
const env = {
  ...process.env,
  HOME: home,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: home,
  TEAIDE_PROJECT_APPROVABLE_ROOTS: apart,
  TEAIDE_PROJECTS: join(home, "Work"),
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
const alpha = join(home, "alpha");
for (const folder of [join(alpha, ".teaide"), join(apart, "lonely")]) mkdirSync(folder, { recursive: true });
for (const folder of [alpha, join(apart, "lonely")]) execFileSync("git", ["-C", folder, "init", "-b", "main"], { stdio: "ignore" });

const look = ["Looking for lonely.", "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "import Node", "", "", "main : Task String String", "main =",
  '    Node.findProject { name = "lonely" } Node.findProjectOptions', '        |> mapErr (\\_ -> "the search failed")', "```"];
const chats = { deleted: "Where is the lonely project?", waiting: "Which folder holds the lonely project?", answering: "What is the path of the lonely project?" };
const found = (words) => `Found it for: ${words}`;
const replay = join(scratch, "replay.json");
writeFileSync(replay, JSON.stringify({ questions: Object.values(chats).map((question) => ({ question, turns: [{ reply: look }, { reply: [found(question)] }] })) }));
writeFileSync(join(alpha, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));

let browser;
try {
  const url = new URL(JSON.parse(invoke(["open", alpha, "--json"])).project.url);
  url.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.goto(url.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  const message = page.locator("#ch-say");
  const thread = page.locator(".ch-thread");
  const card = thread.locator('[aria-label="Find projects in a folder"]');
  const ask = async (words) => {
    await page.locator("[data-chat-new]").click();
    await message.fill(words);
    await message.press("Enter");
    await thread.getByText(words, { exact: true }).waitFor();
    await card.waitFor({ timeout: 15000 });
    assert.match(await card.innerText(), /under .*apart for this session/);
  };
  const shown = async (words) => {
    await page.locator("[data-chat]").filter({ hasText: words }).first().click();
    await thread.getByText(words, { exact: true }).waitFor();
  };

  await ask(chats.deleted);
  await page.getByRole("button", { name: `Delete ${chats.deleted}`, exact: true }).click();
  await page.getByRole("button", { name: "Stop and delete", exact: true }).click({ timeout: 15000 });
  await page.locator("[data-chat]").filter({ hasText: chats.deleted }).waitFor({ state: "detached", timeout: 15000 });
  await ask(chats.waiting);
  console.log("A chat deleted while it asked leaves nobody waiting: the next chat shows its own question.");

  await ask(chats.answering);
  if (screenshots) await page.screenshot({ path: join(screenshots, "permission-1440.png") });
  await card.getByRole("button", { name: "Allow search", exact: true }).click();
  await thread.getByText(found(chats.answering), { exact: true }).waitFor({ timeout: 15000 });
  await shown(chats.waiting);
  await thread.getByText(found(chats.waiting), { exact: true }).waitFor({ timeout: 15000 });
  assert.equal(await card.count(), 0);
  console.log("A yes in one chat lets the other one that waits for the same folder go on, and takes its question away.");

  const text = readFileSync(join(env.TEAIDE_HOME, "launcher", ".teaide/log/events.jsonl"), "utf8") + readFileSync(join(alpha, ".teaide/log/events.jsonl"), "utf8");
  const events = text.trim().split("\n").map((line) => JSON.parse(line));
  const asked = events.filter((event) => event.kind === "capability.asked").map((event) => event.payload.ask);
  assert.equal(asked.length, 3);
  for (const ask of asked.slice(1)) assert.equal(events.filter((event) => event.kind === "capability.answered" && event.payload.ask === ask).length, 1);
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
