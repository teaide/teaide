import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-workspace-nav-")));
const core = join(build, "core/bin/main.exe");
const env = {
  ...process.env,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};

const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 25000 });

const repository = (name) => {
  const path = join(scratch, name);
  mkdirSync(path);
  const git = (...args) => execFileSync("git", ["-C", path, ...args], { stdio: "ignore" });
  git("init", "-b", "main");
  git("config", "user.name", "Fixture");
  git("config", "user.email", "fixture@example.invalid");
  writeFileSync(join(path, "README.md"), name + "\n");
  mkdirSync(join(path, "lib"));
  writeFileSync(join(path, "lib", "dune"), "(library (name greetings))\n");
  git("add", "README.md", "lib/dune");
  git("commit", "-m", "Fixture");
  mkdirSync(join(path, ".teaide"));
  return path;
};

const source = repository("source");
const target = repository("destination");
const unregistered = repository("unregistered");
const request = "Open the destination project in this window";
const draft = "Keep the source chat draft";
const editRequest = "Add a greeting helper to lib/greet.ml";
const replay = join(source, ".teaide", "replay.json");
const sessions = JSON.parse(readFileSync(new URL("../../demo/agents/sessions.json", import.meta.url), "utf8"));
const filed = (words) => ({ words, turns: [{ reply: ["```json", JSON.stringify({ chat: "project", project: source }), "```"] }] });
writeFileSync(replay, JSON.stringify({
  filings: [filed(request), filed(editRequest)],
  goals: [{
    goal: request,
    planner: [{
    reply: [
      "```elm",
      "module Main exposing (main)",
      "",
      "import Agent exposing (..)",
      "",
      "main : Task String String",
      "main =",
      '    grep { pattern = "project", glob = "README.md" } |> map (\\_ -> "Ready")',
      "```",
    ],
  }, { wait: 3, reply: [
      "Checking the local workspace registry.",
      "```json",
      '{"target":"navigation","project":"destination","destination":"project"}',
      "```",
    ] }],
  }, ...sessions.goals],
}));
writeFileSync(join(source, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));
writeFileSync(join(target, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));
writeFileSync(join(unregistered, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));

