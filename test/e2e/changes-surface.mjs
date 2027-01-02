// The editor surface beside a chat (board H4, docs/design/mockups/Editor.dc.html): an agent's replayed edit to a
// sqlgg-like repository; Edited X opens X's diff beside the live chat, Read X opens X, Changed N files opens Changes,
// j k walk hunks, ← → walk files, ⌘D flips File | Diff, a line opens the file there, Esc walks back to the chat,
// Back to chat stays through every hop, Files and Search work, and files are accepted or discarded one by one. Edits
// are autonomous: they are in the checkout before any click, the turn ends without Accept, and Discard puts a file back.
// A chat of another project (beta) opens its diff from this window, and Files and Search read beta's checkout through
// its core. Changes asks once whether to review a chat's edits file by file or trust them (board H4 v4): Trust this
// chat takes Accept away and Review each brings it back; Trust all chats is the person's, kept across a reload and
// applied to another chat, and every window sees it. A File view's pinned module lines never hide a line of code.
// The dock's Editor is the same surface without Back to chat (board H4, answer B): the place, the rail of five, Open a
// file, Files with the Explorer, a tab per open file, and closing the last one brings back Open a file and Recent files.
// Pass a folder as the second argument for screenshots at 1440 and 390.
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-changes-surface-")));
const core = join(build, "core/bin/main.exe");
const env = {
  ...process.env,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 25000 });

const board = JSON.parse(readFileSync(new URL("fixtures/editor-sqlgg.json", import.meta.url), "utf8"));
const repo = join(scratch, "sqlgg");
mkdirSync(repo);
const git = (...args) => execFileSync("git", ["-C", repo, ...args], { encoding: "utf8" });
git("init", "-b", "master");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
for (const [path, text] of Object.entries(board.files)) {
  mkdirSync(join(repo, path, ".."), { recursive: true });
  writeFileSync(join(repo, path), text + "\n");
}
const cache = ["module Stmt_cache = struct", "  module Entry = struct", ...Array.from({ length: 80 }, (_, at) => `    let a${at + 1} = ${at + 1}`), "  end", "end"];
writeFileSync(join(repo, "lib/stmt_cache.ml"), cache.join("\n") + "\n");
git("add", ".");
git("commit", "-m", "Fixture");
mkdirSync(join(repo, ".teaide"));

