import "./lifetime.mjs";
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
const tailnet = "https://teaide-e2e.invalid";
const env = {
  ...process.env,
  TEAIDE_ORIGIN: tailnet,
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
const protectedProject = repository("protected-project");
env.TEAIDE_PROJECT_SEARCH_ROOTS = [source, target, unregistered].join(":");
env.TEAIDE_PROJECT_APPROVABLE_ROOTS = protectedProject;
const request = "Open the destination project in this window";
const protectedRequest = "Open the protected project in this window";
const declinedRequest = "Find the protected project";
const conversationSeed = "What is our next step?";
const moveRequest = "Assign this chat to the protected project";
const draft = "Keep the source chat draft";
const editRequest = "Add a greeting helper to lib/greet.ml";
const replay = join(source, ".teaide", "replay.json");
const sessions = JSON.parse(readFileSync(new URL("../../demo/agents/sessions.json", import.meta.url), "utf8"));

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
  questions: [
    { question: conversationSeed, turns: Array.from({ length: 3 }, () => ({ reply: "We can keep the discussion in this chat." })) },
    { question: moveRequest, turns: Array.from({ length: 3 }, () => ({
      reply: program("", [`    Node.moveChat { project = "${protectedProject}" }`, '        |> mapErr (\\_ -> "it did not move")']).join("\n"),
    })) },
  ],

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
  { goal: protectedRequest, planner: [{ reply: find("Looking for protected-project.", "protected-project") }, { reply: open(protectedProject) }, { reply: done("The protected project is open.") }] },
  { goal: declinedRequest, planner: [{ reply: find("Looking for protected-project.", "protected-project") }, { reply: done("Search stopped.") }] },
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
  const targetUrl = new URL(JSON.parse(invoke(["open", target, "--json"])).project.url);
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
  await page.evaluate(() => {
    window.peakStartupIndicators = 0;
    const observer = new MutationObserver(() => {
      window.peakStartupIndicators = Math.max(window.peakStartupIndicators, document.querySelectorAll('.ch-thread [data-steps="doing"]').length);
    });
    observer.observe(document.body, { childList: true, subtree: true });
    window.stopRecordingStartup = () => observer.disconnect();
  });
  await message.fill(request);
  await message.press("Enter");
  await page.getByText(request, { exact: true }).first().waitFor();
  const planning = page.locator(".ch-thread .ch-live").filter({ has: page.getByText("Waiting for the model to plan the request", { exact: true }) });
  await planning.getByRole("timer").filter({ hasText: /^\d+ s$/ }).waitFor();
  assert.equal(await page.locator(".ch-composer").getByRole("button", { name: "Stop", exact: true }).isVisible(), true);
  assert.equal(await page.locator(".ch-composer").getByRole("button", { name: "Send", exact: true }).count(), 0);
  assert.equal(await page.locator(".ch-thread .ch-live button").count(), 0);
  await page.locator(".ch-thread").getByText("Checking the local workspace registry.", { exact: true }).first().waitFor();
  assert.equal(await page.evaluate(() => {
    window.stopRecordingStartup();
    return window.peakStartupIndicators;
  }), 1);
  await message.fill(draft);
  const thread = page.locator(".ch-thread");
  await thread.locator(".ch-act").filter({ hasText: /^Moved to destination\s*main folder$/ }).waitFor({ state: "attached", timeout: 30000 });
  await page.locator(".ch-title .ch-workspace").filter({ hasText: /^destination/ }).waitFor({ timeout: 30000 });
  assert.equal(new URL(page.url()).origin, sourceUrl.origin);
  const moved = await thread.innerText();
  assert.match(moved, /Checking the local workspace registry\./);
  const found = thread.locator(".ch-steps").filter({ has: page.locator(":scope > summary", { hasText: /^(looked for 1 project, .*opened 1 project|Worked for .* steps)/i }) });
  assert.equal(await found.count(), 1);
  await found.locator(":scope > summary").click();
  assert.match(await found.innerText(), /Opened destination/);
  assert.match(moved, /destination is open\./);
  assert.match(await thread.innerText(), /Moved to destination/);
  assert.doesNotMatch(moved, /is open in this window|New chat in|Stay in|Finding where/);
  assert.equal(await page.getByRole("button", { name: "Back to chat", exact: true }).count(), 0);
  assert.equal(await message.inputValue(), draft);
  assert.equal(await page.locator(".ch-list section h2 strong").filter({ hasText: /^destination$/ }).count(), 1);
  await page.locator(".ch-list section").filter({ has: page.locator("h2 strong", { hasText: /^destination$/ }) }).locator("[data-chat]").filter({ hasText: request }).waitFor();
  if (screenshots) await page.screenshot({ path: join(screenshots, "workspace-opened-1440.png") });
  const logged = (folder) => readFileSync(join(folder, ".teaide/log/events.jsonl"), "utf8").trim().split("\n").map(line => JSON.parse(line));
  for (const width of [390, 1440]) {
    const sharing = await browser.newPage({ viewport: { width, height: 900 } });
    const sharingUrl = new URL(sourceUrl);
    sharingUrl.searchParams.set("home-app", "Chats");
    await sharing.goto(sharingUrl.href);
    await sharing.locator("[data-chat]").filter({ hasText: request }).click();
    await sharing.locator(".ch-title .ch-workspace").filter({ hasText: /^destination/ }).waitFor();
    const unsent = sharing.locator("#ch-say:visible, #ch-say-phone:visible");
    await unsent.fill(draft);
    if (width === 1440) {
      await sharing.locator("x-chat-attach [data-attach-files]").setInputFiles({
        name: "draft.txt", mimeType: "text/plain", buffer: Buffer.from("Keep this attachment with the draft."),
      });
      await sharing.getByText("draft.txt", { exact: true }).waitFor();
    }
    await sharing.locator("[data-share]:visible").click();
    const shareFrame = sharing.frameLocator('iframe[title="Project sharing"]');
    const sheet = shareFrame.locator(".hs-sheet-blocks");
    const scope = sheet.locator('[role="radio"][data-pick="All of destination"]');
    await scope.waitFor({ timeout: 30000 });
    await sheet.locator('[role="radio"][data-pick="This chat"][aria-checked="true"]').waitFor();
    assert.equal(await sheet.getByText("All of source", { exact: true }).count(), 0);
    assert.match(await sharing.locator(".ch-title").innerText(), /Open the destination project in this window/);
    if (screenshots) await sharing.screenshot({ path: join(screenshots, `share-moved-chat-${width}.png`), animations: "disabled" });
    if (width === 1440) {
      await scope.click();
      await sheet.locator(".hs-entry-input").fill("Share routing fixture");
      await sheet.locator('[data-press="Create link"]').click();
      const link = sheet.locator(".hs-link-text");
      await link.waitFor();
      assert.equal(new URL(await link.inputValue()).origin, tailnet);
      const invitesFile = folder => join(folder, ".teaide/team/invites.json");
      assert.match(readFileSync(invitesFile(target), "utf8"), /Share routing fixture/);
      assert.throws(() => readFileSync(invitesFile(source), "utf8"), { code: "ENOENT" });
    }
    await sheet.getByRole("button", { name: "Close", exact: true }).click();
    await sharing.locator('iframe[title="Project sharing"]').waitFor({ state: "detached" });
    assert.equal(sharing.url(), sharingUrl.href);
    assert.equal(await unsent.inputValue(), draft);
    if (width === 1440) await sharing.getByText("draft.txt", { exact: true }).waitFor();
    await sharing.close();
  }
  console.log("Share creates links in the moved chat’s project and keeps the source window, draft and attachments.");
  const general = join(env.TEAIDE_HOME, "launcher");
  const ignored = execFileSync("git", ["-C", general, "check-ignore", "--", ".teaide/log/events.jsonl", ".teaide/telemetry/sample.jsonl", ".teaide/core.lock", "note.txt"], { encoding: "utf8" });
  assert.deepEqual(ignored.trim().split("\n"), [".teaide/log/events.jsonl", ".teaide/telemetry/sample.jsonl", ".teaide/core.lock"]);
  const events = logged(general);
  assert.equal(events.filter(event => event.kind === "workspace.suggested").length, 1);
  assert.ok(events.some(event => event.kind === "agent.acted" && event.payload.action[0] === "looked" && event.payload.action[1].found.includes(target)));
  assert.equal(events.some(event => event.kind === "widget.made"), false);
  assert.equal(logged(source).filter(event => event.kind === "goal.created").length, 0);
  console.log("New chat starts in General; once the registered project opens, the fresh chat moves into it with its lines and keeps its draft.");

  await page.locator("[data-chat-new]").click();
  await message.fill(declinedRequest);
  await message.press("Enter");
  const folderPermission = thread.locator(".ch-decision").filter({ hasText: protectedProject });
  await folderPermission.getByRole("button", { name: "Not now", exact: true }).click();
  await thread.getByText("Search stopped.", { exact: true }).waitFor();
  const declinedSearch = logged(general).filter(event => event.kind === "agent.acted" && event.payload.action[0] === "looked").at(-1).payload.action[1];
  assert.deepEqual(declinedSearch.found, []);
  assert.ok(!declinedSearch.within.includes(protectedProject));

  await page.locator("[data-chat-new]").click();
  await message.fill(protectedRequest);
  await message.press("Enter");
  await folderPermission.waitFor();
  assert.equal(await page.locator(".ch-list h2 strong").filter({ hasText: /^protected-project$/ }).count(), 0);
  if (screenshots) {
    await page.screenshot({ path: join(screenshots, "project-search-permission-1440.png"), animations: "disabled" });
    const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
    await phone.goto(sourceUrl.href);
    await phone.locator('[data-dock="view:threads"]:visible').click();
    await phone.locator("[data-chat]").filter({ hasText: protectedRequest }).first().click();
    const phonePermission = phone.locator(".ch-decision").filter({ hasText: protectedProject });
    await phonePermission.scrollIntoViewIfNeeded();
    assert.equal(await phonePermission.getByRole("button", { name: "Allow search", exact: true }).isVisible(), true);
    await phone.screenshot({ path: join(screenshots, "project-search-permission-390.png"), animations: "disabled" });
    await phone.close();
  }
  await folderPermission.getByRole("button", { name: "Allow search", exact: true }).click();
  await thread.getByText("The protected project is open.", { exact: true }).waitFor();
  await page.locator(".ch-title .ch-workspace").filter({ hasText: /^protected-project/ }).waitFor();
  console.log("TeaIDE asks inside General before searching the protected folder and opens the project after the answer.");

  await page.getByRole("button", { name: "New chat in source", exact: true }).click();
  await message.fill(editRequest);
  await message.press("Enter");
  const patch = page.locator('.ch-open[data-opens="diff"][data-file="lib/greet.ml"]');
  await patch.waitFor({ state: "attached", timeout: 60000 });
  const folded = patch.locator("xpath=ancestor::details[contains(concat(' ', @class, ' '), ' ch-steps ')]");
  if ((await folded.count()) > 0 && !(await folded.evaluate((details) => details.open))) await folded.locator(":scope > summary").click();
  if (screenshots) await page.screenshot({ path: join(screenshots, "chat-patch-1440.png") });
  await message.fill("Draft before opening the diff");
  await patch.click();
  await page.locator('.ed-body[aria-label="Diff of lib/greet.ml"]').waitFor();
  await page.getByRole("button", { name: "Back to chat", exact: true }).click();
  await page.locator(".ed").waitFor({ state: "detached" });
  assert.equal(await patch.isVisible(), true);
  assert.equal(await message.inputValue(), "Draft before opening the diff");
  if (screenshots) {
    const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, colorScheme: "dark" });
    await phone.goto(sourceUrl.href);
    await phone.locator('[data-dock="view:threads"]:visible').click();
    await phone.locator("[data-chat]").filter({ hasText: editRequest }).click();
    await phone.locator('.ch-open[data-opens="diff"][data-file="lib/greet.ml"]').scrollIntoViewIfNeeded();
    await phone.screenshot({ path: join(screenshots, "chat-patch-390.png"), animations: "disabled" });
    await phone.close();
  }
  console.log("A staged agent edit opens its diff in the editor beside the chat; Back to chat closes it and keeps the draft.");
  const group = page.locator(".ch-list section").filter({ hasText: editRequest }).first();
  assert.equal(await group.locator("h2 strong").innerText(), "source");
  await page.locator("[data-chat-new]").click();
  await message.fill(request);
  await message.press("Enter");
  await page.locator(".ch-composer").getByRole("button", { name: "Stop", exact: true }).click();
  await page.locator(".ch-thread").getByText("Request stopped.", { exact: true }).waitFor();

  const back = page.getByRole("button", { name: "Back to chat", exact: true });
  const openedFrom = async (words, name) => {
    await message.fill(words);
    await message.press("Enter");
    await back.waitFor({ timeout: 30000 });
    await page.locator(".ch-title .ch-workspace").filter({ hasText: new RegExp("^" + name) }).waitFor();
    await thread.getByText("Opened " + name + ". Ask a question about this workspace or start work here.", { exact: true }).waitFor();
    assert.equal(await message.inputValue(), "");
    assert.equal(await page.locator(".ch-list section h2 strong").filter({ hasText: new RegExp("^" + name + "$") }).count(), 1);
    if (screenshots && name === "destination") await page.screenshot({ path: join(screenshots, "workspace-open-1440.png") });
    await back.click();
    await thread.getByText(words, { exact: true }).waitFor();
    await page.locator(".ch-title .ch-workspace").filter({ hasText: /^Without a workspace/ }).waitFor();
    const steps = thread.locator(".ch-steps").last();
    assert.match(await steps.locator(":scope > summary").innerText(), /^(Looked for 1 project|Worked for .* steps)/);
    await steps.locator(":scope > summary").click();
    assert.match(await steps.innerText(), new RegExp("found .*" + name));
    assert.equal(new URL(page.url()).origin, sourceUrl.origin);
  };
  await openedFrom(openDirect, "destination");
  await openedFrom(openUnregistered, "unregistered");
  console.log("A chat with history stays where it is: the opened project gets a new chat in this window, and Back to chat returns.");
  await message.fill(openMissing);
  await message.press("Enter");
  await page.locator(".ch-thread .ch-decision").getByText(missing, { exact: true }).waitFor({ timeout: 30000 });
  assert.equal(await page.getByRole("button", { name: "Open folder", exact: true }).count(), 0);
  assert.equal(await page.locator(".ch-thread").getByText("Workspace not found", { exact: true }).count(), 0);
  const directEvents = logged(general);
  for (const [text, opened] of [[openDirect, target], [openUnregistered, unregistered], [openMissing, null]]) {
    const goal = directEvents.find(event => event.kind === "goal.created" && event.payload.text === text)?.payload.goal;
    assert.ok(goal);
    const suggested = directEvents.filter(event => event.kind === "workspace.suggested" && event.payload.goal === goal).map(event => event.payload.direct);
    assert.deepEqual(suggested, opened ? [opened] : []);
  }
  console.log("Words that open a project start the model's search in this window: found ones open, a missing one is asked about in words.");

  await page.locator("[data-chat-new]").click();
  await message.fill(conversationSeed);
  await message.press("Enter");
  await thread.getByText("We can keep the discussion in this chat.", { exact: true }).waitFor();
  await message.fill(moveRequest);
  await message.press("Enter");
  await page.locator(".ch-title .ch-workspace").filter({ hasText: /^protected-project/ }).waitFor();
  await thread.getByText(conversationSeed, { exact: true }).waitFor();
  assert.ok(logged(general).some(event => event.kind === "chat.moved" && event.payload.into === protectedProject && event.payload.by === "model"));
  console.log("An existing General chat and its history move to the folder approved for project discovery.");

  writeFileSync(join(general, ".teaide", "model.json"), JSON.stringify({ provider: "command", command: "/usr/bin/false" }));
  await page.locator("[data-chat-new]").click();
  const generalRequest = "открой проект sqlgg";
  await message.fill(generalRequest);
  await message.press("Enter");
  const generalTrust = page.getByRole("region", { name: "Run code from General" });
  await generalTrust.waitFor({ timeout: 15000 });
  assert.ok((await generalTrust.innerText()).includes(general));
  await generalTrust.getByRole("button", { name: "Allow running code in General" }).click();
  await generalTrust.waitFor({ state: "hidden" });
  await thread.getByText(generalRequest, { exact: true }).waitFor();
  await page.locator('.ch-row.ch-on[data-standing="failed"]').waitFor();
  assert.equal(await page.getByRole("region", { name: /Run code from/ }).count(), 0);
  console.log("A new General chat reviews and grants only General's permission, then resumes the same message once.");

  await page.locator("[data-chat-new]").click();
  await page.locator("#ms-chat").click();
  await page.getByRole("dialog", { name: "Model for this chat" }).getByRole("button", { name: "Project model settings" }).click();
  const modelSettings = page.getByRole("dialog", { name: "Model", exact: true });
  await modelSettings.getByRole("radio", { name: /^Codex/ }).check();
  await modelSettings.getByRole("button", { name: "Save project default" }).click();
  await modelSettings.waitFor({ state: "hidden" });
  assert.equal(JSON.parse(readFileSync(join(general, ".teaide", "model.json"), "utf8")).provider, "codex");
  assert.equal(JSON.parse(readFileSync(join(source, ".teaide", "model.json"), "utf8")).provider, "replay");
  console.log("Saving the model from General changes General's provider and leaves the window project's default intact.");
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