let browser;
try {
  const openedTarget = JSON.parse(invoke(["open", target, "--json"])).project.url;
  const openedSource = JSON.parse(invoke(["open", source, "--json"])).project.url;
  const sourceUrl = new URL(openedSource);
  sourceUrl.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.goto(sourceUrl.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  assert.equal(await page.getByRole("button", { name: "Workspaces", exact: true }).count(), 0);
  await page.locator("[data-chat-new]").click();
  const message = page.locator("#ch-say");
  assert.equal(await page.locator(".ch-title .ch-workspace").innerText(), "Not in a project yet");
  await message.fill(request);
  await message.press("Enter");
  await page.getByText(request, { exact: true }).first().waitFor();
  await page.locator(".ch-thread").getByText("Checking the local workspace registry.", { exact: true }).waitFor();
  assert.equal(await page.getByRole("button", { name: "Stop request", exact: true }).isVisible(), true);
  await message.fill(draft);
  await page.waitForURL(url => url.origin === new URL(openedTarget).origin && url.searchParams.get("from-chat") === "1", { timeout: 30000 });
  await message.waitFor();
  assert.equal(await message.inputValue(), "");
  await page.locator(".ch-thread").getByText(/Opened destination/).waitFor();
  assert.match(await page.locator(".ch-title .ch-workspace").innerText(), /destination/);
  assert.equal(await page.getByRole("button", { name: "Back to chat", exact: true }).count(), 1);
  if (screenshots) await page.screenshot({ path: join(screenshots, "workspace-open-1440.png") });
  await page.getByRole("button", { name: "Back to chat", exact: true }).click();
  await page.waitForURL(url => url.origin === sourceUrl.origin);
  await message.waitFor();
  assert.equal(await message.inputValue(), draft);
  const events = readFileSync(join(source, ".teaide/log/events.jsonl"), "utf8").trim().split("\n").map(line => JSON.parse(line));
  assert.equal(events.filter(event => event.kind === "workspace.suggested").length, 1);
  assert.ok(events.some(event => event.kind === "agent.step" && event.payload.description === "Looking for destination"));
  assert.equal(events.some(event => event.kind === "widget.made"), false);
  console.log("A registered project opens in Chats and Back restores the source chat and draft.");

  await page.getByRole("button", { name: "All chats", exact: true }).click();
  await page.locator("[data-chat-new]").click();
  await message.fill(request);
  await message.press("Enter");
  await page.waitForURL(url => url.origin === new URL(openedTarget).origin && url.searchParams.get("from-chat") === "1", { timeout: 30000 });
  await page.getByRole("button", { name: "Back to chat", exact: true }).click();
  await page.waitForURL(url => url.origin === sourceUrl.origin);

  await page.getByRole("button", { name: "All chats", exact: true }).click();
  await page.locator("[data-chat-new]").click();
  await message.fill(editRequest);
  await message.press("Enter");
  const patch = page.locator('.ch-edit[data-file="lib/greet.ml"]');
  await patch.waitFor({ timeout: 60000 });
  await patch.locator("summary").click();
  assert.equal(await patch.locator("x-diff").count(), 1);
  if (screenshots) await page.screenshot({ path: join(screenshots, "chat-patch-1440.png") });
  await page.setViewportSize({ width: 1440, height: 390 });
  await message.fill("Draft before opening the full diff");
  const openDiff = patch.getByRole("button", { name: "Open full diff", exact: true });
  await openDiff.scrollIntoViewIfNeeded();
  const scroll = page.locator(".ch-scroll");
  const scrollTop = await scroll.evaluate(element => element.scrollTop);
  assert.ok(scrollTop > 0);
  await openDiff.click();
  await page.locator('.hs-appbar[data-app^="tab:doc:review:"]').waitFor();
  await page.getByRole("button", { name: "Back to chat", exact: true }).click();
  await page.locator('.ch-edit[data-file="lib/greet.ml"][open]').waitFor();
  assert.ok(Math.abs(await scroll.evaluate(element => element.scrollTop) - scrollTop) <= 1);
  assert.equal(await message.inputValue(), "Draft before opening the full diff");
  if (screenshots) {
    const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, colorScheme: "dark" });
    await phone.goto(sourceUrl.href);
    await phone.locator('[data-dock="view:threads"]:visible').click();
    await phone.locator("[data-chat]").filter({ hasText: editRequest }).click();
    const phonePatch = phone.locator('.ch-edit[data-file="lib/greet.ml"]');
    await phonePatch.locator("summary").click();
    await phonePatch.getByRole("button", { name: "Open full diff", exact: true }).scrollIntoViewIfNeeded();
    await phone.screenshot({ path: join(screenshots, "chat-patch-390.png"), animations: "disabled" });
    await phone.close();
  }
  console.log("A staged agent edit opens inline and in Review. Back restores the expanded diff and draft.");
  await page.getByRole("button", { name: "All chats", exact: true }).click();
  const group = page.locator(".ch-list section").filter({ hasText: request }).first();
  assert.equal(await group.locator("h2 strong").innerText(), "source");
  await page.locator("[data-chat-new]").click();
  await message.fill(request);
  await message.press("Enter");
  await page.getByRole("button", { name: "Stop request", exact: true }).click();
  await page.locator(".ch-thread").getByText("Request stopped.", { exact: true }).waitFor();

  const openDirect = "открой destination поект";
  await message.fill(openDirect);
  await message.press("Enter");
  await page.waitForURL(url => url.origin === new URL(openedTarget).origin && url.searchParams.get("from-chat") === "1");
  await page.getByRole("button", { name: "Back to chat", exact: true }).click();
  await page.waitForURL(url => url.origin === sourceUrl.origin);
  await page.locator(".ch-thread").getByText(openDirect, { exact: true }).waitFor();
  const openUnregistered = "открой проект unregistered";
  await message.fill(openUnregistered);
  await message.press("Enter");
  await page.waitForURL(url => url.origin !== sourceUrl.origin && url.searchParams.get("from-chat") === "1");
  await page.locator(".ch-thread").getByText(/Opened unregistered/).waitFor();
  await page.getByRole("button", { name: "Back to chat", exact: true }).click();
  await page.waitForURL(url => url.origin === sourceUrl.origin);
  await page.locator(".ch-thread").getByText(openUnregistered, { exact: true }).waitFor();
  await message.fill("открой проект puppetx");
  await message.press("Enter");
  await page.getByRole("button", { name: "Open folder", exact: true }).waitFor();
  await page.locator(".ch-thread").getByText("Workspace not found", { exact: true }).waitFor();
  const directEvents = readFileSync(join(source, ".teaide/log/events.jsonl"), "utf8").trim().split("\n").map(line => JSON.parse(line));
  for (const text of [openDirect, openUnregistered, "открой проект puppetx"]) {
    const goal = directEvents.find(event => event.kind === "goal.created" && event.payload.text === text)?.payload.goal;
    assert.ok(goal);
    assert.ok(directEvents.some(event => event.kind === "workspace.suggested" && event.payload.goal === goal));
    assert.ok(!directEvents.some(event => event.kind === "agent.spawned" && event.payload.goal === goal));
  }
  console.log("Explicit requests open registered and unregistered repositories without starting an agent.");
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
