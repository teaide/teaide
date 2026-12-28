// The helpers an agent starts in its chat (board G, step=helpers), from Claude Code onto Codex and back: each on its
// model, what each does this moment, its steps, a stop of one while the other goes on, their answers with the agent
// that asked for them, and the same rows after a reload.
// Usage: node helpers.mjs [build dir] [folder for screenshots].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const core = join(resolve(process.argv[2] ?? "../../_build/default"), "core/bin/main.exe");
const shots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-helpers-")));
const bin = join(scratch, "bin"), project = join(scratch, "shop"), go = join(scratch, "go"), heard = join(scratch, "heard");
for (const folder of [bin, go]) mkdirSync(folder);
for (const name of ["claude", "codex"])
  writeFileSync(join(bin, name), `#!/bin/sh\nFAKE_AS=${name} exec '${process.execPath}' '${resolve("fake-helpers.mjs")}' "$@"\n`, { mode: 0o755 });
const env = { ...process.env, FAKE_HEARD: heard, FAKE_GO: go, HOME: scratch, PATH: bin + ":" + process.env.PATH, TEAIDE_HOME: join(scratch, "state"), TEAIDE_CONFIG: join(scratch, "config"), XDG_CONFIG_HOME: join(scratch, "xdg"), TEAIDE_TRUST: "yes", TEAIDE_KEYCHAIN: "off" };
const teaide = (...args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 60000 });
mkdirSync(join(project, ".teaide"), { recursive: true });
writeFileSync(join(project, "README.md"), "shop\n");
writeFileSync(join(project, "cart.js"), "export const total = (cart) => cart.reduce((sum, item) => sum + item.price, 0);\n");
const setUp = (choice) => writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ ...choice, profiles: [["claude_model", { model: "claude-fable-5-2" }], ["codex_model", { model: "gpt-6-sol", effort: "medium" }]] }));
setUp({ provider: "claude", model: "claude-fable-5-2" });
const git = (...args) => execFileSync("git", ["-C", project, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", ...args], { stdio: "ignore" });
git("init", "-b", "main");
git("add", "README.md", "cart.js");
git("commit", "-m", "Fixture");
const pause = (ms) => new Promise((done) => setTimeout(done, ms));
const turns = () => readFileSync(heard, "utf8").trim().split("\n").map((line) => JSON.parse(line));
const alive = (pid) => { try { process.kill(pid, 0); return true; } catch { return false; } };
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok   " : "FAIL "} ${name}${ok ? "" : ` — ${detail}`}`);
};

let browser;
try {
  const opened = JSON.parse(teaide("open", project, "--json")).project;
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  const thread = page.locator(".ch-thread");
  const shot = async (name) => {
    if (!shots) return;
    for (const colorScheme of ["dark", "light"])
      for (const [width, height] of [[1440, 900], [390, 844]]) {
        await page.emulateMedia({ colorScheme });
        await page.setViewportSize({ width, height });
        await pause(400);
        await page.screenshot({ path: join(shots, `helpers-${name}-${colorScheme}-${width}.png`) });
      }
    await page.emulateMedia({ colorScheme: "dark" });
    await page.setViewportSize({ width: 1440, height: 900 });
  };
  const ask = async (words) => {
    await page.locator("#ch-say").fill(words);
    await page.locator("#ch-say").press("Enter");
  };
  const crew = (at) => thread.getByRole("group", { name: "Helpers" }).nth(at);
  const row = (at, name) => crew(at).getByRole("button", { name });
  const said = (locator, words) => locator.getByText(words).first().waitFor({ timeout: 20000 }).then(() => true, () => false);
  const chats = () => page.locator('.hs-dock [data-dock="view:threads"]').click({ timeout: 30000 });
  const chat = () => page.getByRole("button", { name: "New chat in shop", exact: true }).click({ timeout: 20000 });
  await page.goto(opened.url);
  if (shots) {
    await page.locator("[data-edit-home]").first().click({ timeout: 30000 });
    await page.locator(".hs-looks [data-pick]").getByText("Like this computer", { exact: true }).click();
    await page.keyboard.press("Escape");
    await page.emulateMedia({ colorScheme: "dark" });
  }
  await chats();
  await chat();

  await ask(
    [
      "Have Sol check the cart and look at the notes yourself",
      "helper: Checks the cart's sum | GPT-6 Sol | run: cat cart.js ; until: cart ; say: The sum leaves out the quantity.",
      "helper: Reads the notes |  | run: cat README.md ; until: notes ; say: The notes say shop.",
    ].join("\n"),
  );
  const cart = row(0, /Checks the cart's sum/), notes = row(0, /Reads the notes/);
  await cart.waitFor({ timeout: 40000 });
  check("each helper is a row with its name and its model", /GPT-6 Sol/.test(await cart.innerText()) && /Fable 5\.2/.test(await notes.innerText()), await crew(0).innerText());
  await cart.click();
  check("a row opens to its steps", await said(crew(0).locator(".hp-trail"), "cat cart.js"), await crew(0).innerText());
  await pause(600);
  check("each ran on its own program and model", ["codex gpt-6-sol", "claude claude-fable-5-2"].every((one) => turns().slice(1).some(({ as, model }) => `${as} ${model}` === one)), JSON.stringify(turns()));
  await shot("work");
  const pid = turns().find(({ as }) => as === "codex").pid;
  await crew(0).getByRole("button", { name: "Stop this helper" }).click();
  check("a stopped one says so", await said(cart, "You stopped it."), await crew(0).innerText());
  for (let left = 60; left > 0 && alive(pid); left -= 1) await pause(50);
  check("its program is gone while the other goes on", !alive(pid) && !/You stopped it|notes say/.test(await notes.innerText()), await crew(0).innerText());
  await shot("one-stopped");
  writeFileSync(join(go, "notes"), "");
  check("the other leaves its answer", await said(notes, "The notes say shop."), await crew(0).innerText());
  const told = thread.getByText("The helpers told me:");
  await told.first().waitFor({ timeout: 20000 });
  const report = await told.first().innerText();
  check("the agent gets how each ended and what it answered", /Checks the cart's sum.*stopped.*Reads the notes.*done.*The notes say shop\./s.test(report), report);
  check("the chat stays on its own model", /Fable 5\.2/.test(await page.locator(".ch-composer").innerText()), await page.locator(".ch-composer").innerText());

  await ask("Now with a model nobody has\nhelper: Looks | Gemini 9 | say: never");
  check("a model nobody set up starts nothing and is answered with those there are", await said(thread, /No model called Gemini 9 is set up here.*gpt-6-sol/), await thread.innerText());

  await page.reload();
  await chats();
  await page.getByRole("button", { name: /Have Sol check the cart/ }).first().click({ timeout: 20000 });
  for (const fold of await thread.locator("details.ch-steps:not([open]) > summary").all()) await fold.click();
  await crew(0).waitFor({ timeout: 20000 });
  check("after a reload the rows stand as they ended", /You stopped it\./.test(await crew(0).innerText()) && /The notes say shop\./.test(await crew(0).innerText()), await crew(0).innerText());
  await row(0, /Checks the cart's sum/).click();
  check("and their steps with them, with nothing to stop", (await said(crew(0).locator(".hp-trail"), "cat cart.js")) && (await crew(0).getByRole("button", { name: "Stop this helper" }).count()) === 0, await crew(0).innerText());
  await shot("over");

  setUp({ provider: "codex", model: "gpt-6-sol", effort: "medium" });
  await chat();
  await ask("And the other way\nhelper: Reads it again | Opus 5.6 | until: again ; say: Read by the other one.\nhelper: Never ends |  | until: never ; say: never");
  await row(0, /Reads it again/).waitFor({ timeout: 40000 });
  await pause(800);
  check("Codex starts a helper on Claude", turns().at(-3).as === "codex" && turns().slice(-2).some(({ as, model }) => as === "claude" && model === "claude-opus-5-6"), JSON.stringify(turns().slice(-3)));
  writeFileSync(join(go, "again"), "");
  check("and it answers there", await said(row(0, /Reads it again/), "Read by the other one."), await crew(0).innerText());
  const last = turns().slice(-3).map((turn) => turn.pid);
  await page.getByRole("button", { name: /^Stop/ }).first().click();
  check("stopping the turn stops the helper that is left", await said(row(0, /Never ends/), "You stopped it."), await thread.innerText());
  for (let left = 100; left > 0 && last.slice(1).some(alive); left -= 1) await pause(50);
  check("and leaves none of their programs", !last.slice(1).some(alive), JSON.stringify(last.map(alive)));

  const outside = (name) => join(scratch, name);
  const card = page.locator(".ch-decision").filter({ hasText: "outside the project's sandbox" });
  await chat();
  await ask(`Two that need to go out\nhelper: Writes to Anna | Fable 5.2 | free: echo hi > ${outside("anna.txt")} ; say: Anna has it.\nhelper: Writes to Boris | Opus 5.6 | free: echo hi > ${outside("boris.txt")} ; say: Boris has it.`);
  await row(0, /Writes to Boris/).waitFor({ timeout: 40000 });
  await card.first().waitFor({ timeout: 20000 });
  const first = /anna\.txt/.test(await card.first().innerText()) ? "Anna" : "Boris", second = first === "Anna" ? "Boris" : "Anna";
  check("a helper's command that goes out waits on a card in the chat", !existsSync(outside("anna.txt")) && !existsSync(outside("boris.txt")), await card.first().innerText());
  await shot("card");
  await card.first().getByRole("button", { name: "Run it" }).click();
  check("Run it runs that helper's and it answers", (await said(row(0, new RegExp(`Writes to ${first}`)), `${first} has it.`)) && existsSync(outside(`${first.toLowerCase()}.txt`)), await thread.innerText());
  check("the other helper's card is there next, with its own line", await card.filter({ hasText: `${second.toLowerCase()}.txt` }).first().waitFor({ timeout: 20000 }).then(() => true, () => false), await thread.innerText());
  await row(0, new RegExp(`Writes to ${second}`)).click();
  await crew(0).getByRole("button", { name: "Stop this helper" }).click();
  check("a stop takes a waiting helper's card away and its command never runs", (await card.first().waitFor({ state: "detached", timeout: 20000 }).then(() => true, () => false)) && !existsSync(outside(`${second.toLowerCase()}.txt`)), await thread.innerText());
  check("and the agent goes on with both", await said(thread, /The helpers told me:.*stopped/s), await thread.innerText());
} catch (problem) {
  check("the suite runs to its end", false, `${problem.stack}\n${await browser?.contexts()[0]?.pages()[0]?.locator("main, body").last().innerText()}`);
} finally {
  await browser?.close();
  try { teaide("daemon", "stop"); } catch {}
}
process.exit(failed === 0 ? 0 : 1);
