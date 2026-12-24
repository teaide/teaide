// Grooming a task: the person picks a second model in the model menu, both draft the task without seeing each other,
// the person decides what is theirs, and the task starts only when they say so. Also: Stop, own words instead of the
// options, the agent's offer with Start now, and words that ask for a groom. The two models are a fake
// OpenAI-compatible endpoint and a fake Codex app server; scratch homes, no network. At 1440 and at 390.
// Usage: node groom.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";
import { startOpenai, writeCodex } from "./fake-models.mjs";

const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const core = join(build, "core/bin/main.exe");
const json = (value) => ["```json", JSON.stringify(value), "```"].join("\n");
const task = "I want to sign in to an SSH host with a password";
const own = "Never keep it, and leave one-time codes for later.";
const drafts = { qwen: "DRAFT-OF-QWEN: ask for the password in the sheet.", codex: "DRAFT-OF-CODEX: hand it to ssh." };
const talk = {
  agreed: "We agree on most of it: ask for the password in the Connect sheet, hand it to ssh, keep it out of every log. **Two things are yours to decide.**",
  questions: [
    { question: "Should TeaIDE remember the password?", options: [
      { title: "Yes, in the Keychain", reason: "Laptops drop SSH often, and typing it each time gets old.", by: ["two"] },
      { title: "No, ask every time", reason: "Nothing to leak. Whoever signs in daily should use a key.", by: ["one"] },
    ] },
    { question: "What about hosts that also ask for a one-time code?", options: [
      { title: "Leave them for later", reason: "It needs a second prompt. Say so in the sheet for now.", by: ["one", "two"] },
      { title: "Do them in this task", reason: "A bigger task, but company hosts would work at once.", by: [] },
    ] },
  ],
  settled: [
    [{ by: "two", text: "A password saved too early locks the person out." }, { by: "one", text: "Right. It counts only after ssh signs in with it." }],
    [{ by: "two", text: "ssh runs with `BatchMode=yes` in `src/ssh.ml:2`, so it never asks." }, { by: "one", text: "Added as the first step." }],
  ],
};
const written = {
  title: "Sign in to an SSH host with a password",
  goal: "A host that takes no key asks for its password in TeaIDE and connects.",
  within: ["A password field in the Connect sheet", "A wrong password says so and asks again"],
  without: ["One-time codes", "Making a key for the person"],
  steps: [{ text: "Let ssh ask for a password", path: "src/ssh.ml", line: 2 }, { text: "The field and its errors", path: "src/sheet.ml" }],
  done_when: ["A host with only a password opens its folders", "The password is in no log, chat or process list"],
};
const offer = "Rework how passwords are kept everywhere";
const offered = "This one reaches further than it looks. Codex and I can think it through first, or I start now.";
const refusedTask = "Give the sheet a window of its own";
const byWords = "Groom it with Codex: rename the sheet";
const call = (calledFor, wire, partner) => ({
  elm: `Node.groomTask { calledFor = Node.${calledFor} } ${partner ? `{ partner = Just "${partner}" }` : "Node.groomTaskOptions"}`,
  imports: ["Node"],
  mcp: ["node__groom_task", { called_for: wire, ...(partner ? { partner } : {}) }],
});
const scenario = {
  asks: [
    { words: refusedTask, calls: [], say: drafts.codex, wait: 8000 },
    { words: "Two models thought the person's task through", calls: [], say: json(written) },
    { words: "Two models drafted the person's task apart", calls: [], say: json(talk) },
    { words: "You are qwen3-coder.", calls: [], say: drafts.qwen },
    { words: "You are Codex.", calls: [], say: drafts.codex },
    { words: "Start this task now and carry it through", calls: [], say: "On it. First I let ssh ask for a password." },
    { words: "Start now, without a second model", calls: [], say: "Starting right away." },
    { words: byWords, calls: [call("Person", "person", "codex")], say: "I'll think it through with Codex." },
    { words: offer, calls: [call("Agent", "agent")], say: offered },
  ],
  plans: [],
};

