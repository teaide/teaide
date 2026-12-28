import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";
import { mcpClient } from "./fake-models.mjs";
import { start, stop } from "./harness.mjs";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const project = realpathSync(mkdtempSync(join(tmpdir(), "teaide-model-settings-")));
const newChatHere = (on) => on.getByRole("button", { name: "New chat in " + basename(project), exact: true }).click();
const providers = mkdtempSync(join(tmpdir(), "teaide-model-providers-"));
writeFileSync(join(providers, "codex"), `#!/usr/bin/env node
const { createInterface } = require("node:readline");
if (!process.argv.includes("app-server")) process.exit(2);
if (process.cwd() !== process.env.TEAIDE_TEST_PROJECT) process.exit(3);
${mcpClient}
let tools;
const threadId = "fixture-thread";
const turnId = "fixture-turn";
const send = event => process.stdout.write(JSON.stringify(event) + "\\n");
const notify = (method, params) => send({ method, params: { threadId, turnId, ...params } });
createInterface({ input: process.stdin }).on("line", async line => {
  const { id, method, params } = JSON.parse(line);
  const reply = result => send({ id, result });
  switch (method) {
    case "initialize":
      reply({});
      break;
    case "config/read":
      reply({ config: { mcp_servers: {} }, origins: {} });
      break;
    case "thread/start":
      if (params.cwd !== process.cwd() || params.sandbox !== "read-only" || !["never", "on-request"].includes(params.approvalPolicy) || params.config?.web_search !== "disabled") process.exit(4);
      tools = params.config.mcp_servers.teaide;
      reply({ thread: { id: threadId } });
      break;
    case "thread/resume":
      tools = params.config?.mcp_servers?.teaide ?? tools;
      reply({ thread: { id: params.threadId } });
      break;
    case "turn/interrupt":
      reply({});
      break;
    case "turn/start": {
      const prompt = params.input[0].text;
      if (prompt.includes("without choosing a project")) {
        const fence = String.fromCharCode(96, 96, 96);
        reply({ turn: { id: turnId } });
        notify("turn/started", { turn: { id: turnId } });
        notify("item/completed", { item: { type: "agentMessage", text: [fence + "json", JSON.stringify({ chat: "project", project: process.env.TEAIDE_TEST_PROJECT }), fence].join("\\n") } });
        notify("turn/completed", { turn: { id: turnId, status: "completed" } });
        break;
      }
      if (prompt.includes("What is in this picture?")) {
        const picture = params.input.find(part => part.type === "localImage");
        if (!picture || !require("node:fs").existsSync(picture.path)) process.exit(9);
        reply({ turn: { id: turnId } });
        notify("turn/started", { turn: { id: turnId } });
        notify("item/agentMessage/delta", { itemId: "final", delta: "A small picture." });
        notify("turn/completed", { turn: { id: turnId, status: "completed" } });
        break;
      }
      if (prompt.includes("Проверишь?") && (prompt.includes("Which files are in this project?") || prompt.includes("The project contains README.md."))) {
        process.exit(8);
      }
      const planning = prompt.includes("You are teagent");
      if (tools && !planning && prompt.includes("открой sqlgg в отдельном worktree")) {
        reply({ turn: { id: turnId } });
        notify("turn/started", { turn: { id: turnId } });
        const { results } = await mcpCall(tools, [["node__start_work", { work: "new" }]]);
        if (results[0]?.isError !== false) process.exit(10);
        notify("item/agentMessage/delta", { itemId: "final", delta: "On it." });
        notify("turn/completed", { turn: { id: turnId, status: "completed" } });
        break;
      }
      if (prompt.includes("открой sqlgg в отдельном worktree")) {
        const plan = prompt.includes("The person clarified: Открыть существующий")
          ? { target: "project", no_work: "Выбери существующий worktree в Projects." }
          : { target: "ambiguous", question: "Открыть существующий worktree или создать новый?", options: ["Открыть существующий", "Создать новый"] };
        const publicUpdate = "Проверяю, какой worktree открыть.";
        reply({ turn: { id: turnId } });
        notify("turn/started", { turn: { id: turnId } });
        notify("item/agentMessage/delta", { itemId: "plan", delta: publicUpdate });
        setTimeout(() => {
          const fence = String.fromCharCode(96, 96, 96);
          const text = [publicUpdate, fence + "json", JSON.stringify(plan), fence].join("\\n");
          notify("item/completed", { item: { type: "agentMessage", text } });
          notify("turn/completed", { turn: { id: turnId, status: "completed" } });
        }, 900);
        break;
      }
      const started = () => {
        reply({ turn: { id: turnId } });
        notify("turn/started", { turn: { id: turnId } });
        notify("item/started", { item: { type: "commandExecution", id: "listing", command: "git ls-files" } });
        notify("item/completed", { item: { type: "commandExecution", id: "listing", command: "git ls-files", exitCode: 0, durationMs: 1200, aggregatedOutput: "README.md\\n" } });
        notify("item/reasoning/summaryTextDelta", { itemId: "reasoning", delta: "Hidden reasoning fixture." });
        notify("item/agentMessage/delta", { itemId: "live", delta: "I am checking the project files." });
      };
      if (params.input[0].text.includes("What about early correction?")) setTimeout(started, 1800);
      else started();
      break;
    }
    case "turn/steer":
      if (params.threadId !== threadId || params.expectedTurnId !== turnId || params.input[0].text !== "Focus on the README only.") process.exit(5);
      reply({ turnId });
      notify("item/agentMessage/delta", { itemId: "final", delta: "The project contains README.md." });
      notify("turn/completed", { turn: { id: turnId, status: "completed" } });
      break;
    case "review/start":
      if (params.threadId !== threadId || params.target.type !== "uncommittedChanges" || params.delivery !== "inline") process.exit(6);
      reply({ turn: { id: turnId } });
      notify("turn/started", { turn: { id: turnId } });
      notify("item/completed", { item: { type: "exitedReviewMode", review: "No findings in the working tree." } });
      notify("turn/completed", { turn: { id: turnId, status: "completed" } });
      break;
    default:
      if (id !== undefined) send({ id, error: { code: -32601, message: "The fixture does not know " + method } });
  }
});
`, { mode: 0o755 });
const git = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
git("init", "-b", "main");
writeFileSync(join(project, "README.md"), "# Model settings fixture\n");
git("add", "README.md");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-m", "Create fixture");
const question = "Where is the settings test?";
for (const profile of ["first", "second"]) {
  writeFileSync(join(project, profile + ".json"), JSON.stringify({
    questions: [{
      question,
      turns: [
        { reply: ["Reading the fixture.", "```elm", "module Main exposing (main)", "import Agent exposing (..)", 'main = read "README.md" |> mapErr (\\_ -> "missing file")', "```"],
          wait: profile === "first" ? 5 : 0 },
        { reply: "Reply from " + profile + " Replay." },
      ],
    }],
  }));
}
const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(build, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, PATH: providers + ":" + process.env.PATH, TEAIDE_TEST_PROJECT: project },
});
const address = await new Promise((found, failed) => {
  child.once("exit", code => failed(new Error("TeaIDE exited with " + code)));
  createInterface({ input: child.stdout }).on("line", line => {
    if (line.startsWith("TeaIDE: ")) found(new URL(line.slice(8)));
  });
});
address.searchParams.set("workspace", "home");
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const view = async (width, platform, beforeOpen) => {
  const page = await browser.newPage({ viewport: { width, height: width === 390 ? 844 : 900 }, colorScheme: "dark", reducedMotion: "reduce" });
  page.on("pageerror", error => errors.push(error.message));
  if (platform) {
    await page.addInitScript(value => Object.defineProperty(navigator, "platform", { get: () => value }), platform);
  }
  if (beforeOpen) await beforeOpen(page);
  await page.goto(address.href);
  return page;
};
const shoot = async (page, name) => {
  if (!shots) return;
  mkdirSync(shots, { recursive: true });
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: join(shots, name + ".png") });
};
const waitForValue = (page, selector, value) => page.waitForFunction(
  ({ selector, value }) => document.querySelector(selector)?.value === value,
  { selector, value },
);
const checkCodexFields = async (page, width) => {
  await page.getByRole("radio", { name: /^Codex/ }).check();
  await page.getByLabel("Reasoning effort").focus();
  const insets = await page.locator(".ms-field select").evaluateAll(selects => selects.map(select => {
    const field = select.getBoundingClientRect();
    const glyph = select.nextElementSibling.getBoundingClientRect();
    return [Math.round(field.right - glyph.right), Math.round(glyph.width), Math.round(field.height)];
  }));
  assert.deepEqual(insets, [[12, 16, 48], [12, 16, 48]]);
  await shoot(page, `codex-settings-${width}`);
};
const checkBlocker = page => page.evaluate(() => {
  const panel = document.querySelector(".ch-blocked");
  const field = [...document.querySelectorAll(".ch-say")].find(element => element.getBoundingClientRect().width);
  const chip = document.querySelector("#ms-chat");
  const rectangle = element => element.getBoundingClientRect();
  return [
    rectangle(panel).left === rectangle(field).left,
    rectangle(panel.querySelector(".ch-blocked-title")).left === rectangle(field).left + parseFloat(getComputedStyle(field).paddingLeft),
    rectangle(field).top > rectangle(panel).bottom,
    rectangle(chip).top - rectangle(field).bottom,
  ];
});
const saveReplay = async (page, script) => {
  await page.getByRole("radio", { name: /Replay/ }).check();
  await page.getByLabel("Replay file").fill(script);
  await page.getByRole("button", { name: "Save project default" }).click();
  await page.getByRole("dialog", { name: "Model", exact: true }).waitFor({ state: "hidden" });
};
const changeModel = async page => {
  const search = page.locator("#file-search");
  await search.fill(">Change model");
  await search.press("Enter");
};

