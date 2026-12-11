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
const program = (said, lines, imports = ["Node"]) => [
  said, "", "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", ...imports.map((name) => "import " + name), "", "",
  "main : Task String String", "main =", ...lines, "```",
];
const find = (said, name) => program(said, [`    Node.findProject { name = "${name}" } Node.findProjectOptions`, '        |> mapErr (\\_ -> "the search failed")']);
const open = (path) => program("Opening it.", [`    Node.openProject { path = "${path}" }`, '        |> mapErr (\\_ -> "it did not open")']);
const done = (said) => ["```json", JSON.stringify({ target: "project", no_work: said }), "```"];
const openDirect = "открой destination поект";
const openUnregistered = "открой проект unregistered";
const openMissing = "открой проект puppetx";
const missing = "I didn't find puppetx on this computer. Where is it? A folder or a link works.";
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
  }, { wait: 3, reply: find("Checking the local workspace registry.", "destination") }, { reply: open(target) }, { reply: done("destination is open.") }],
  },
  { goal: openDirect, planner: [{ reply: find("Looking for destination.", "destination") }, { reply: open(target) }, { reply: done("destination is open.") }] },
  { goal: openUnregistered, planner: [{ reply: find("Looking for unregistered.", "unregistered") }, { reply: open(unregistered) }, { reply: done("unregistered is open.") }] },
  {
    goal: openMissing,
    planner: [
      { reply: find("Looking for puppetx.", "puppetx") },
      { reply: program("Asking.", [`    Node.askPerson { question = "${missing}" }`, '        |> mapErr (\\_ -> "nobody answered")']) },
      { reply: done("Nothing opened.") },
    ],
  }, ...sessions.goals],
}));
writeFileSync(join(source, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));
writeFileSync(join(target, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));
writeFileSync(join(unregistered, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));

let browser;
try {
  invoke(["open", target, "--json"]);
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
  assert.equal(await page.locator(".ch-composer").getByRole("button", { name: "Stop", exact: true }).isVisible(), true);
  assert.equal(await page.locator(".ch-composer").getByRole("button", { name: "Send", exact: true }).count(), 0);
  assert.equal(await page.locator(".ch-thread .ch-live button").count(), 0);
  await message.fill(draft);
  const opened = page.locator(".ch-thread [data-opened]");
  await opened.waitFor({ timeout: 30000 });
  assert.equal(new URL(page.url()).origin, sourceUrl.origin);
  assert.match(await page.locator(".ch-thread").innerText(), /Opened destination/);
  assert.match(await page.locator(".ch-thread").innerText(), /destination is open\./);
  assert.doesNotMatch(await page.locator(".ch-thread").innerText(), /is open in this window/);
  assert.equal(await message.inputValue(), draft);
  assert.equal(await page.locator(".ch-list section h2 strong").filter({ hasText: /^destination$/ }).count(), 1);
  if (screenshots) await page.screenshot({ path: join(screenshots, "workspace-opened-1440.png") });
  await opened.getByRole("button", { name: "New chat in destination", exact: true }).click();
  assert.equal(await message.inputValue(), "");
  await page.locator(".ch-thread").getByText(/Opened destination/).waitFor();
  assert.match(await page.locator(".ch-title .ch-workspace").innerText(), /destination/);
  assert.equal(await page.getByRole("button", { name: "Back to chat", exact: true }).count(), 1);
  if (screenshots) await page.screenshot({ path: join(screenshots, "workspace-open-1440.png") });
  await page.getByRole("button", { name: "Back to chat", exact: true }).click();
  await message.waitFor();
  assert.equal(await message.inputValue(), draft);
  assert.equal(new URL(page.url()).origin, sourceUrl.origin);
  const events = readFileSync(join(source, ".teaide/log/events.jsonl"), "utf8").trim().split("\n").map(line => JSON.parse(line));
  assert.equal(events.filter(event => event.kind === "workspace.suggested").length, 1);
  assert.ok(events.some(event => event.kind === "agent.acted" && event.payload.action.tag === "looked" && event.payload.action.found.includes(target)));
  assert.equal(events.some(event => event.kind === "widget.made"), false);
  console.log("A registered project opens in this window's list and Back restores the source chat and draft.");

  await page.locator("[data-chat-new]").click();
  await message.fill(request);
  await message.press("Enter");
  await page.locator(".ch-thread [data-opened]").waitFor({ timeout: 30000 });
  await page.locator(".ch-thread [data-opened]").getByRole("button", { name: /^Stay in / }).click();
  assert.equal(await page.locator(".ch-thread [data-opened]").count(), 0);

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
  const group = page.locator(".ch-list section").filter({ hasText: request }).first();
  assert.equal(await group.locator("h2 strong").innerText(), "source");
  await page.locator("[data-chat-new]").click();
  await message.fill(request);
  await message.press("Enter");
  await page.locator(".ch-composer").getByRole("button", { name: "Stop", exact: true }).click();
  await page.locator(".ch-thread").getByText("Request stopped.", { exact: true }).waitFor();

  await message.fill(openDirect);
  await message.press("Enter");
  await page.locator(".ch-thread [data-opened]").waitFor({ timeout: 30000 });
  await page.locator(".ch-thread").getByText(openDirect, { exact: true }).waitFor();
  await message.fill(openUnregistered);
  await message.press("Enter");
  await page.locator(".ch-thread").getByText(/Opened unregistered/).waitFor({ timeout: 30000 });
  await page.locator(".ch-list section h2 strong").filter({ hasText: /^unregistered$/ }).waitFor({ timeout: 20000 });
  assert.equal(new URL(page.url()).origin, sourceUrl.origin);
  await page.locator(".ch-thread").getByText(openUnregistered, { exact: true }).waitFor();
  await message.fill(openMissing);
  await message.press("Enter");
  await page.locator(".ch-thread .ch-decision").getByText(missing, { exact: true }).waitFor({ timeout: 30000 });
  assert.equal(await page.getByRole("button", { name: "Open folder", exact: true }).count(), 0);
  assert.equal(await page.locator(".ch-thread").getByText("Workspace not found", { exact: true }).count(), 0);
  const directEvents = readFileSync(join(source, ".teaide/log/events.jsonl"), "utf8").trim().split("\n").map(line => JSON.parse(line));
  for (const [text, opened] of [[openDirect, target], [openUnregistered, unregistered], [openMissing, null]]) {
    const goal = directEvents.find(event => event.kind === "goal.created" && event.payload.text === text)?.payload.goal;
    assert.ok(goal);
    const suggested = directEvents.filter(event => event.kind === "workspace.suggested" && event.payload.goal === goal).map(event => event.payload.direct);
    assert.deepEqual(suggested, opened ? [opened] : []);
  }
  console.log("Words that open a project start the model's search in this window: found ones open, a missing one is asked about in words.");
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
