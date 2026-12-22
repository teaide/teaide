// Board K, the Chat API: the running widgets and Open with. Eye Break and Tiny Editor installed in a scratch config ask
// in the thread. Once allowed, Eye Break waits in the app bar with the time left (a minute is 1.4 seconds here,
// TEAIDE_CHAT_MINUTE), on the phone in the agents' pill; when it is time it is a card in the open chat, a banner over
// another app and the pill opened by itself; Start covers the screen and a held Skip ends it. It leaves the bar and
// comes back from Settings, Chats, where Remove access takes it out. An Edited line's Open with ▾ lists Tiny Editor
// after the built-in editor and opens the file's change in it beside the chat; "Always open changed files with Tiny
// Editor" makes a click on the line do so.
// Replay only, scratch home. Usage: node chat-api.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { cpSync, mkdtempSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const screenshots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-chat-api-")));
const core = join(build, "core/bin/main.exe");
const home = join(scratch, "state");
const config = join(scratch, "config");
const env = {
  ...process.env,
  TEAIDE_HOME: home,
  TEAIDE_CONFIG: config,
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_PROJECTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
  TEAIDE_CHAT_MINUTE: "1.4",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 30000 });

const asked = "Raise the marker";
const brief = "Raise marker to 42";
const answer = "marker is 42 now.";
const raised = "(* Raised by the chat. *)\nlet marker = 42\n";
const elm = (said, lines) => [said, "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "", "", "main : Task String String", "main =", ...lines, "```"];
const replay = join(scratch, "replay.json");
writeFileSync(
  replay,
  JSON.stringify({
    goals: [
      {
        goal: asked,
        planner: [
          { reply: elm("Reading the marker.", ['    read "src/marker.ml"', '        |> mapErr (\\_ -> "unreadable")']) },
          { reply: ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Raise the marker", brief }] }), "```"] },
        ],
        parts: [
          {
            part: brief,
            turns: [
              { reply: elm("Writing the marker.", [`    write "src/marker.ml" ${JSON.stringify(raised)}`, '        |> mapErr (\\_ -> "not written")', '        |> map (\\_ -> "written")']) },
              { reply: [answer] },
            ],
          },
        ],
      },
    ],
  }),
);
const project = join(scratch, "alpha");
mkdirSync(join(project, "src"), { recursive: true });
const git = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
git("init", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
writeFileSync(join(project, "src/marker.ml"), "let marker = 41\n");
git("add", ".");
git("commit", "-m", "Fixture");
mkdirSync(join(project, ".teaide"), { recursive: true, mode: 0o700 });
writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));
mkdirSync(join(home, "launcher", ".teaide"), { recursive: true, mode: 0o700 });
writeFileSync(join(home, "launcher", ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));
mkdirSync(join(config, "widgets"), { recursive: true });
cpSync(join(root, "examples/apps/eye-break"), join(config, "widgets/eye-break"), { recursive: true });
cpSync(join(root, "examples/apps/tiny-editor"), join(config, "widgets/tiny-editor"), { recursive: true });
const voice = join(config, "widgets/voice-anime-lab");
mkdirSync(voice);
writeFileSync(join(voice, "app.json"), JSON.stringify({
  name: "voice-anime-lab",
  title: "Voice Anime Lab",
  version: "0.1.0",
  author: "teaide",
  kinds: ["view"],
  rights: {
    modules: { audio: "acts" },
    calls: [],
    files: "none",
    commands: "none",
    network: { hosts: ["api.dicebear.com"] },
  },
  entries: ["VoiceAnimeLab"],
}));
const voiceSource = `module VoiceAnimeLab exposing (main)

import Live
import Widget

main =
    Live.program
        { init = ( (), Cmd.none )
        , update = \\_ model -> ( model, Cmd.none )
        , view = \\_ -> Widget.text "Voice Anime Lab"
        , subscriptions = \\_ -> Sub.none
        }
`;
writeFileSync(join(voice, "VoiceAnimeLab.elm"), voiceSource);
const looseVoice = join(config, "widgets", "VoiceAnimeLab.elm");
writeFileSync(looseVoice, voiceSource.replace('Widget.text "Voice Anime Lab"', 'Widget.text "Loose widget"'));