let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${ok || !detail ? "" : " — " + String(detail).slice(0, 700)}`);
};

const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-groom-")));
const home = join(scratch, "state");
const fakes = join(scratch, "bin");
const project = join(scratch, "alpha");
for (const folder of [fakes, join(project, "src"), join(project, ".teaide")]) mkdirSync(folder, { recursive: true, mode: 0o700 });
if (screenshots) mkdirSync(screenshots, { recursive: true });
const scenarioFile = join(scratch, "scenario.json");
writeFileSync(scenarioFile, JSON.stringify(scenario));
writeCodex(fakes, scenarioFile);
const heard = [];
let gate = Promise.resolve();
let open = () => {};
const shut = () => (gate = new Promise((free) => (open = free)));
const textOf = (request) => request.body.messages.map((message) => (typeof message.content === "string" ? message.content : message.content.map((part) => part.text ?? "").join(""))).join("\n\n");
const openai = await startOpenai(scenario, (request) => heard.push(textOf(request)), (prompt) => (prompt.includes(refusedTask) ? { status: 401, message: "This key is not taken." } : prompt.includes("You are qwen3-coder.") ? gate : undefined));
const qwen = { provider: "openai", base_url: openai.url, model: "qwen3-coder" };
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ ...qwen, profiles: [["openai_model", { base_url: openai.url, model: "qwen3-coder" }], ["codex_model", { model: "gpt-6-luna", effort: "medium" }]] }));
writeFileSync(join(project, "src/ssh.ml"), "let host = 1\nlet args = [ \"BatchMode=yes\" ]\n");
writeFileSync(join(project, "src/sheet.ml"), "let sheet = ()\n");
const git = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" });
git("init", "-q", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
writeFileSync(join(project, ".gitignore"), ".teaide/\n");
git("add", ".gitignore", "src");
git("commit", "-q", "-m", "Fixture");
const env = {
  ...process.env,
  PATH: fakes + ":" + process.env.PATH,
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_PROJECTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
  OPENAI_API_KEY: "fake-key",
  NO_PROXY: "127.0.0.1,localhost",
  no_proxy: "127.0.0.1,localhost",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });
let browser;
let page;
try {
  const address = new URL(JSON.parse(invoke(["open", project, "--json"])).project.url);
  address.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
  page.setDefaultTimeout(12000);
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  const say = page.locator("#ch-say");
  const thread = page.locator(".ch-thread");
  const press = (name) => thread.getByRole("button", { name, exact: true }).last();
  const shoot = async (name) => {
    if (!screenshots) return;
    for (const [width, height] of [[1440, 900], [390, 844]]) {
      await page.setViewportSize({ width, height });
      await page.waitForTimeout(250);
      await page.screenshot({ path: join(screenshots, `groom-${name}-${width}.png`) });
    }
    await page.setViewportSize({ width: 1440, height: 900 });
  };
  const fresh = async () => {
    await page.getByRole("button", { name: "New chat in alpha", exact: true }).click();
    await say.waitFor();
  };
  const menu = page.getByRole("dialog", { name: "Model for this chat" });

  await fresh();
  await page.locator("#ms-chat").click();
  await menu.waitFor();
  check("the menu offers the other model to think with, and not the one that answers",
    (await menu.getByRole("button", { name: "Codex", exact: true }).count()) === 1 && (await menu.innerText()).includes("Think a task through first, with"), await menu.innerText());
  await menu.getByRole("button", { name: "Codex", exact: true }).click();
  await page.locator("#ms-chat", { hasText: "qwen3-coder and Codex" }).waitFor().catch(() => {});
  check("the chip names both", /qwen3-coder and Codex/.test(await page.locator("#ms-chat").innerText()), await page.locator("#ms-chat").innerText());
  await page.locator("#ms-chat").click();
  await menu.waitFor();
  await page.waitForFunction(() => document.activeElement?.closest(".ms-picker"));
  await shoot("menu");
  await page.keyboard.press("Escape");
  await menu.waitFor({ state: "hidden" });

  shut();
  await say.fill(task);
  await say.press("Enter");
  await thread.getByText("only reading, nothing changes").waitFor();
  await thread.getByText("Codex has its draft").waitFor();
  check("the pair is for one message", !/ and Codex/.test(await page.locator("#ms-chat").innerText()));
  check("its rows are the only word of progress", (await thread.locator('[data-steps="doing"]').count()) === 0, await thread.innerText());
  await shoot("read");
  await press("Stop").click();
  await thread.getByText("Stopped", { exact: true }).waitFor();
  open();
  await page.waitForTimeout(700);
  check("Stop ends it for good", (await thread.getByText("Questions for you").count()) === 0 && (await thread.locator(".gr-q").count()) === 0);

  await fresh();
  await page.locator("#ms-chat").click();
  await menu.getByRole("button", { name: "Codex", exact: true }).click();
  await say.fill(task);
  await say.press("Enter");
  await thread.locator(".gr-q").nth(1).waitFor();
  const seconds = readFileSync(scenarioFile + ".heard.jsonl", "utf8");
  check("each drafts without the other's draft", !seconds.includes("DRAFT-OF-QWEN") && !heard.filter((prompt) => prompt.includes("You are qwen3-coder.")).some((prompt) => prompt.includes("DRAFT-OF-CODEX")));
  check("then the drafts are compared", heard.some((prompt) => prompt.includes(drafts.qwen) && prompt.includes(drafts.codex)));
  check("the talk is folded", !(await thread.getByText("A password saved too early locks the person out.").isVisible()));
  check("the composer takes own words", (await say.getAttribute("placeholder")) === "Or answer in your own words…");
  check("the task waits for every answer", (await press("Write the task").getAttribute("aria-disabled")) === "true");
  await thread.getByRole("radio", { name: /No, ask every time/ }).click();
  await shoot("ask");
  await thread.getByRole("radio", { name: /Leave them for later/ }).click();
  await press("Write the task").click();
  await thread.getByRole("heading", { name: written.title }).waitFor();
  check("the writer hears what the person picked", heard.at(-1).includes("Should TeaIDE remember the password? No, ask every time"), heard.at(-1));
  await shoot("ready");
  check("its files are links", (await thread.locator('.gr-body .ra-file[data-file="src/ssh.ml:2"]').count()) === 1, await thread.innerText());
  await press("Change my answers").click();
  await thread.locator(".gr-q").first().waitFor();
  check("the picks are kept", (await thread.locator('.gr-opt[aria-checked="true"]').count()) === 2);
  await say.fill(own);
  await say.press("Enter");
  await thread.getByRole("heading", { name: written.title }).waitFor();
  check("own words answer the questions", heard.at(-1).includes(own) && heard.at(-1).includes("in their own words"), heard.at(-1));
  check("no code changed before Start", git("status", "--porcelain").trim() === "", git("status", "--porcelain"));
  const asked = heard.length;
  await page.waitForTimeout(700);
  check("nothing runs until Start", heard.length === asked);
  await press("Start").click();
  await thread.getByText("On it. First I let ssh ask for a password.").waitFor();
  check("Start is said as the person's message, once, and the task is not repeated",
    (await thread.getByText("Start the task", { exact: true }).count()) === 1 && (await thread.locator(".gr-body").count()) === 0 && !(await thread.innerText()).includes("## Steps"), await thread.innerText());
  await shoot("started");
  await page.reload();
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.locator(".ch-row[data-chat]").first().click();
  await thread.getByText("On it. First I let ssh ask for a password.").waitFor();
  check("a reload shows the same", (await thread.getByText(`The task "${written.title}" is ready.`).count()) === 1, await thread.innerText());

  await fresh();
  await say.fill(offer);
  await say.press("Enter");
  await thread.getByText(offered).waitFor();
  await press("Groom with Codex").waitFor();
  await shoot("offer");
  await press("Start now").click();
  await thread.getByText("Starting right away.").waitFor();
  check("Start now ends the offer", (await thread.getByRole("button", { name: "Groom with Codex" }).count()) === 0);

  await fresh();
  await say.fill(byWords);
  await say.press("Enter");
  await thread.locator(".gr-q").nth(1).waitFor();
  check("words start it too", true);
  await press("You decide").click();
  await thread.getByRole("heading", { name: written.title }).waitFor();
  check("You decide leaves the questions to the models", heard.at(-1).includes("leaves these to you"), heard.at(-1));

  await fresh();
  await page.locator("#ms-chat").click();
  await menu.getByRole("button", { name: "GPT-6 Luna", exact: true }).click();
  await page.locator("#ms-chat", { hasText: "GPT-6 Luna" }).waitFor();
  if (!(await menu.isVisible())) await page.locator("#ms-chat").click();
  await menu.locator(".ms-pair ~ .ms-option", { hasText: "qwen3-coder" }).click();
  await page.locator("#ms-chat", { hasText: / and qwen3-coder/ }).waitFor();
  await say.fill(refusedTask);
  await say.press("Enter");
  await thread.locator(".ch-broke, .ch-blocked").first().waitFor();
  const refusal = await thread.innerText();
  check("a model that fails is the one named, not the one stopped because of it", !/Codex did not finish|stopped it/i.test(refusal), refusal);
  await shoot("refused");
  check("no page errors", errors.length === 0, errors.join("\n"));
} catch (error) {
  check("the walk goes to its end", false, error.message + "\n" + (await page?.locator(".ch-main").innerText().catch(() => "")));
  if (screenshots) await page?.screenshot({ path: join(screenshots, "groom-failed.png") }).catch(() => {});
} finally {
  await browser?.close();
  openai.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
process.exitCode = failed === 0 ? 0 : 1;