const request = "Fix CTE with UNION";
const brief = "Combine both UNION branches through Schema.compound";
const elm = (said, lines) => [said, "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task String String", "main =", ...lines, "```"];
const written = { "lib/schema.ml": board.schema + "\n", "lib/syntax.ml": board.syntax + "\n", "test/cte.sql": board.cte + "\n" };
const writes = Object.entries(written).map(([path, text], at) => `    ${at === 0 ? "" : "|> andThen (\\_ -> "}write ${JSON.stringify(path)} ${JSON.stringify(text)}${at === 0 ? "" : ")"}`);
const replay = join(repo, ".teaide", "replay.json");
writeFileSync(replay, JSON.stringify({
  goals: [{
    goal: request,
    planner: [
      { reply: elm("Reading the CTE code and its test.", ['    read "lib/syntax.ml"', '        |> andThen (\\_ -> read "test/cte.sql")', '        |> mapErr (\\_ -> "unreadable")']) },
      { reply: ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Compound UNION schemas", brief }] }), "```"] },
    ],
    parts: [{
      part: brief,
      turns: [
        { reply: elm("Writing the three files.", [...writes, '        |> mapErr (\\_ -> "not written")', '        |> map (\\_ -> "written")']) },
        { reply: ["infer_schema now combines both branches through Schema.compound, which checks that they have the same columns."] },
      ],
    }],
  }],
}));
writeFileSync(join(repo, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));

const beta = join(scratch, "beta");
const betaFiles = { "README.md": "hello from beta\n", "src/beta.ml": "let beta_marker = 41\n", "docs/notes.md": "Notes kept only in beta.\n" };
mkdirSync(join(beta, "src"), { recursive: true });
mkdirSync(join(beta, "docs"));
const betaGit = (...args) => execFileSync("git", ["-C", beta, ...args], { encoding: "utf8" });
betaGit("init", "-b", "main");
betaGit("config", "user.name", "Fixture");
betaGit("config", "user.email", "fixture@example.invalid");
for (const [path, text] of Object.entries(betaFiles)) writeFileSync(join(beta, path), text);
betaGit("add", ".");
betaGit("commit", "-m", "Fixture");
mkdirSync(join(beta, ".teaide"));
const betaRequest = "Raise the beta marker";
const betaBrief = "Raise beta_marker to 42";
const betaNote = "Note the beta marker";
const betaNoteBrief = "Write beta_marker into the notes";
const betaReplay = join(beta, ".teaide", "replay.json");
writeFileSync(betaReplay, JSON.stringify({
  goals: [{
    goal: betaRequest,
    planner: [
      { reply: elm("Reading the marker.", ['    read "src/beta.ml"', '        |> mapErr (\\_ -> "unreadable")']) },
      { reply: ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Raise the marker", brief: betaBrief }] }), "```"] },
    ],
    parts: [{
      part: betaBrief,
      turns: [
        { reply: elm("Writing the marker.", [`    write "src/beta.ml" ${JSON.stringify("let beta_marker = 42\n")}`, '        |> mapErr (\\_ -> "not written")', '        |> map (\\_ -> "written")']) },
        { reply: ["beta_marker is 42 now."] },
      ],
    }],
  }, {
    goal: betaNote,
    planner: [
      { reply: elm("Reading the notes.", ['    read "docs/notes.md"', '        |> mapErr (\\_ -> "unreadable")']) },
      { reply: ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Note the marker", brief: betaNoteBrief }] }), "```"] },
    ],
    parts: [{
      part: betaNoteBrief,
      turns: [
        { reply: elm("Writing the note.", [`    write "docs/notes.md" ${JSON.stringify("Notes kept only in beta.\nbeta_marker is 42.\n")}`, '        |> mapErr (\\_ -> "not written")', '        |> map (\\_ -> "written")']) },
        { reply: ["The notes say beta_marker is 42."] },
      ],
    }],
  }],
}));
writeFileSync(join(beta, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: betaReplay }));

const shot = async (page, name) => { if (screenshots) await page.screenshot({ path: join(screenshots, name), animations: "disabled" }); };
const reveal = async (line) => {
  await line.waitFor({ state: "attached", timeout: 30000 });
  const group = line.locator("xpath=ancestor::details[contains(concat(' ', @class, ' '), ' ch-steps ')]");
  if ((await group.count()) > 0) await group.evaluate((details) => { details.open = true; });
};
const width = (locator) => locator.evaluate((element) => Math.round(element.getBoundingClientRect().width));

let browser;
let page;
let phone;
try {
  invoke(["open", beta, "--json"]);
  const url = new URL(JSON.parse(invoke(["open", repo, "--json"])).project.url);
  url.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  await page.goto(url.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.getByRole("button", { name: "New chat in sqlgg", exact: true }).click();
  const message = page.locator("#ch-say");
  for (const field of [message, page.locator("#ch-say-phone")])
    assert.deepEqual(await field.evaluate((each) => ["autocorrect", "spellcheck", "writingsuggestions"].map((name) => each.getAttribute(name))), ["off", "false", "false"], "On a computer and on a phone, the system never rewrites a message as it is typed.");
  await message.fill(request);
  await message.press("Enter");
  const thread = page.locator(".ch-thread");
  const edited = (path) => thread.locator(`.ch-open[data-opens="diff"][data-file="${path}"]`);
  await edited("lib/syntax.ml").waitFor({ state: "attached", timeout: 60000 });
  const summary = thread.locator(".ch-changed");
  await summary.waitFor({ timeout: 60000 });
  assert.match(await summary.innerText(), /^Changed 3 files · (\+\d+ ?)?(−\d+)?/);
  assert.deepEqual(await thread.locator(":is(.ch-plus, .ch-minus)").evaluateAll((counts) => counts.map((count) => count.textContent).filter((text) => /^[+−]0$/.test(text))), [], "A zero count is left out, never a red −0.");
  assert.equal(await page.evaluate(() => !!(document.querySelector(".hs-appbar").compareDocumentPosition(document.querySelector(".ch-main")) & Node.DOCUMENT_POSITION_FOLLOWING)), true, "Home, Share and Search come before the thread in the tab order.");
  console.log("The agent's edit shows one Edited line per file and the turn ends with Changed 3 files.");

  const onDisk = (path) => readFileSync(join(repo, path), "utf8");
  for (const [path, text] of Object.entries(written)) assert.equal(onDisk(path), text);
  await page.locator(".ch-composer [data-stop]").waitFor({ state: "detached", timeout: 60000 });
  const landed = (path) => {
    const branch = git("for-each-ref", "--format=%(refname:short)", "refs/heads/teaide/").split("\n").find((name) => /^teaide\/g\d+$/.test(name));
    try { return branch ? git("show", branch + ":" + path) : ""; } catch { return ""; }
  };
  for (let tries = 0; tries < 100 && !landed("lib/syntax.ml").includes("Schema.compound"); tries += 1) await page.waitForTimeout(100);
  assert.ok(landed("lib/syntax.ml").includes("Schema.compound"));
  const replies = (text) => thread.locator(".ch-agent").filter({ hasText: text }).count();
  assert.equal(await replies("infer_schema now combines both branches"), 1);
  console.log("The three edits are in the checkout before any click, the turn finishes without Accept, and its reply shows once.");

  const surface = page.locator(".ed");
  const back = page.getByRole("button", { name: "Back to chat", exact: true });
  await reveal(edited("lib/syntax.ml"));
  await message.fill("A draft stays while the editor is open");
  await edited("lib/syntax.ml").click();
  await surface.waitFor();
  await page.locator('.ed-body[aria-label="Diff of lib/syntax.ml"]').waitFor();
  assert.equal(await width(page.locator(".ch-main")), 440);
  assert.equal(await back.count(), 1);
  assert.equal(await page.locator(".ed-head").getByText("sqlgg", { exact: true }).count(), 1);
  assert.equal(await page.locator('.ed-rail [data-rail="Changes"] .ed-badge').innerText(), "3");
  assert.equal(await page.locator(".ed-side").count(), 0);
  assert.equal(await edited("lib/syntax.ml").getAttribute("aria-current"), "true");
  assert.equal(await message.inputValue(), "A draft stays while the editor is open");
  await shot(page, "changes-beside-chat-1440.png");
  await page.locator('.ed-rail [data-rail="Changes"]').click();
  await page.locator(".ed-cf-row").first().waitFor({ timeout: 10000 });
  assert.equal(await page.locator(".ed-cf-row").count(), 3);
  console.log("Edited lib/syntax.ml opens its diff beside the chat, narrowed to 440px; Changes lists the three files.");

  const strip = page.locator(".ed-trust");
  const subtitle = page.locator(".ed-side .ed-sub").first();
  const accepts = page.locator('.ed-cf-row [data-rule="accept"]');
  await strip.waitFor();
  assert.match(await strip.innerText(), /^These edits are on disk already\. The agent did not wait for you\. Review them file by file, or trust its edits\?/);
  assert.deepEqual(await strip.locator("button").allInnerTexts(), ["Review each", "Trust this chat", "Trust all chats"]);
  assert.equal(await strip.locator(".ed-btn1").count(), 0, "Board H4: Accept all is the surface's one primary; the trust strip's are secondary.");
  assert.equal(await accepts.count(), 3);
  await shot(page, "trust-ask-1440.png");
  await strip.locator('[data-trust="trust_chat"]').click();
  await subtitle.filter({ hasText: /· against master · trusted$/ }).waitFor();
  assert.equal(await strip.count(), 0);
  assert.equal(await accepts.count(), 0);
  assert.equal(await page.locator('.ed-cf-row [data-rule="discard"]').count(), 3);
  assert.equal(await page.locator(".ed-group").count(), 0);
  const bar = page.locator(".ed-col .ed-review");
  assert.match(await bar.innerText(), /^All changes · 3 files · \+\d+ −\d+ against master · trusted for this chat/);
  assert.equal(await bar.locator("[data-rule-all]").count(), 0);
  await page.locator('.ed-cf-row[data-file="lib/schema.ml"]').hover();
  await shot(page, "trust-chat-1440.png");
  await bar.locator('[data-trust="review_each"]').click();
  await bar.locator('[data-rule-all="accept"]').waitFor();
  assert.equal(await accepts.count(), 3);
  assert.equal(await strip.count(), 0);
  assert.doesNotMatch(await subtitle.innerText(), /trusted/);
  await page.locator('.ed-rail [data-rail="Changes"]').click();
  console.log("Changes asks once: Trust this chat leaves Discard alone and a trusted review bar, and Review each brings Accept back for this chat.");

  const hunks = page.locator(".ed-hunk");
  const looked = () => hunks.evaluateAll((all) => all.findIndex((hunk) => hunk.dataset.looked === "true"));
  await surface.focus();
  if ((await hunks.count()) > 1) {
    await page.keyboard.press("j");
    assert.equal(await looked(), 1);
    await page.keyboard.press("k");
    assert.equal(await looked(), 0);
  }
  await page.keyboard.press("ArrowRight");
  await page.locator('.ed-body[aria-label="Diff of test/cte.sql"]').waitFor();
  await page.keyboard.press("ArrowLeft");
  await page.locator('.ed-body[aria-label="Diff of lib/syntax.ml"]').waitFor();
  await page.keyboard.press("Meta+d");
  await page.locator(".ed-code x-editor").waitFor();
  assert.equal(await page.locator('.ed-fbar .ed-seg button[aria-pressed="true"]').innerText(), "File");
  await page.keyboard.press("Meta+d");
  await page.locator('.ed-body[aria-label="Diff of lib/syntax.ml"]').waitFor();
  assert.equal(await page.locator(".ed-fbar").evaluate((bar) => Math.round(bar.getBoundingClientRect().right - bar.lastElementChild.getBoundingClientRect().right)), 16, "The file bar's last control keeps the 16 px inset.");
  assert.ok((await page.locator(".ed-btn1:visible").allInnerTexts()).every((label, at) => at === 0 && label === "Accept all"), "Accept all is the surface's one primary.");
  assert.deepEqual(await page.locator(".ed :is(.ed-plus, .ed-minus)").evaluateAll((counts) => counts.map((count) => count.textContent).filter((text) => /^[+−]0$/.test(text))), []);
  const addedLine = page.locator('.ed-dl[data-kind="added"]').first();
  const lineNumber = await addedLine.getAttribute("data-line");
  await addedLine.dblclick();
  await page.locator(".ed-code x-editor").waitFor();
  assert.match(await page.locator(".ed-foot").innerText(), /Esc back to syntax\.ml diff/);
  console.log(`j k walk hunks, ← → walk files, ⌘D flips File | Diff, and a double-clicked line opens the file at line ${lineNumber}.`);

  await page.locator('.ed-rail [data-rail="Files"]').click();
  await page.locator('.ed-tree-file[data-path="lib/schema.ml"]').click();
  await page.locator('.ed-path strong').filter({ hasText: /^schema\.ml$/ }).waitFor();
  await page.locator('.ed-tree-file[data-path="lib/stmt_cache.ml"]').click();
  await page.locator(".ed-code .cm-content").getByText("let a80 = 80").waitFor({ state: "attached", timeout: 15000 });
  const pinned = await page.evaluate(async () => {
    const scroller = document.querySelector(".ed-code .cm-scroller");
    // Opening the file may still scroll it to its first line, so the scroll is made again until it stays.
    for (let still = 0, frames = 0; still < 6 && frames < 300; frames += 1) {
      still = scroller.scrollTop === 50 ? still + 1 : 0;
      scroller.scrollTop = 50;
      await new Promise((done) => requestAnimationFrame(done));
    }
    const sticky = document.querySelector(".ed-code .cm-teaide-sticky");
    const box = scroller.getBoundingClientRect();
    const content = document.querySelector(".ed-code .cm-content").getBoundingClientRect();
    return {
      lines: [...sticky.querySelectorAll(".cm-teaide-sticky-line")].map((row) => Number(row.dataset.line)),
      overlap: sticky.getBoundingClientRect().bottom - box.top,
      top: document.elementFromPoint(content.left + 12, box.top + 4)?.closest(".cm-line")?.textContent,
    };
  });
  assert.deepEqual(pinned.lines, [1, 2]);
  assert.ok(pinned.overlap <= 0, `the pinned lines reach ${pinned.overlap}px into the code`);
  assert.equal(pinned.top, "    let a1 = 1");
  await shot(page, "sticky-lines-1440.png");
  console.log("Pinned module lines sit above the code: line 3 shows right under them, nothing hidden.");
  await page.locator('.ed-rail [data-rail="Search"]').click();
  await page.locator("#ed-find").fill("infer_schema");
  const hit = page.locator(".ed-hit").first();
  await hit.waitFor({ timeout: 15000 });
  await hit.click();
  await page.locator(".ed-code x-editor").waitFor();
  assert.equal(await back.count(), 1);
  await page.locator('.ed-rail [data-rail="Files"]').click();
  await page.locator(".ed-tree-file").first().waitFor();
  await shot(page, "files-rail-1440.png");
  console.log("Files lists the checkout and opens a file, Search finds a name, and Back to chat stays through every hop.");

  await surface.focus();
  for (let presses = 0; presses < 12 && (await surface.count()) > 0; presses += 1) await page.keyboard.press("Escape");
  await surface.waitFor({ state: "detached" });
  assert.equal(await back.count(), 0);
  assert.equal(await message.inputValue(), "A draft stays while the editor is open");
  console.log("Esc walks back one view at a time and ends at the chat.");

  const read = thread.locator('.ch-open[data-opens="file"][data-file="test/cte.sql"]');
  await reveal(read);
  await read.click();
  await page.locator(".ed-code x-editor").waitFor();
  await page.locator(".ed-code .cm-content").getByText("UNION SELECT 2", { exact: false }).first().waitFor({ timeout: 15000 });
  await shot(page, "read-file-1440.png");
  await back.click();
  await surface.waitFor({ state: "detached" });
  console.log("Read test/cte.sql opens the file, and Back to chat closes the editor.");

  if (screenshots) {
    phone = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, colorScheme: "dark" });
    const phoneUrl = new URL(url.href);
    phoneUrl.searchParams.set("form", "phone");
    await phone.goto(phoneUrl.href);
    await phone.locator('[data-dock="view:threads"]:visible').click();
    await phone.locator("[data-chat]").filter({ hasText: request }).click();
    const phoneEdited = phone.locator('.ch-open[data-opens="diff"][data-file="lib/syntax.ml"]');
    await reveal(phoneEdited);
    await phoneEdited.click();
    await phone.locator('.ed-body[aria-label="Diff of lib/syntax.ml"]').waitFor();
    assert.equal(await phone.locator('.ed-fbar [data-rule="accept"]').count(), 1);
    assert.ok((await phone.locator('.ed-fbar [data-rule="accept"]').boundingBox()).height >= 44, "A phone's Accept is a 44 px target.");
    await shot(phone, "changes-beside-chat-390.png");
    await phone.locator('.ed-rail [data-rail="Files"]').click();
    await phone.locator(".ed-tree-file").first().waitFor();
    await shot(phone, "files-rail-390.png");
    await phone.getByRole("button", { name: "Back to chat", exact: true }).click();
    const phoneRead = phone.locator('.ch-open[data-opens="file"][data-file="test/cte.sql"]');
    await reveal(phoneRead);
    await phoneRead.click();
    await phone.locator(".ed-code x-editor").waitFor();
    await shot(phone, "read-file-390.png");
  }
  await page.locator(".ch-main").focus();
  await message.focus();
  await page.keyboard.press("Meta+Shift+g");
  await surface.waitFor();
  await page.locator('.ed-body[aria-label^="Diff of "]').waitFor();
  const row = (path) => page.locator(`.ed-cf-row[data-file="${path}"]`);
  await row("test/cte.sql").hover();
  await row("test/cte.sql").locator('[data-rule="discard"]').click();
  await row("test/cte.sql").waitFor({ state: "detached" });
  assert.equal(onDisk("test/cte.sql"), board.files["test/cte.sql"] + "\n");
  await row("lib/schema.ml").hover();
  await row("lib/schema.ml").locator('[data-rule="accept"]').click();
  await page.locator(".ed-group").filter({ hasText: "Accepted · 1" }).waitFor();
  assert.match(await page.locator(".ed-review").first().innerText(), /1 accepted · 1 discarded/);
  assert.equal(await page.locator('.ed-rail [data-rail="Changes"] .ed-badge').innerText(), "1");
  await shot(page, "accept-discard-1440.png");
  if (phone) {
    await phone.getByRole("button", { name: "Back to chat", exact: true }).click();
    await phone.locator(".ch-changed").click();
    await phone.locator(".ed-side .ed-group").filter({ hasText: "Accepted · 1" }).waitFor();
    assert.match(await phone.locator(".ed-side .ed-review").innerText(), /1 accepted · 1 discarded/);
    await shot(phone, "accept-discard-390.png");
    await phone.close();
  }
  await page.locator('[data-rule-all="accept"]').first().click();
  await page.locator(".ed-review").filter({ hasText: "Nothing left to decide" }).first().waitFor();
  assert.equal(onDisk("lib/syntax.ml"), written["lib/syntax.ml"]);
  assert.equal(onDisk("lib/schema.ml"), written["lib/schema.ml"]);
  assert.equal(onDisk("test/cte.sql"), board.files["test/cte.sql"] + "\n");
  console.log("Changes accepts one file and discards another, which goes back on disk; Accept all keeps the rest as written.");

  await back.click();
  await surface.waitFor({ state: "detached" });
  await page.getByRole("button", { name: "New chat in beta", exact: true }).click();
  await message.fill(betaRequest);
  await message.press("Enter");
  const betaEdited = thread.locator('.ch-open[data-opens="diff"][data-file="src/beta.ml"]');
  await reveal(betaEdited);
  await page.locator(".ch-composer [data-stop]").waitFor({ state: "detached", timeout: 60000 });
  assert.equal(await replies("beta_marker is 42 now."), 1);
  await betaEdited.click();
  await page.locator('.ed-body[aria-label="Diff of src/beta.ml"]').waitFor();
  assert.equal(await page.locator(".ed-head").getByText("beta", { exact: true }).count(), 1);
  await page.locator('.ed-rail [data-rail="Changes"]').click();
  await strip.waitFor();
  let trustPhone;
  if (screenshots) {
    trustPhone = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, colorScheme: "dark" });
    const phoneUrl = new URL(url.href);
    phoneUrl.searchParams.set("form", "phone");
    await trustPhone.goto(phoneUrl.href);
    await trustPhone.locator('[data-dock="view:threads"]:visible').click();
    await trustPhone.locator("[data-chat]").filter({ hasText: betaRequest }).click();
    const phoneBeta = trustPhone.locator('.ch-open[data-opens="diff"][data-file="src/beta.ml"]');
    await reveal(phoneBeta);
    await phoneBeta.click();
    await trustPhone.locator('.ed-body[aria-label="Diff of src/beta.ml"]').waitFor();
    assert.equal(await trustPhone.locator('.ed-fbar [data-rule="accept"]').count(), 1);
    await trustPhone.locator('.ed-rail [data-rail="Changes"]').click();
    await trustPhone.locator(".ed-trust").waitFor();
    await shot(trustPhone, "trust-ask-390.png");
  }
  await strip.locator('[data-trust="trust_all"]').click();
  await subtitle.filter({ hasText: /· trusted in all chats$/ }).waitFor();
  assert.equal(await strip.count(), 0);
  assert.equal(await accepts.count(), 0);
  assert.match(await bar.innerText(), /^All changes · 1 file · \+1 −1 against main · trusted in all chats/);
  assert.match(readFileSync(join(scratch, "config", "agents.json"), "utf8"), /"edits_trust": "all_chats"/);
  await shot(page, "trust-all-1440.png");
  if (trustPhone) {
    await trustPhone.locator(".ed-side .ed-sub").filter({ hasText: /· trusted in all chats$/ }).waitFor({ timeout: 15000 });
    assert.match(await trustPhone.locator(".ed-side .ed-review").innerText(), /trusted in all chats/);
    await shot(trustPhone, "trust-all-390.png");
    await trustPhone.getByRole("button", { name: "Hide Changes", exact: true }).click();
    assert.equal(await trustPhone.locator('.ed-fbar [data-rule="accept"]').count(), 0);
    assert.equal(await trustPhone.locator('.ed-fbar [data-rule="discard"]').count(), 1);
    await shot(trustPhone, "trust-all-file-390.png");
    await trustPhone.close();
  }
  console.log("Trust all chats in beta's chat takes Accept away there, writes the person's agents.json, and a second window sees it.");
  await page.locator('.ed-rail [data-rail="Files"]').click();
  const betaTree = (path) => page.locator(`.ed-tree-file[data-path="${path}"]`);
  await betaTree("docs/notes.md").waitFor({ timeout: 30000 });
  assert.doesNotMatch(await page.locator(".ed-side").innerText(), /another one|this window's/);
  assert.equal(await betaTree("src/beta.ml").locator(".ed-tree-mark").innerText(), "M");
  assert.equal(await betaTree("src/beta.ml").getAttribute("aria-current"), "true");
  assert.equal(await betaTree("README.md").count(), 1);
  assert.equal(await page.locator(".ed-tree-file").filter({ hasText: "cte.sql" }).count(), 0);
  await shot(page, "files-other-project-1440.png");
  await betaTree("docs/notes.md").click();
  await page.locator(".ed-code .cm-content").getByText("Notes kept only in beta.").waitFor({ timeout: 15000 });
  assert.equal(await betaTree("docs/notes.md").getAttribute("aria-current"), "true");
  await page.locator('.ed-rail [data-rail="Search"]').click();
  await page.locator("#ed-find").fill("beta_marker");
  const betaHit = page.locator(".ed-hit").first();
  await betaHit.waitFor({ timeout: 15000 });
  assert.match(await betaHit.innerText(), /beta_marker = 42/);
  assert.match(await page.locator(".ed-hit-file").first().innerText(), /beta\.ml/);
  await betaHit.click();
  await page.locator(".ed-code .cm-content").getByText("beta_marker = 42").waitFor({ timeout: 15000 });
  console.log("A chat of beta opens its diff from this window; Files lists beta's checkout with src/beta.ml marked M, opens docs/notes.md, and Search finds beta_marker in it.");

  if (screenshots) {
    const betaPhone = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, colorScheme: "dark" });
    const phoneUrl = new URL(url.href);
    phoneUrl.searchParams.set("form", "phone");
    await betaPhone.goto(phoneUrl.href);
    await betaPhone.locator('[data-dock="view:threads"]:visible').click();
    await betaPhone.locator("[data-chat]").filter({ hasText: betaRequest }).click();
    const phoneBeta = betaPhone.locator('.ch-open[data-opens="diff"][data-file="src/beta.ml"]');
    await reveal(phoneBeta);
    await phoneBeta.click();
    await betaPhone.locator('.ed-body[aria-label="Diff of src/beta.ml"]').waitFor();
    await betaPhone.locator('.ed-rail [data-rail="Files"]').click();
    await betaPhone.locator('.ed-tree-file[data-path="docs/notes.md"]').waitFor({ timeout: 30000 });
    await shot(betaPhone, "files-other-project-390.png");
    await betaPhone.close();
  }

  await page.goto(url.href);
  const betaRow = page.locator("[data-chat]").filter({ hasText: betaRequest });
  await betaRow.waitFor({ timeout: 5000 }).catch(() => page.locator('.hs-dock [data-dock="view:threads"]').click());
  await betaRow.click();
  await reveal(betaEdited);
  await betaEdited.click();
  await page.locator('.ed-body[aria-label="Diff of src/beta.ml"]').waitFor();
  if (!(await page.locator('.ed-side[aria-label="Changes"]').count())) await page.locator('.ed-rail [data-rail="Changes"]').click();
  await subtitle.filter({ hasText: /· trusted in all chats$/ }).waitFor();
  assert.equal(await strip.count(), 0);
  console.log("Trust all chats survives a reload.");

  await back.click();
  await surface.waitFor({ state: "detached" });
  await page.getByRole("button", { name: "New chat in beta", exact: true }).click();
  await message.fill(betaNote);
  await message.press("Enter");
  const noted = thread.locator('.ch-open[data-opens="diff"][data-file="docs/notes.md"]');
  await reveal(noted);
  await page.locator(".ch-composer [data-stop]").waitFor({ state: "detached", timeout: 60000 });
  await noted.click();
  await page.locator('.ed-body[aria-label="Diff of docs/notes.md"]').waitFor();
  if (!(await page.locator('.ed-side[aria-label="Changes"]').count())) await page.locator('.ed-rail [data-rail="Changes"]').click();
  await subtitle.filter({ hasText: /· trusted in all chats$/ }).waitFor();
  assert.equal(await strip.count(), 0);
  assert.equal(await accepts.count(), 0);
  assert.equal(await page.locator('.ed-cf-row [data-rule="discard"]').count(), 1);
  assert.match(await bar.innerText(), /trusted in all chats/);
  console.log("Another chat with no choice of its own is trusted too: no question, no Accept.");

  const dockEditor = async (at, tag) => {
    const desk = at.locator(".hs-app-body > .ed");
    await at.locator('[data-dock="view:explorer"]:visible').first().click();
    await desk.waitFor();
    assert.equal(await at.getByRole("button", { name: "Back to chat", exact: true }).count(), 0);
    assert.equal(await desk.locator(".ed-head .ed-place-name").innerText(), "sqlgg");
    assert.deepEqual(await desk.locator(".ed-rail button").evaluateAll((all) => all.map((one) => one.dataset.rail)), ["Files", "Search", "Changes", "Problems", "Terminal"]);
    if (!(await desk.locator(".ed-tab").count())) await desk.locator("#ed-say").waitFor();
    await shot(at, `dock-editor-${tag}.png`);
    await desk.locator('.ed-rail [data-rail="Files"]').click();
    const explorer = at.locator('.st-layer > [data-surface="view:explorer"]');
    await explorer.getByText("README.md", { exact: true }).first().click();
    await desk.locator(".ed-path strong").filter({ hasText: /^README\.md$/ }).waitFor({ timeout: 15000 });
    await at.locator('.st-layer > [data-surface="tab:README.md"]').getByText("SQL guided", { exact: false }).first().waitFor({ timeout: 15000 });
    await shot(at, `dock-editor-file-${tag}.png`);
    return desk;
  };
  await page.goto(url.href);
  await page.locator(".hs-dock").waitFor();
  const desk = await dockEditor(page, "1440");
  assert.equal(await desk.locator('.ed-tab[aria-selected="true"] .ed-tab-name').innerText(), "README.md");
  await desk.getByRole("button", { name: "Close README.md", exact: true }).click();
  await desk.locator("#ed-say").waitFor();
  assert.equal(await desk.locator('.ed-frow[data-path="README.md"]').count(), 1);
  if (screenshots) {
    const dockPhone = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, colorScheme: "dark" });
    const phoneUrl = new URL(url.href);
    phoneUrl.searchParams.set("form", "phone");
    await dockPhone.goto(phoneUrl.href);
    await dockEditor(dockPhone, "390");
    await dockPhone.close();
  }
  console.log("The dock's Editor is the surface without Back to chat: its place, five rail items, Files opens README.md in a tab, and closing it brings back Open a file with README.md under Recent files.");

  mkdirSync(join(repo, "skills"));
  [14000, ...Array.from({ length: 96 }, (_, at) => 100 + at * 5)].forEach((size, at) =>
    writeFileSync(join(repo, "skills", `new${at}.md`), Array.from({ length: size }, (_, line) => `line ${at} ${line}`).join("\n") + "\n"));
  await page.goto(url.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.locator("[data-chat]").filter({ hasText: request }).first().click();
  await reveal(edited("lib/syntax.ml"));
  await edited("lib/syntax.ml").click();
  await page.locator('.ed-body[aria-label="Diff of lib/syntax.ml"]').waitFor();
  await page.locator('.ed-rail [data-rail="Changes"]').click({ timeout: 5000 });
  await page.locator('.ed-cf-row[data-file="skills/new96.md"]').waitFor({ timeout: 5000 });
  await message.fill("");
  await message.pressSequentially("The window still answers", { timeout: 5000 });
  assert.equal(await message.inputValue(), "The window still answers");
  console.log("Ninety-seven new files in the checkout, one of 14,000 lines, do not hold the window: Changes opens and the composer takes words.");
} catch (error) {
  if (page) await shot(page, "failed-1440.png");
  if (phone && !phone.isClosed()) await shot(phone, "failed-390.png");
  throw error;
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