let browser;
let page;
const errors = [];
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const shot = async (target, name) => {
  if (screenshots) await target.screenshot({ path: join(screenshots, name) });
};
const events = () =>
  readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8")
    .split("\n")
    .filter(Boolean)
    .map((line) => JSON.parse(line));
const reveal = async (line) => {
  await line.waitFor({ state: "attached", timeout: 60000 });
  const group = line.locator("xpath=ancestor::details[contains(concat(' ', @class, ' '), ' ch-steps ')]");
  if ((await group.count()) > 0) await group.evaluate((details) => { details.open = true; });
};
try {
  const address = new URL(JSON.parse(invoke(["open", project, "--json"])).project.url);
  address.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  page = await browser.newPage({ viewport: { width: 1440, height: 900 }, colorScheme: "dark" });
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address.href);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.locator(".ch-list").waitFor({ timeout: 20000 });
  await page.getByRole("button", { name: "New chat in alpha", exact: true }).click();
  await page.locator("#ch-say").fill(asked);
  await page.locator("#ch-say").press("Enter");
  await page.locator(".ch-thread").getByText(answer).first().waitFor({ timeout: 60000 });
  const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, colorScheme: "dark", isMobile: true, hasTouch: true });
  phone.on("pageerror", (error) => errors.push(String(error)));
  await phone.goto(address.href);
  await phone.locator('.hs-tray [data-dock="view:threads"]').click();
  await phone.locator(".ch-row[data-chat]").filter({ hasText: asked }).click();
  await phone.locator(".ch-thread").getByText(answer).first().waitFor({ timeout: 20000 });

  for (const each of [page, phone]) {
    const card = each.getByRole("region", { name: "Allow Voice Anime Lab in Chats?" });
    await card.waitFor({ timeout: 30000 });
    await card.scrollIntoViewIfNeeded();
    const width = each.viewportSize().width;
    const bounds = await card.boundingBox();
    check(`app access at ${width} px shows the requested rights and two choices`,
      bounds && bounds.x >= 0 && bounds.x + bounds.width <= width &&
      await card.getByText("Asks before recording", { exact: true }).isVisible() &&
      await card.getByText("api.dicebear.com", { exact: true }).isVisible() &&
      await card.getByText("No access to project files or commands.", { exact: true }).isVisible() &&
      await card.getByRole("checkbox").count() === 0 &&
      await card.getByRole("button").count() === 2);
    await shot(each, `app-access-${width}.png`);
    await shot(card, `app-access-card-${width}.png`);
  }
  const voiceCard = page.getByRole("region", { name: "Allow Voice Anime Lab in Chats?" });
  const voiceInstalls = events().filter((event) => event.kind === "widget.installed" && event.payload.widget === "VoiceAnimeLab");
  check("the package owns its widget even when a loose file has the same name",
    voiceInstalls.length === 1 && voiceInstalls[0].payload.path === join(voice, "VoiceAnimeLab.elm"),
    JSON.stringify(voiceInstalls.map(({ payload }) => payload.path)));
  await voiceCard.getByRole("button", { name: "Not now", exact: true }).click();
  await voiceCard.waitFor({ state: "detached", timeout: 10000 });

  const asks = page.getByRole("region", { name: "Allow Eye Break to remind you?" });
  await asks.waitFor({ timeout: 30000 });
  const lines = await asks.locator("li").allInnerTexts();
  check(
    "Eye Break asks in the thread with the board's three lines",
    lines.length === 3 && /^Know how long I'm in TeaIDE\s+Not which app I'm in, nor what I or the agents write$/.test(lines[0]) && /^Show above any app\s+A card in the open chat, a banner over the rest; until then only its place in the bar$/.test(lines[1]) && /^Cover the screen for up to 20 seconds/.test(lines[2]),
    JSON.stringify(lines),
  );
  check("nothing is granted before the person answers", !events().some((event) => event.kind === "chat.access_granted") && (await page.locator(".hs-extras").count()) === 0);
  await asks.scrollIntoViewIfNeeded();
  await shot(page, "consent-1440.png");
  await phone.locator(".ch-asks", { hasText: "Eye Break" }).scrollIntoViewIfNeeded();
  await shot(phone, "consent-390.png");
  await asks.getByRole("button", { name: "Allow access", exact: true }).click();

  const item = page.locator(".hs-extra-item[data-extra=EyeBreak]");
  await item.waitFor({ timeout: 30000 });
  const left = () => item.innerText();
  const first = await page.waitForFunction(() => /◉ 0:[0-2]\d/.test(document.querySelector(".hs-extra-item")?.innerText ?? ""), null, { timeout: 10000 }).then(left, left);
  await page.waitForTimeout(1500);
  const then = await left();
  check("allowed, it waits in the bar and its time goes down", /^◉ 0:\d\d$/.test(then) && then < first, `${first} → ${then}`);
  check("the thread holds no card while it waits", (await page.locator(".ch-appeared").count()) === 0);
  check("the core told the access", events().some((event) => event.kind === "chat.access_granted" && event.payload.app === "eye-break"));
  await item.click();
  const pop = page.locator(".hs-extra-pop");
  await pop.waitFor({ timeout: 5000 });
  check("a click opens it: the time, how often, Rest now and the way out of the bar", /until your eyes rest/.test(await pop.innerText()) && /Remind me every/.test(await pop.innerText()) && /Rest now/.test(await pop.innerText()) && /Remove from the bar/.test(await pop.innerText()), await pop.innerText());
  const chosen = pop.locator('[role=radio][aria-checked="true"]');
  const look = await chosen.evaluate((button) => [button.innerText, getComputedStyle(button).backgroundColor, getComputedStyle(button).color, getComputedStyle(button).borderTopColor]);
  check("the chosen interval stands out, outlined and never a white block (DESIGN §7, §10; board L)", JSON.stringify(look) === JSON.stringify(["20 min", "rgb(38, 38, 38)", "rgb(244, 244, 244)", "rgb(244, 244, 244)"]), JSON.stringify(look));
  await page.waitForTimeout(300);
  await shot(page, "eyebar-1440.png");
  await phone.locator(".ch-thread").waitFor({ timeout: 10000 });
  const pill = phone.locator(".hs-island-line");
  await pill.click();
  const kept = phone.locator(".hs-island-card[data-extra-card=EyeBreak]");
  await kept.waitFor({ timeout: 10000 });
  check("on the phone the agents' pill holds it", /until your eyes rest/.test(await kept.innerText()), await kept.innerText());
  await phone.waitForTimeout(500);
  await shot(phone, "eyebar-390.png");
  await pill.click();
  await phone.waitForTimeout(500);
  await shot(phone, "folded-390.png");
  await page.keyboard.press("Escape");
  check("Escape shuts it", await pop.waitFor({ state: "detached", timeout: 5000 }).then(() => true, () => false));

  const card = page.locator(".ch-appeared[data-appeared=EyeBreak]");
  await card.waitFor({ timeout: 60000 });
  check("after 20 minutes in TeaIDE the card shows in the open chat", /20 minutes in TeaIDE\. Look at something 6 m away for 20 seconds\./.test(await card.innerText()), await card.innerText());
  check("and the bar says Rest, in teal, with no banner over the chat", (await left()) === "◉ Rest" && (await item.evaluate((button) => getComputedStyle(button).color)) === "rgb(61, 219, 217)" && !(await page.locator(".hs-extra-banner").isVisible()), await left());
  await card.scrollIntoViewIfNeeded();
  await page.waitForTimeout(400);
  await shot(page, "inline-1440.png");
  await phone.locator(".ch-appeared").waitFor({ timeout: 20000 });
  await phone.locator(".ch-appeared").scrollIntoViewIfNeeded();
  await phone.waitForTimeout(400);
  await shot(phone, "inline-390.png");
  await card.getByRole("button", { name: "In 5 min" }).click();
  check("In 5 min takes the card away", await card.waitFor({ state: "detached", timeout: 10000 }).then(() => true, () => false));

  await page.locator("[data-start-home]").click();
  await page.locator(".hs-top [data-extra=EyeBreak]").waitFor();
  await page.locator('.hs-dock [data-dock="tab:doc:store"]').click();
  await page.locator('.hs-appbar[data-app="tab:doc:store"] [data-extra=EyeBreak]').waitFor();
  await page.locator("[data-start-home]").click();
  await page.locator('.hs-dock [data-dock="view:explorer"]').click();
  await phone.locator(".hs-indicator").click();
  const banner = page.locator(".hs-extra-banner");
  await banner.waitFor({ timeout: 30000 });
  check("over another app it is a banner", /Time to rest your eyes/.test(await banner.innerText()) && /20 minutes in TeaIDE/.test(await banner.innerText()), await banner.innerText());
  await page.waitForTimeout(500);
  await shot(page, "due-1440.png");
  const reminds = phone.locator(".hs-island-reminds .hs-island-card");
  await reminds.waitFor({ timeout: 10000 });
  check("on the phone the pill opens by itself with it", /Time to rest your eyes/.test(await reminds.innerText()), await reminds.innerText());
  await phone.waitForTimeout(500);
  await shot(phone, "due-390.png");
  await banner.getByRole("button", { name: "Start 20 s" }).click();

  const cover = page.locator(".ch-cover[data-cover=EyeBreak]");
  await cover.getByText("Follow the dot").waitFor({ timeout: 20000 });
  check("Start covers the screen with the countdown and the dot", /Follow the dot/.test(await cover.innerText()) && /\b(20|19|18)\b/.test(await cover.innerText()), await cover.innerText());
  await shot(page, "cover-1440.png");
  await phone.locator(".ch-cover").waitFor({ timeout: 20000 });
  await shot(phone, "cover-390.png");
  const skip = cover.locator(".ch-cover-skip");
  await skip.click({ delay: 50 });
  check("a tap on Skip does not end the break", await cover.isVisible());
  const box = await skip.boundingBox();
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await page.waitForTimeout(1400);
  await page.mouse.up();
  await cover.waitFor({ state: "detached", timeout: 10000 });
  check("holding Skip returns to the app, and it waits in the bar again", await item.waitFor({ timeout: 10000 }).then(() => true, () => false));

  await item.click();
  await pop.getByRole("button", { name: "Remove from the bar" }).click();
  check("Remove from the bar takes it out", await item.waitFor({ state: "detached", timeout: 10000 }).then(() => true, () => false));
  const settings = async (target) => {
    await target.locator(".ms-chip:visible").first().click();
    await target.locator("[data-settings=Chats]").click();
  };
  await page.locator("[data-start-home]").click();
  await settings(page);
  const access = page.locator(".ms-access [data-access='Eye Break']");
  await access.waitFor({ timeout: 20000 });
  check("Settings, Chats lists Eye Break with what it may do", /Know how long I'm in TeaIDE · Show above any app · Cover the screen for up to 20 seconds/.test(await access.innerText()), await access.innerText());
  await shot(page, "access-1440.png");
  await settings(phone);
  await phone.locator(".ms-access [data-access='Eye Break']").waitFor({ timeout: 10000 });
  await shot(phone, "access-390.png");
  await phone.locator(".ms-bar > button").click();
  await access.getByRole("button", { name: "Put back in the bar" }).click();
  check("and puts it back in the bar", await access.getByRole("button", { name: "Put back in the bar" }).waitFor({ state: "detached", timeout: 10000 }).then(() => events().at(-1) !== undefined && events().filter((event) => event.kind === "bar.placed").length === 2, () => false));
  await access.getByRole("button", { name: "Remove access" }).click();
  await access.waitFor({ state: "detached", timeout: 20000 });
  check("Remove access takes Eye Break out of the list", events().some((event) => event.kind === "chat.access_removed" && event.payload.app === "eye-break"));
  await page.locator(".ms-bar > button").click();
  for (const each of [page, phone]) {
    await each.locator('[data-dock="view:threads"]:visible').first().click();
    const row = each.locator(".ch-row[data-chat]:visible").filter({ hasText: asked });
    if ((await row.count()) > 0) await row.first().click();
    await each.locator(".ch-thread").getByText(answer).first().waitFor({ timeout: 20000 });
  }
  check("without access it is nowhere", (await page.locator(".hs-extras").count()) === 0 && (await page.locator(".ch-list", { hasText: "Apps with access" }).count()) === 0);

  const tiny = page.getByRole("region", { name: "Allow Tiny Editor in Chats?" });
  await tiny.waitFor({ timeout: 30000 });
  check("Tiny Editor asks to open changed files", /Open changed files from a chat when you pick it/.test(await tiny.innerText()), await tiny.innerText());
  await tiny.getByRole("button", { name: "Allow access", exact: true }).click();
  const edit = page.locator(".ch-edit").filter({ has: page.locator('.ch-open[data-file="src/marker.ml"]') });
  await reveal(edit);
  await edit.locator(".ch-more").click();
  const menu = edit.locator(".ch-with");
  await menu.waitFor({ timeout: 10000 });
  const choices = await menu.locator(".ch-with-row").allInnerTexts();
  check("Open with lists the built-in Editor first, then Tiny Editor", /^Editor/.test(choices[0] ?? "") && /^Tiny Editor/.test(choices[1] ?? "") && choices.some((choice) => /Always open changed files with Tiny Editor/.test(choice)), JSON.stringify(choices));
  await shot(page, "openwith-1440.png");
  await menu.locator(".ch-with-row", { hasText: /^Tiny Editor/ }).click();
  const beside = page.locator(".ch-beside");
  await beside.waitFor({ timeout: 20000 });
  const shows = await page
    .waitForFunction(() => /\+ let marker = 42/.test(document.querySelector(".ch-beside")?.innerText ?? ""), null, { timeout: 20000 })
    .then(() => true, () => false);
  check("Tiny Editor opens beside the chat with the file's change", shows && /src\/marker\.ml/.test(await beside.innerText()), await beside.innerText());
  check("the widget was handed file.changed", events().some((event) => event.kind === "chat.handed" && event.payload.subject[0] === "file.changed" && event.payload.subject[1].path === "src/marker.ml"));
  await shot(page, "tiny-1440.png");

  await edit.locator(".ch-more").click();
  await menu.locator(".ch-with-row", { hasText: "Always open changed files with Tiny Editor" }).click();
  await page.waitForFunction(() => /opens in/.test(document.querySelector(".ch-edit")?.innerText ?? ""), null, { timeout: 20000 }).catch(() => {});
  check("Always is kept for the person and the line says where it opens", events().some((event) => event.kind === "chat.opener_set" && event.payload.widget === "TinyEditor") && /opens in\s*Tiny Editor/.test(await edit.innerText()), await edit.innerText());
  await beside.locator(".ch-beside-close").click();
  await beside.waitFor({ state: "detached", timeout: 10000 });
  await edit.locator(".ch-open").click();
  check("then a click on the line opens Tiny Editor", await beside.waitFor({ timeout: 10000 }).then(() => true, () => false));

  const phoneEdit = phone.locator(".ch-edit").filter({ has: phone.locator('.ch-open[data-file="src/marker.ml"]') });
  await reveal(phoneEdit);
  await phoneEdit.locator(".ch-more").click();
  await phoneEdit.locator(".ch-with").waitFor({ timeout: 10000 });
  await shot(phone, "openwith-390.png");
  await phone.close();
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
  if (page) console.log("thread: " + (await page.locator(".ch-main").first().innerText().catch(() => "")).slice(0, 1500));
  console.log("page errors: " + errors.join(" | ").slice(0, 2000));
  if (page && screenshots) await page.screenshot({ path: join(screenshots, "failure.png") }).catch(() => {});
} finally {
  if (browser) await browser.close();
  try {
    invoke(["daemon", "stop"]);
  } catch {}
}
console.log(failed === 0 ? "chat-api: all passed" : `chat-api: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