try {
  const legacyModelReplies = new Set(["model.settings_read", "model.configured"]);
  const page = await view(1440, "MacIntel", page => page.routeWebSocket(/\/ws\?/, socket => {
    const core = socket.connectToServer();
    core.onMessage(message => {
      const frame = JSON.parse(message.toString());
      if (legacyModelReplies.has(frame.reply?.kind)) {
        delete frame.reply.payload.actions;
        socket.send(JSON.stringify(frame));
      } else {
        socket.send(message);
      }
    });
  }));
  const homeDraft = page.locator("#hs-ask-top");
  await homeDraft.fill("Keep the Home draft.");
  await page.locator("#ms-home-top").click();
  await page.getByRole("heading", { name: "Model", exact: true }).waitFor();
  await page.getByRole("button", { name: "Cancel" }).click();
  assert.equal(await homeDraft.inputValue(), "Keep the Home draft.");

  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await newChatHere(page);
  const draft = page.locator("#ch-say");
  await draft.fill(question);
  await draft.press("Enter");
  await page.getByRole("alert", { name: "No model yet" }).waitFor();
  assert.deepEqual(await checkBlocker(page), [true, true, true, 4]);
  await shoot(page, "blocked-1440");
  const unconfigured = await view(390);
  await unconfigured.locator('.hs-tray [data-dock="view:threads"]').click();
  await newChatHere(unconfigured);
  await unconfigured.locator("#ch-say-phone").fill(question);
  await unconfigured.locator("#ch-say-phone").press("Enter");
  await unconfigured.getByRole("alert", { name: "No model yet" }).waitFor();
  assert.deepEqual(await checkBlocker(unconfigured), [true, true, true, 10]);
  await shoot(unconfigured, "blocked-390");
  await unconfigured.getByRole("button", { name: "Set up a model" }).click();
  await unconfigured.getByRole("heading", { name: "Model", exact: true }).waitFor();
  await checkCodexFields(unconfigured, 390);
  await shoot(unconfigured, "settings-390");
  await unconfigured.close();
  await page.getByRole("button", { name: "Set up a model" }).click();
  await page.getByRole("heading", { name: "Model", exact: true }).waitFor();
  await checkCodexFields(page, 1440);
  await shoot(page, "settings-1440");
  assert.deepEqual(await page.locator(".ms-group-head h3").allTextContents(), ["With a key", "Your own agent", "For tests", "Voice"]);
  const keyed = await view(1440);
  await keyed.locator("#ms-home-top").click();
  await keyed.getByRole("heading", { name: "Model", exact: true }).waitFor();
  await keyed.getByRole("radio", { name: /^Any command/ }).check();
  assert.equal(await keyed.getByLabel("Command", { exact: true }).inputValue(), "ollama run qwen3-coder:30b");
  await keyed.getByRole("radio", { name: /^OpenRouter/ }).check();
  await keyed.getByLabel("OpenRouter API key").fill("sk-or-fixture");
  await keyed.locator("#ms-model").selectOption("qwen/qwen3-coder");
  await shoot(keyed, "openrouter-1440");
  await keyed.getByRole("button", { name: "Save project default" }).click();
  await keyed.getByRole("dialog", { name: "Model", exact: true }).waitFor({ state: "hidden" });
  const branded = JSON.parse(readFileSync(join(project, ".teaide", "model.json"), "utf8"));
  assert.deepEqual([branded.provider, branded.brand, branded.model, branded.base_url], ["openai", "openrouter", "qwen/qwen3-coder", undefined]);
  await keyed.locator("#ms-home-top").click();
  await keyed.getByRole("radio", { name: /^OpenRouter/ }).check();
  assert.equal(await keyed.getByLabel("OpenRouter API key").getAttribute("placeholder"), "Key already set");
  await keyed.close();
  await saveReplay(page, "first.json");
  legacyModelReplies.clear();
  await waitForValue(page, "#ch-say", question);
  await draft.press("Enter");
  await page.locator('.ch-thread [data-steps="doing"] strong').getByText(/Waiting for the model/).waitFor();
  await page.getByText("Reply from first Replay.", { exact: true }).first().waitFor();
  assert.deepEqual(await page.locator('.ch-thread [data-steps="done"] li').evaluateAll((rows) => rows.filter((row) => !/^Read \S/.test(row.textContent))), []);

  await draft.fill("Keep the first chat draft.");
  await page.locator("#ms-chat").click();
  const picker = page.getByRole("dialog", { name: "Model for this chat" });
  await picker.waitFor();
  await shoot(page, "picker-1440");
  await picker.getByRole("button", { name: "Replay", exact: true }).click();
  await page.getByText("This chat", { exact: true }).waitFor();
  await waitForValue(page, "#ch-say", "Keep the first chat draft.");
  await page.locator("#ms-chat").click();
  await picker.getByRole("button", { name: "Project model settings" }).click();
  await saveReplay(page, "second.json");

  await newChatHere(page);
  await draft.fill(question);
  await draft.press("Enter");
  await page.getByText("Reply from second Replay.", { exact: true }).first().waitFor();
  const chats = page.locator(".ch-list section").filter({ has: page.locator("h2 strong", { hasText: new RegExp("^" + basename(project) + "$") }) }).locator('.ch-row[data-chat^="thread:"]');
  assert.equal(await chats.count(), 2);
  await chats.last().click();
  await waitForValue(page, "#ch-say", "Keep the first chat draft.");
  await page.getByText("This chat", { exact: true }).waitFor();

  await draft.fill(question);
  await draft.press("Enter");
  await page.locator('.ch-row.ch-on[data-standing="working"]').waitFor();
  await page.locator("#ms-chat").click();
  await picker.getByRole("button", { name: /Project default/ }).click();
  await page.locator("#ms-chat").getByText("Project default", { exact: true }).waitFor();
  await page.locator(".ch-thread").getByText("Reply from second Replay.", { exact: true }).waitFor();

  const windows = await view(1440, "Win32");
  await windows.locator('.hs-dock [data-dock="view:explorer"]').click();
  await windows.locator(".hs-appbar").getByRole("button", { name: /Search\s*Ctrl\+K/ }).waitFor();
  await windows.keyboard.press("Control+k");
  await changeModel(windows);
  const globalProject = windows.getByRole("dialog", { name: "Project default" });
  await globalProject.waitFor();
  assert.equal(await globalProject.getByRole("button", { name: /Current chat/ }).count(), 0);
  await windows.keyboard.press("Escape");
  await globalProject.waitFor({ state: "hidden" });
  await windows.getByRole("button", { name: "Home", exact: true }).click();
  await windows.locator(".hs-dock").waitFor();
  await windows.close();

  await page.locator('.hs-appbar [data-start-home]').click();
  await page.locator('.hs-dock [data-dock="view:explorer"]').click();
  await page.locator('.hs-appbar [data-start-home]').click();
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await chats.last().click();
  await page.locator('[data-start-switch]').click();
  await page.locator('.hs-switcher [data-switch="view:explorer"]').click();
  const bar = page.locator(".hs-appbar");
  await bar.getByRole("button", { name: /Search/ }).waitFor();
  await page.waitForFunction(() => {
    const box = document.querySelector(".hs-appbar h1")?.getBoundingClientRect();
    return box && Math.abs(box.x + box.width / 2 - innerWidth / 2) < 1;
  });
  await shoot(page, "editor-1440");
  await page.keyboard.press("Meta+k");
  await changeModel(page);
  const scope = page.getByRole("dialog", { name: "Change model" });
  await scope.waitFor();
  await shoot(page, "quick-scope-1440");
  await page.waitForFunction(() => document.activeElement?.id === "ms-quick-title");
  await page.keyboard.press("ArrowDown");
  assert.match(await page.locator(":focus").innerText(), /Current chat/);
  await page.keyboard.press("Enter");
  const quickChat = page.getByRole("dialog", { name: "Model for this chat" });
  await quickChat.getByRole("button", { name: /‹ Back/ }).click();
  await scope.getByRole("button", { name: /Current chat/ }).click();
  await quickChat.getByRole("button", { name: "Replay Replay" }).click();
  await quickChat.waitFor({ state: "hidden" });
  assert.equal(await page.locator(".hs-appbar-title").innerText(), "Editor");

  const phone = await view(390);
  await phone.locator("#ms-home-top").click();
  await phone.getByRole("heading", { name: "Model", exact: true }).waitFor();
  await phone.getByRole("button", { name: "Cancel" }).click();
  await phone.locator('.hs-tray [data-dock="view:explorer"]').click();
  await phone.locator(".hs-indicator").click();
  await phone.locator('.hs-tray [data-dock="view:threads"]').click();
  await phone.locator('.ch-row[data-chat^="thread:"]').first().click();
  await phone.locator("#ms-chat").click();
  await phone.getByRole("dialog", { name: "Model for this chat" }).waitFor();
  await shoot(phone, "picker-390");
  await phone.keyboard.press("Escape");
  await phone.locator(".hs-indicator").dispatchEvent("hold");
  await phone.locator('.hs-switcher [data-switch="view:explorer"]').click();
  await phone.locator(".hs-indicator").dispatchEvent("hold");
  await phone.getByRole("dialog", { name: "Switch apps" }).getByRole("button", { name: "Search" }).click();
  await changeModel(phone);
  await phone.getByRole("dialog", { name: "Change model" }).getByRole("button", { name: /Current chat/ }).click();
  const phoneQuick = phone.getByRole("dialog", { name: "Model for this chat" });
  await phoneQuick.waitFor();
  await shoot(phone, "quick-models-390");
  await phoneQuick.getByRole("button", { name: /Use project default/ }).click();
  await phoneQuick.waitFor({ state: "hidden" });
  await phone.locator(".hs-indicator").click();
  await phone.locator(".hs-tray").waitFor();
  assert.equal(await phone.evaluate(() => document.documentElement.scrollWidth), 390);

  await page.getByRole("button", { name: "Home", exact: true }).click();
  await homeDraft.fill("Make a widget that draws a triangle on a canvas");
  await homeDraft.press("Enter");
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.getByRole("button", { name: /Make a widget that draws a triangle on a canvas/ }).click();
  await page.locator(".ch-thread").getByText(/The replay has no turn for this request/).waitFor();
  await page.locator('.ch-row.ch-on[data-standing="failed"]').waitFor();

  writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "command", command: "/usr/bin/false" }));
  await newChatHere(page);
  const pending = "Which files are in this project?";
  await draft.fill(pending);
  await draft.press("Enter");
  const trust = page.getByRole("region", { name: /^Run code from / });
  await trust.getByText(/model command/).waitFor();
  assert.equal(await page.locator("#trust-folder[open]").count(), 0);
  await shoot(page, "trust-1440");
  await trust.getByRole("button", { name: "Not now" }).click();
  await trust.waitFor({ state: "hidden" });
  await waitForValue(page, "#ch-say", pending);
  await draft.press("Enter");
  await trust.getByRole("button", { name: /^Allow running code in / }).click();
  await trust.waitFor({ state: "hidden" });
  await waitForValue(page, "#ch-say", "");
  await page.locator(".ch-thread .ch-you", { hasText: pending }).waitFor();
  assert.doesNotMatch(await page.locator(".ch-thread").innerText(), /Allowed|✓/);

  writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "codex", model: "gpt-6-luna", effort: "medium" }));
  await page.reload();
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await newChatHere(page);
  await draft.fill("Which files");
  await draft.press("Shift+Enter");
  await draft.pressSequentially("are here?");
  assert.equal(await draft.inputValue(), "Which files\nare here?");
  await draft.fill(pending);
  await draft.press("Enter");
  await trust.getByRole("button", { name: /^Allow running code in / }).click();
  const conversation = page.locator(".ch-thread");
  await conversation.getByText("I am checking the project files.", { exact: true }).waitFor();
  await conversation.locator(".ch-live strong").getByText(/Receiving the model's reply/).waitFor();
  const ran = conversation.locator("details.ch-act", { hasText: "Ran git ls-files" });
  await conversation.locator(".ch-steps").evaluateAll((folds) => folds.forEach((fold) => (fold.open = true)));
  assert.equal(await ran.locator("summary").innerText(), "Ran git ls-files\n1 s");
  await ran.locator("summary").click();
  assert.equal((await ran.locator("pre").innerText()).trim(), "README.md");
  assert.doesNotMatch(await conversation.innerText(), /[◐✓▲✕]/);
  const activity = readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").trim().split("\n").map(line => JSON.parse(line));
  assert.ok(activity.some(event => event.kind === "question.step" && event.payload.description === "Running git ls-files"));
  assert.equal(await conversation.getByText("The project contains README.md.", { exact: true }).count(), 0);
  const correction = "Focus on the README only.";
  await draft.fill(correction);
  await draft.press("Enter");
  const queue = page.getByRole("region", { name: "Message queue" });
  await queue.getByText(correction, { exact: true }).waitFor();
  await waitForValue(page, "#ch-say", "");
  await shoot(page, "send-queued-1440");
  await page.setViewportSize({ width: 390, height: 844 });
  await shoot(page, "send-queued-390");
  await page.setViewportSize({ width: 1440, height: 900 });
  await draft.press("Enter");
  await conversation.getByText(correction, { exact: true }).waitFor();
  await conversation.getByText("The project contains README.md.", { exact: true }).waitFor();
  await queue.waitFor({ state: "hidden" });
  assert.equal(await conversation.getByText(correction, { exact: true }).count(), 1);
  await page.locator('.ch-row.ch-on[data-standing=""]').waitFor();
  assert.equal(await page.locator(".ch-row.ch-on .ch-row-word").innerText(), await page.locator(".ch-workspace .ch-place").innerText(), "The row and the thread say where the chat runs in the same words.");
  assert.equal(await page.locator(".ch-row.ch-on .ch-row-word").innerText(), basename(project) + " · main");
  assert.equal(await conversation.locator('[data-steps="done"]').count(), 0);
  await shoot(page, "ask-answered-1440");

  assert.equal(await conversation.getByText("Hidden reasoning fixture.", { exact: true }).count(), 0);

  await draft.fill("Проверишь?");
  await draft.press("Enter");
  await conversation.getByText("I am checking the project files.", { exact: true }).last().waitFor();
  const stopAnswer = page.locator(".ch-composer").getByRole("button", { name: "Stop", exact: true });
  await stopAnswer.waitFor();
  await shoot(page, "ask-stop-1440");
  await stopAnswer.click();
  await conversation.getByText("Stopped", { exact: true }).waitFor();
  await stopAnswer.waitFor({ state: "hidden" });
  await conversation.getByText("I am checking the project files.", { exact: true }).last().waitFor();
  assert.equal(await conversation.getByText("The project contains README.md.", { exact: true }).count(), 1);

  await page.keyboard.press("Meta+k");
  const command = page.locator("#file-search");
  await command.fill(">Review uncommitted changes");
  await page.locator("#finder").getByText("Review uncommitted changes").waitFor();
  await command.press("Enter");
  await conversation.getByText("No findings in the working tree.", { exact: true }).waitFor();

  await newChatHere(page);
  await page.locator("x-chat-attach [data-attach-files]").setInputFiles({ name: "dot.png", mimeType: "image/png", buffer: Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==", "base64") });
  await page.locator(".ch-thumb x-chat-image img").waitFor();
  await draft.fill("What is in this picture?");
  await draft.press("Enter");
  await conversation.getByText("A small picture.", { exact: true }).waitFor();
  assert.equal(await page.locator(".ch-thumb").count(), 0);
  await page.waitForFunction(() => document.querySelector(".ch-thread .ch-pic img")?.naturalWidth > 0);
  assert.ok(readdirSync(join(project, ".teaide/chat/attachments")).some(file => /^[0-9a-f]{64}\.png$/.test(file)));
  await conversation.locator(".ch-pic button").click();
  await page.locator("dialog.ch-lightbox[open]").waitFor();
  await page.keyboard.press("Escape");
  await page.locator("dialog.ch-lightbox").waitFor({ state: "detached" });
  await newChatHere(page);
  await draft.fill("What about early correction?");
  await draft.press("Enter");
  await conversation.locator(".ch-live strong").getByText(/Waiting for the model/).waitFor();
  await draft.fill(correction);
  await draft.press("Enter");
  const early = queue.getByText(correction, { exact: true });
  const steered = conversation.getByText("The project contains README.md.", { exact: true });
  await early.or(steered).first().waitFor();
  if (await early.isVisible()) await draft.press("Enter");
  await steered.waitFor();
  assert.equal(await conversation.getByText(correction, { exact: true }).count(), 1);
  await page.locator('.ch-row.ch-on[data-standing=""]').waitFor();

  const phoneAsk = await view(390);
  await phoneAsk.locator('.hs-tray [data-dock="view:threads"]').click();
  const phoneAnswered = phoneAsk.locator(".ch-row[data-chat]").filter({ hasText: "What about early correction?" });
  await phoneAnswered.waitFor();
  assert.equal(await phoneAnswered.locator(".ch-row-word").innerText(), basename(project) + " · main");
  await shoot(phoneAsk, "chat-list-390");
  await phoneAnswered.click();
  const phoneThread = phoneAsk.locator(".ch-thread");
  await phoneThread.getByText("The project contains README.md.", { exact: true }).waitFor();
  assert.deepEqual(await phoneThread.locator('[data-steps="done"] li').evaluateAll((rows) => rows.filter((row) => !/^Read \S/.test(row.textContent))), []);
  await shoot(phoneAsk, "ask-answered-390");
  await phoneAsk.getByRole("button", { name: "All chats", exact: true }).click();
  await newChatHere(phoneAsk);
  const phoneDraft = phoneAsk.locator("#ch-say-phone");
  await phoneDraft.fill("What files should I read first?");
  await phoneDraft.press("Enter");
  await waitForValue(phoneAsk, "#ch-say-phone", "");
  await phoneAsk.locator(".ch-thread").getByText("I am checking the project files.", { exact: true }).waitFor();
  const phoneStop = phoneAsk.locator(".ch-composer").getByRole("button", { name: "Stop", exact: true });
  await phoneStop.waitFor();
  const target = await phoneStop.boundingBox();
  assert.ok(target.width >= 44 && target.height >= 44);
  await shoot(phoneAsk, "ask-stop-390");
  await phoneStop.click();
  await phoneAsk.locator(".ch-thread").getByText("Stopped", { exact: true }).waitFor();
  assert.equal(await phoneAsk.locator(".ch-thread").getByText("I am checking the project files.", { exact: true }).count(), 1);
  await phoneAsk.close();

  await newChatHere(page);
  await draft.fill("Пожалуйста, открой sqlgg в отдельном worktree.");
  await draft.press("Enter");
  await conversation.getByText("Проверяю, какой worktree открыть.", { exact: true }).first().waitFor({ state: "attached" });
  const clarification = conversation.getByRole("region", { name: "Decision" });
  await clarification.getByText("Открыть существующий worktree или создать новый?").waitFor();
  assert.deepEqual(await clarification.getByRole("button").allTextContents(), ["Открыть существующий", "Создать новый"]);
  assert.doesNotMatch(await conversation.innerText(), /"target"|The project's code/);
  await clarification.getByRole("button", { name: "Открыть существующий", exact: true }).click();
  await conversation.getByText("Выбери существующий worktree в Projects.", { exact: true }).waitFor();
  assert.doesNotMatch(await conversation.innerText(), /"target"|Writing the widget/);
  assert.deepEqual(errors, []);
  console.log("Project settings, trust, Codex streaming, correction, Stop, native Review, and planning clarification passed.");
} finally {
  await browser.close();
  stop(child);
}
