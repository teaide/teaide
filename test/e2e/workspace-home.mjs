// The Home workspace pack (packs/home) on a taxonomy clone with the replay agents: the home screen of the mock-ups F
// (desktop), G (an app from the dock, Chats), M (Waiting for you) and the phone. The journey: on a calm Home the first
// page is the prompt over the first screen of widgets, Waiting for you first; a goal written in the prompt starts an
// agent, which shows on the widgets' page as a live activity; its question rises as the decision card in the middle of
// the first page, a page of its own again, and takes its place on the widgets' page; answering it from the card;
// the dots, → and ← turn the pages; Edit home takes a widget off and puts it back; Chats opens full screen from the
// dock under G's bar, with the threads at the left; the switcher (⌥Tab) and Home (⌘Esc). Then one geometry sweep over
// 360, 390, 430, 768, 820, 1024, 1180, 1440 and 1920: nothing leaves the window, nothing overlaps, no text is cut, every
// tap target is 44 px on a phone; screenshots of F and G at 390, 820 and 1440. No page errors.
// Usage: node workspace-home.mjs [build dir] [screenshots dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, existsSync, readFileSync, writeFileSync, rmdirSync, symlinkSync, unlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};

const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}
const modules = join(tmpdir(), "teaide-taxonomy-modules");
if (!existsSync(join(modules, "node_modules/typescript/package.json"))) {
  mkdirSync(modules, { recursive: true });
  copyFileSync(join(source, "package.json"), join(modules, "package.json"));
  execFileSync("npm", ["install", "--no-audit", "--no-fund", "--ignore-scripts", "--legacy-peer-deps"], { cwd: modules, stdio: "ignore" });
}
const project = mkdtempSync(join(tmpdir(), "teaide-home-"));
rmdirSync(project);
execFileSync("git", ["clone", "-q", source, project]);
const newChatHere = () => page.getByRole("button", { name: "New chat in " + basename(project), exact: true }).dispatchEvent("click");
symlinkSync(join(modules, "node_modules"), join(project, "node_modules"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\nnode_modules\n", { flag: "a" });
mkdirSync(join(project, "widgets"));
copyFileSync(join(here, "fixtures/QueryLab.elm"), join(project, "widgets/QueryLab.elm"));
mkdirSync(join(project, ".teaide"));
const taxonomyReplay = join(root, "demo/agents/taxonomy.json");
const titledReplay = join(project, ".teaide/titled-replay.json");
const widgetTitle = "2048 puzzle";
const replay = JSON.parse(readFileSync(taxonomyReplay, "utf8"));
const game = replay.widgets.find(({ widget }) => widget === "2048");
const draft = game.turns[0];
const declaration = draft.reply.indexOf("module Game2048 exposing (main)");
draft.reply.splice(declaration + 1, 0, `{-| Display title: ${widgetTitle} -}`);
game.turns = [{ ...draft, wait: 6 }, { ...draft, wait: 1 }];
replay.widgets.push({
  widget: "queue scenario",
  turns: [{ ...draft, wait: 4, reply: draft.reply.map(line => line.replace("module Game2048 ", "module QueueDemo ")) }],
});
replay.widgets.unshift({
  widget: "Keep the queue scenario compact.",
  turns: [{ ...draft, wait: 1, reply: draft.reply.map(line =>
    line.replace("module Game2048 ", "module QueueDemo ").replace("2048 puzzle", "Compact 2048"),
  ) }],
});
const forecastRequest = "Make a widget with a chart from a live weather forecast";
const forecastFollowup = "Make the widget then";
replay.widgets.unshift(
  { widget: forecastRequest, turns: [{ reply: "Needs: A live forecast source is required." }] },
  { widget: forecastFollowup, turns: [{ reply: "Needs: The live forecast source is still required." }] },
);
const navigationExample = "Open the navigation fixture project";
const navigationMissing = join(project, "missing-workspace");
const navigationQuestion = "I didn't find the navigation fixture on this computer. Where is it? A folder or a link works.";
const navigationFailed = "There is no folder at " + navigationMissing + ".";
const navigationProgram = (call) => [
  "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "import Node", "", "", "main : Task String String", "main =", call,
  '        |> mapErr (\\_ -> "it did not answer")', "```",
];
replay.goals.unshift({
  goal: navigationExample,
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
  }, { reply: navigationProgram(`    Node.askPerson { question = "${navigationQuestion}" }`) },
  { reply: navigationProgram(`    Node.openProject { path = "${navigationMissing}" }`) },
  { reply: ["```json", JSON.stringify({ target: "project", no_work: navigationFailed }), "```"] }],
});
writeFileSync(titledReplay, JSON.stringify(replay));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: titledReplay }));
execFileSync("node", [join(root, "demo/agents/threads.mjs"), taxonomyReplay, project], { env: { ...process.env, TEAIDE_NAME: "Owen" } });

const config = mkdtempSync(join(tmpdir(), "teaide-config-"));
const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy", TEAIDE_CONFIG: config },
});
process.on("exit", () => child.kill());
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const context = await browser.newContext({ viewport: { width: 1440, height: 900 } });
const page = await context.newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(`${e}\n${e.stack ?? ""}`));
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shoot = async (name, target = page) => {
  if (shots) {
    mkdirSync(shots, { recursive: true });
    await target.screenshot({ path: join(shots, `${name}.png`) });
  }
};
const toWidgets = async (tab) => {
  if (await tab.evaluate(() => !!document.querySelector("x-pages > .hs-first:first-child"))) {
    await tab.locator(".hs-dot").nth(1).click();
    await tab.waitForFunction(() => document.querySelector(".hs-dot-current") === document.querySelectorAll(".hs-dot")[1], null, { timeout: 5000 }).catch(() => {});
  }
  await tab.waitForTimeout(700);
};
const shownPage = () => page.evaluate(() => [...document.querySelectorAll(".hs-dot")].findIndex((dot) => dot.classList.contains("hs-dot-current")));

const fresh = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
await fresh.goto(url);
check("a new person's first load is the home screen: the default workspace is Home", await fresh.waitForFunction(() => !!document.querySelector(".wb-home .hs-dock [data-dock]"), null, { timeout: 60000 }).then(() => true, () => false));
await fresh.route("**/connect.js", async (route) => {
  const response = await route.fetch();
  const script = await response.text();
  const delivery = 'tell(["frames", frames])';
  if (!script.includes(delivery)) throw new Error("display-frame delivery was not found");
  await route.fulfill({
    response,
    body: script.replace(delivery, 'tell(["frames", frames.map(({ surface, tree }) => ({ surface, tree }))])'),
  });
});
await fresh.reload();
check("Home draws with frames from a host that omits the version", await fresh.locator(".wb-home .hs-dock [data-dock]").first().waitFor({ timeout: 30000 }).then(() => true, () => false));
await fresh.context().close();

await page.goto(`${url}&workspace=home`);
check("the home screen draws: the prompt, the dots, the dock", await settled(() => !!document.querySelector(".wb-home #hs-ask-top") && document.querySelectorAll(".hs-dot").length >= 1 && document.querySelectorAll(".hs-dock [data-dock]").length === 4, null, 30000));
check("the dock holds Chats, Editor, Terminal and the Store, each a glyph and a word", await page.evaluate(() => [...document.querySelectorAll(".hs-dock .hs-word")].map((word) => word.textContent).join(",")) === "Chats,Editor,Terminal,Store");
const calm = await page.evaluate(() => {
  const first = document.querySelector("x-pages").children[0];
  const ask = first.querySelector("#hs-ask-top")?.getBoundingClientRect();
  const tile = first.querySelector(".hs-cell [data-widget]");
  const box = tile?.getBoundingClientRect();
  return {
    widgets: first.matches(".hs-widgets"),
    tile: tile?.dataset.widget ?? "",
    under: !!ask && !!box && box.top >= ask.bottom,
    calm: !!document.querySelector(".hs-calm"),
    prompt: ask ? [Math.round(ask.height), Math.round(ask.top), Math.round(ask.left + ask.width / 2)] : [],
  };
});
check("on a calm Home the first page is the prompt over the widgets, Waiting for you the first tile under it, and no calm line", calm.widgets && /WaitingForYou$/.test(calm.tile) && calm.under && !calm.calm, JSON.stringify(calm));
check("M's prompt: 48 high at 80, centred over the grid", JSON.stringify(calm.prompt) === JSON.stringify([48, 80, 720]), JSON.stringify(calm.prompt));
const dock = await page.evaluate(() => {
  const box = document.querySelector(".hs-dock").getBoundingClientRect();
  const square = document.querySelector(".hs-dock .hs-square").getBoundingClientRect();
  return [Math.round(innerHeight - box.bottom), Math.round(box.left + box.width / 2), square.width, square.height, getComputedStyle(document.querySelector(".hs-dock")).borderRadius, getComputedStyle(document.querySelector(".hs-dock .hs-square")).borderRadius];
});
check("F's dock: 24 from the bottom, centred, 48 px squares rounded 14 in a bar rounded 20", JSON.stringify(dock) === JSON.stringify([24, 720, 48, 48, "20px", "14px"]), JSON.stringify(dock));
await shoot("home-calm-1440");

// a goal from the prompt: its agent on the widgets' page, then its question as the decision card
await page.locator("#hs-ask-top").click();
await page.keyboard.type("Fix the posts API crash after the Prisma migration");
await page.keyboard.press("Enter");
check("the goal's agent shows on the widgets' page as a live activity", await settled(() => !!document.querySelector('.hs-widgets [data-widget^="agent:"] .hs-agent-name'), null, 60000), await page.evaluate(() => document.querySelector(".hs-widgets")?.innerText ?? "none"));
check("its question rises as the decision card in the middle of the first page, a page of its own, and the person stays on it", await settled(() => !!document.querySelector("x-pages > .hs-first:first-child .hs-decision.hs-rising") && document.querySelector(".hs-dot-current") === document.querySelectorAll(".hs-dot")[0], null, 90000));
await page.waitForTimeout(600);
check("the first page is the prompt alone over the card", await page.evaluate(() => /Tell an agent what to do/.test(document.querySelector(".hs-first .hs-prompt-top #hs-ask-top")?.placeholder ?? "") && !document.querySelector(".hs-first .hs-cell")));
const swipe = await page.locator("x-pages").evaluate(strip => {
  const first = strip.querySelector(".hs-first .hs-ask");
  const next = strip.querySelector(".hs-widget-prompt .hs-ask");
  const widget = strip.querySelector(".hs-widgets [data-widget]");
  const lefts = () => [first, next, widget].map(node => node.getBoundingClientRect().left);
  strip.style.scrollSnapType = "none";
  const before = lefts();
  const start = strip.scrollLeft;
  strip.scrollLeft = strip.clientWidth / 4;
  const distance = strip.scrollLeft - start;
  return { distance, moved: lefts().map((left, index) => before[index] - left) };
});
check("both prompts and the widgets move with their own slide during an in-progress swipe", swipe.distance > 0 && swipe.moved.every(distance => Math.abs(distance - swipe.distance) < 1), JSON.stringify(swipe));
check("an interrupted swipe settles on the current page with no part of the next page showing", await settled(() => {
  const strip = document.querySelector("x-pages");
  return Math.abs(strip.scrollLeft - strip.children[0].offsetLeft) < 1;
}, null, 5000));
await page.locator("x-pages").evaluate(strip => strip.style.removeProperty("scroll-snap-type"));
const prompt = await page.evaluate(() => {
  const box = document.querySelector(".hs-prompt-top .hs-ask").getBoundingClientRect();
  return [box.width, box.height, box.top, Math.round(box.left + box.width / 2)];
});
check("F's prompt: 560 × 48 at 80, centred", JSON.stringify(prompt) === JSON.stringify([560, 48, 80, 720]), JSON.stringify(prompt));
const card = await page.evaluate(() => {
  const box = document.querySelector(".hs-rising").getBoundingClientRect();
  return [Math.round(box.width), Math.round(box.height), Math.round(box.top), Math.round(box.left + box.width / 2), getComputedStyle(document.querySelector(".hs-rising")).borderTopColor];
});
check("F's decision card: 620 × 220 at 300, centred, a magenta top", JSON.stringify(card) === JSON.stringify([620, 220, 300, 720, "rgb(255, 126, 182)"]), JSON.stringify(card));
check("the agent that needs you is its decision card in place on the widgets' page", await settled(() => !!document.querySelector('.hs-widgets .hs-cell[data-size="card"] .hs-decision'), null, 10000));
await shoot("home-decision-1440");

// the goal's question while another app is open: Open chat on its notice opens the goal's chat in Chats, not the old
// goal page, with no raw planner JSON and the thread inset from the app's edge
await page.locator('.hs-dock [data-dock="view:explorer"]').click();
check("inside an app the goal's question waits as a notice with Open chat", await settled(() => !!document.querySelector('.hs-banner [data-answer="Open chat"]'), null, 20000), await page.evaluate(() => document.querySelector(".hs-system")?.innerText ?? "none"));
await page.locator('.hs-banner [data-answer="Open chat"]').click();
check("Open chat opens the goal's own chat in Chats", await settled(() => !!document.querySelector('.hs-appbar[data-app="view:threads"]') && /posts API crash/.test(document.querySelector(".ch-title")?.innerText ?? ""), null, 15000), await page.evaluate(() => `${document.querySelector(".hs-appbar")?.dataset.app ?? "no app"} ${document.querySelector(".hs-appbar")?.innerText ?? ""}`));
const opened = async (tab) => tab.evaluate(() => {
  const body = document.querySelector(".hs-app-body")?.getBoundingClientRect();
  const turn = document.querySelector(".ch-thread [data-turn]")?.getBoundingClientRect();
  return {
    json: /"(target|question|options|tasks|no_work)"\s*:/.test(document.querySelector(".hs-app")?.innerText ?? ""),
    inset: body && turn ? Math.round(turn.left - body.left) : -1,
  };
});
await settled(() => !!document.querySelector(".ch-thread [data-turn]"));
const chatOpened = await opened(page);
check("the goal's chat shows no raw planner JSON, and its turns sit at least 16 px in from the app's edge", !chatOpened.json && chatOpened.inset >= 16, JSON.stringify(chatOpened));
check("its question is asked once on screen: in the thread, with no notice repeating it over the chat", await settled(() => !!document.querySelector(".ch-thread .ch-decision") && ![...document.querySelectorAll(".hs-banner .hs-held-text")].some((text) => text.textContent === document.querySelector(".ch-thread .ch-decision-question")?.textContent), null, 10000), await page.evaluate(() => document.querySelector(".hs-system")?.innerText ?? "none"));
await shoot("goal-chat-1440");
await page.setViewportSize({ width: 390, height: 844 });
await page.waitForTimeout(600);
const narrowOpened = await opened(page);
check("at 390 too: no raw planner JSON, turns inset from the edge", !narrowOpened.json && narrowOpened.inset >= 16, JSON.stringify(narrowOpened));
await shoot("goal-chat-390");
await page.setViewportSize({ width: 1440, height: 900 });
await page.waitForTimeout(600);
await page.locator(".ch-list-back").click();
check("All chats goes back to the chats' full-width directory", await settled(() => document.querySelector(".ch-list")?.clientWidth === innerWidth, null, 5000));
await page.locator(".hs-appbar [data-start-home]").click();
check("Home goes back to the home screen with the card still waiting", await settled(() => !!document.querySelector(".hs-at-home") && !!document.querySelector(".hs-decision"), null, 10000));

// the pages: the dots, the arrow keys
await page.locator(".hs-dot").nth(1).click();
check("a dot turns to its page", await settled(() => document.querySelector(".hs-dot-current") === document.querySelectorAll(".hs-dot")[1] && Math.abs(document.querySelector(".hs-pages").scrollLeft - innerWidth) < 2, null, 5000));
await page.waitForTimeout(600);
const grid = await page.evaluate(() => {
  const box = document.querySelector(".hs-grid").getBoundingClientRect();
  const cell = document.querySelector('.hs-cell[data-size="small"]').getBoundingClientRect();
  return [Math.round(box.width), Math.round(box.top), Math.round(box.left + box.width / 2), Math.round(cell.height)];
});
const band = await page.evaluate(() => Math.round(document.querySelector(".hs-system-home .hs-banner")?.getBoundingClientRect().bottom ?? 0));
check("F's grid: 1104 wide, centred, 132 px rows, at 208 or below the banner when one waits, never under it", grid[0] === 1104 && grid[2] === 720 && grid[3] === 132 && grid[1] === Math.max(208, band + 16), JSON.stringify([...grid, band]));
await shoot("home-widgets-1440");
await page.locator("body").click({ position: { x: 4, y: 450 } });
await page.keyboard.press("ArrowLeft");
check("← turns back to the first page", await settled(() => document.querySelector(".hs-dot-current") === document.querySelectorAll(".hs-dot")[0], null, 5000));
await page.keyboard.press("ArrowRight");
check("→ turns to the widgets", await settled(() => document.querySelector(".hs-dot-current") === document.querySelectorAll(".hs-dot")[1], null, 5000));

// Edit home: take a widget off, put it back
await page.locator("[data-edit-home]").click();
check("Edit home shows a remove button on each widget", await settled(() => document.querySelectorAll(".hs-remove").length >= 2, null, 5000));
check("Edit home offers more than four to add, widgets before the shell's own views", await page.evaluate(() => {
  const keys = [...document.querySelectorAll("[data-add]")].map((chip) => chip.dataset.add);
  return keys.length > 4 && keys.lastIndexOf(keys.findLast((key) => key.startsWith("tab:"))) < keys.findIndex((key) => key.startsWith("view:"));
}), await page.evaluate(() => [...document.querySelectorAll("[data-add]")].map((chip) => chip.dataset.add).join(", ")));
const removed = await page.evaluate(() => document.querySelector(".hs-remove").dataset.remove);
await page.locator(".hs-remove").first().dispatchEvent("click");
check("removing takes the widget off and offers it to add back", await settled((key) => !document.querySelector(`.hs-cell [data-widget="${key}"]`) && !!document.querySelector(`[data-add="${key}"]`), removed, 10000), removed);
await page.locator(`[data-add="${removed}"]`).dispatchEvent("click");
check("adding puts it back", await settled((key) => !!document.querySelector(`.hs-cell [data-widget="${key}"]`), removed, 10000));
await page.locator("[data-edit-home]").click();

// the decision answered from the card
await page.locator(".hs-dot").first().click();
await page.waitForTimeout(500);
await page.locator(".hs-rising .hs-primary").click();
check("answering from the card takes it away", await settled(() => !document.querySelector(".hs-rising"), null, 20000));

// the system layer: the agent's consent drops in as G's banner at the top right, one at a time, over the home screen
check("the agent's consent arrives as G's banner, answerable in place with the review's own grants: Allow once first, then Deny and Review", await settled(() => {
  const banner = document.querySelector('.hs-system .hs-banner[data-held^="consent:"]');
  return !!banner && /▲ Needs you · .+ · system/.test(banner.querySelector(".hs-held-about")?.textContent ?? "") && banner.querySelector("[data-answer]")?.dataset.answer === "Allow once" && ["Deny", "Review"].every((label) => !!banner.querySelector(`[data-answer="${label}"]`));
}, null, 120000), await page.evaluate(() => document.querySelector(".hs-system")?.innerText ?? "none"));
await page.waitForTimeout(400);
const banner = await page.evaluate(() => {
  const element = document.querySelector(".hs-banner");
  const box = element.getBoundingClientRect();
  const style = getComputedStyle(element);
  return [Math.round(box.width), Math.round(box.top), Math.round(innerWidth - box.right), style.borderRadius, style.backgroundColor, document.querySelectorAll(".hs-banner").length];
});
const overWidgets = await page.evaluate(() => !!document.querySelector("x-pages > .hs-widgets:first-child"));
check("G's banner: 380 wide, 64 down (140 when page 1 is the widgets, under M's wide prompt) and 16 in at the right, rounded 14, #393939, and only one", JSON.stringify(banner) === JSON.stringify([380, overWidgets ? 140 : 64, 16, "14px", "rgb(57, 57, 57)", 1]), JSON.stringify(banner));
check("no toast stack: nothing in #notices in the Home workspace", await page.evaluate(() => !document.querySelector("#notices > *")));
const intercepted = (target = page) =>
  target.evaluate(() => {
    const caught = [];
    for (let x = 4; x < innerWidth; x += 37)
      for (let y = 4; y < innerHeight; y += 37) {
        const hit = document.elementFromPoint(x, y);
        if (hit && (hit.matches(".hs-system, #notices") || (hit.closest(".hs-system") && !hit.closest(".hs-banner, .hs-agents, .hs-island")))) caught.push(`${x},${y} ${hit.className || hit.id}`);
      }
    return caught;
  });
const caught = await intercepted();
check("the system layer takes the pointer only inside its cards", caught.length === 0, caught.slice(0, 6).join("; "));
await shoot("home-consent-1440");

// Chats from the dock: G's bar, the threads at the left, the composer under the thread
await page.locator('.hs-dock [data-dock="view:threads"]').click();
await page.waitForTimeout(600);
check("Chats opens full screen under G's bar with Home, the switcher and the agents at work", await settled(() => !!document.querySelector('.hs-appbar[data-app="view:threads"]') && /Home/.test(document.querySelector(".hs-appbar")?.innerText ?? "") && !!document.querySelector("[data-start-switch]") && /agents? working/.test(document.querySelector(".hs-appbar-live")?.innerText ?? ""), null, 10000));
const switchKey = await page.evaluate(() => document.querySelector("[data-start-switch]").textContent.trim());
check("the switcher shows the key it uses (⌥Tab)", switchKey === "⌥Tab", switchKey);
check("Chats opens on its full-width directory", await page.evaluate(() => document.querySelector(".ch-list").clientWidth === innerWidth && !document.querySelector("textarea.ch-wide").getBoundingClientRect().width));
check("the threads list with a word for each", await settled(() => document.querySelectorAll(".ch-row[data-chat] .ch-row-word").length > 0, null, 15000));
await shoot("chats-directory-1440");
await page.locator(".ch-row[data-chat]").first().dispatchEvent("click");
check("a thread opens in the middle column with its turns, and no modal over it", await settled(() => document.querySelectorAll(".ch-thread [data-turn]").length > 0 && !document.querySelector("cds-modal[open]"), null, 15000));
check("the 52 px app bar, and the chat's title centred over the conversation when its panel is open", await page.evaluate(() => {
  const middle = selector => { const box = document.querySelector(selector).getBoundingClientRect(); return (box.left + box.right) / 2; };
  return document.querySelector(".hs-appbar").getBoundingClientRect().height === 52 &&
    !!document.querySelector(".ch-with-panel .ch-list-back") &&
    Math.abs(middle(".ch-title") - middle(".ch-main")) < 1;
}));
await shoot("chats-1440");
const overApp = await page.evaluate(() => {
  const banner = document.querySelector(".hs-banner")?.getBoundingClientRect();
  const bar = document.querySelector(".hs-appbar").getBoundingClientRect();
  return banner ? [Math.round(banner.top - bar.bottom), Math.round(innerWidth - banner.right)] : null;
});
check("inside an app the consent is a strip under the app bar, in the app's flow: the app starts below it, never under it", JSON.stringify(overApp) === JSON.stringify([8, 16]) && (await page.evaluate(() => !!document.querySelector(".hs-app > .hs-banner + .hs-app-body"))), JSON.stringify(overApp));
const caughtInApp = await intercepted();
check("inside an app the system layer takes the pointer only inside its cards", caughtInApp.length === 0, caughtInApp.slice(0, 6).join("; "));
await page.locator(".hs-appbar-live").click();
check("the agents at work open from the app bar with Stop, in the banner's place", await settled(() => !!document.querySelector(".hs-agents .hs-stop") && !document.querySelector(".hs-banner"), null, 5000), await page.evaluate(() => document.querySelector(".hs-system")?.innerText ?? "none"));
await page.locator(".hs-appbar-live").click();
check("folding them brings the banner back", await settled(() => !document.querySelector(".hs-agents") && !!document.querySelector(".hs-banner"), null, 5000));
await page.locator(".hs-banner").getAttribute("data-held");
await page.locator(".hs-banner .hs-aside").click();
check("Not now puts the consent aside: the banner leaves and nothing replaces it", await settled(() => !document.querySelector(".hs-banner"), null, 5000));

// G's chats on the replay agents: every row's state, the goal from the home screen as a chat, a new chat routed as the
// command line routes words (a goal), its finished steps, the step it takes live and its decision inline, answered in
// place; then a widget made in a chat with Pin to home
const standing = /^(needs you|working|failed)?$/;
const words = await page.evaluate(() => [...document.querySelectorAll(".ch-row[data-chat]")].map((row) => row.dataset.standing));
check("only working chats, chats waiting for the person, and failures show a status", words.length > 0 && words.every((word) => standing.test(word)), words.join(", "));
check("the goal written on the home screen is a chat of its own", await settled(() => [...document.querySelectorAll('.ch-row[data-chat^="goal:"] .ch-row-title')].some((title) => /posts API crash/.test(title.textContent)), null, 15000));
await page.locator('.ch-row[data-chat^="goal:"]').filter({ hasText: "posts API crash" }).first().dispatchEvent("click");
check(
  "its thread shows the goal and the answer given on the home screen as the person's words, with no step history",
  await settled(() => document.querySelectorAll(".ch-thread .ch-you").length >= 2 && !document.querySelector('.ch-thread [data-steps="done"]'), null, 20000),
  await page.evaluate(() => document.querySelector(".ch-thread")?.innerText.slice(0, 300) ?? "none"),
);
check("a deferred agent permission stays reviewable in its own thread instead of Working", await settled(() =>
  [...document.querySelectorAll(".ch-thread [data-filed]")].some((line) => line.querySelector("button")?.textContent === "Review")
  && !document.querySelector(".ch-thread .ch-decision") && !document.querySelector('.ch-thread [data-steps="doing"]'), null, 5000));
await page.evaluate(() => {
  window.teaideDoing = [];
  new MutationObserver(() => {
    for (const line of document.querySelectorAll('.ch-thread [data-steps="doing"]')) {
      window.teaideDoing.push({ text: line.textContent, spinner: line.querySelector(".ch-spin") !== null });
    }
  }).observe(document.body, { subtree: true, childList: true, characterData: true });
});
await newChatHere();
await page.locator("textarea.ch-wide").fill("Fix the posts API crash again: the Prisma migration broke it");
await page.locator("textarea.ch-wide").press("Enter");
check("a new chat's words to change something start a goal in the chat, which stays picked", await settled(() => !!document.querySelector('.ch-row.ch-on[data-chat]') && /again/.test(document.querySelector(".ch-thread")?.innerText ?? ""), null, 30000));
check("its agent's decision shows inline as G's card, once", await settled(() => document.querySelectorAll(".ch-thread .ch-decision").length === 1 && /Needs you/.test(document.querySelector(".ch-decision")?.innerText ?? ""), null, 90000), await page.evaluate(() => document.querySelector(".ch-thread")?.innerText.slice(-300) ?? "none"));
check("and the chat's row says it needs you", await settled(() => document.querySelector(".ch-row.ch-on")?.dataset.standing === "needs you"), await page.evaluate(() => document.querySelector(".ch-row.ch-on")?.dataset.standing ?? "no picked row"));
const folds = await page.evaluate(() =>
  [...document.querySelectorAll(".ch-thread .ch-steps")].map((group) => {
    const closed = !group.open;
    group.open = true;
    return { closed, summary: group.querySelector(":scope > summary").textContent };
  }),
);
check("action lines in a row fold into one closed summary line that counts them", folds.every((fold) => fold.closed && /^([A-Z][a-z ]* \d+ [a-z]+(, [a-z ]+ \d+ [a-z]+)*|Worked for (\d+ min )?\d+ s, \d+ steps|\d+ earlier steps?|Read .+)$/.test(fold.summary)), JSON.stringify(folds));
const acted = await page.evaluate(() => [...document.querySelectorAll(".ch-thread .ch-act:not(.ch-open):has(.ch-act-verb)")].map((line) => line.querySelector("summary")?.innerText ?? line.innerText));
const opening = await page.evaluate(() => [...document.querySelectorAll(".ch-thread .ch-open")].map((line) => `${line.dataset.opens} ${line.querySelector(".ch-act-verb")?.textContent} ${line.dataset.file}`));
check("what it did before asking reads as plain action lines, with no status glyphs; a file read or edited is a line that opens it", acted.every((line) => /^(Read|Searched|Ran|Edited|Used) .+/.test(line)) && opening.every((line) => /^(file Read|diff (Edited|Created)) \S+$/.test(line)) && !/[◐✓▲✕]/.test(await page.locator(".ch-thread").innerText()), [...acted, ...opening].join(" | "));
const inlineCard = await page.evaluate(() => {
  const box = document.querySelector(".ch-decision").getBoundingClientRect();
  return [Math.round(box.width), getComputedStyle(document.querySelector(".ch-decision")).borderTopColor, getComputedStyle(document.querySelector(".ch-decision .hs-primary")).height];
});
check("G's inline card: the thread's 760 px, a magenta top, 36 px answers", JSON.stringify(inlineCard) === JSON.stringify([760, "rgb(255, 126, 182)", "36px"]), JSON.stringify(inlineCard));
await shoot("chats-decision-1440");
const choice = await page.evaluate(() => document.querySelector(".ch-decision .hs-primary").textContent);
await page.locator(".ch-decision .hs-primary").click();
check("answering in the thread answers the agent: the card goes, the choice stays as the person's words", await settled((said) => !document.querySelector(".ch-thread .ch-decision") && [...document.querySelectorAll(".ch-thread .ch-you")].some((bubble) => bubble.textContent === said), choice, 20000), choice);
check("the row says it needs you only while one of its agents still waits for a permission", await settled(() => document.querySelector(".ch-row.ch-on")?.dataset.standing !== "needs you" || [...document.querySelectorAll(".ch-thread [data-filed]")].some((line) => line.querySelector("button")?.textContent === "Review"), null, 20000));
check("the agent's live step shows text beside a spinner", await settled(() => window.teaideDoing.some(({ text }) => /^[A-Z]/.test(text) && !/Sending/.test(text)) && window.teaideDoing.every(({ spinner }) => spinner), null, 60000), await page.evaluate(() => [...new Set(window.teaideDoing.map(({ text }) => text))].join(" | ")));
await newChatHere();
await page.locator("textarea.ch-wide").fill("make a 2048 widget for the IDE");
await page.locator("textarea.ch-wide").press("Enter");
await page.locator(".ch-live strong").getByText(/Drafting the widget/).waitFor();
check("while the agent works, the composer keeps its words and its place, and Send becomes Stop", await settled(() => {
  const send = document.querySelector(".ch-composer .ch-send");
  return /^Message /.test(document.querySelector("textarea.ch-wide")?.placeholder ?? "") && send?.getAttribute("aria-label") === "Stop" && getComputedStyle(send).backgroundColor === "rgb(57, 57, 57)" &&
    !document.querySelector(".ch-send-now, .ch-shortcut, .ch-live button");
}, null, 10000), await page.evaluate(() => document.querySelector("textarea.ch-wide")?.placeholder));
const correction = "Keep the layout compact.";
await page.locator("textarea.ch-wide").fill(correction);
await page.locator("textarea.ch-wide").press("Enter");
const heldBack = page.getByRole("region", { name: "Message queue" }).getByText(correction, { exact: true });
await settled((said) => !!document.querySelector('[aria-label="Message queue"]')?.textContent.includes(said) ||
  ([...document.querySelectorAll(".ch-thread .ch-you")].some((bubble) => bubble.textContent === said) && ![...document.querySelectorAll('.ch-thread [data-steps="doing"] strong')].some((line) => line.textContent === "Sending")), correction, 30000);
if (await heldBack.isVisible()) await page.locator("textarea.ch-wide").press("Enter");
check("a correction during a widget build appears as a chat message", await page.locator(".ch-thread .ch-you").filter({ hasText: correction }).waitFor().then(() => true, () => false));
check("a widget asked for in a chat is made there: G's widget card with Pin to home", await settled(() => /Pin to home/.test(document.querySelector('.ch-thread .ch-made[data-made="Game2048"] .ch-pin')?.textContent ?? ""), null, 120000), await page.evaluate(() => document.querySelector(".ch-thread")?.innerText.slice(-300) ?? "none"));
const makerPrompts = readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").trim().split("\n").map(line => JSON.parse(line));
check("the widget maker received the correction before offering the result", makerPrompts.some(turn => turn.cue.startsWith("widget:") && turn.last.includes(correction)));
check("the widget card displays its title and can still be addressed by its module", (await page.locator('.ch-made[data-made="Game2048"] .ch-made-name').textContent()) === widgetTitle);
if (shots) await page.screenshot({ path: join(shots, "chats-widget-1440.png"), animations: "disabled" });
await page.locator(".ch-made .ch-pin").dispatchEvent("click");
check("Pin to home puts it on the home screen through the home edits", await settled(() => /On home/.test(document.querySelector(".ch-made .ch-pin")?.textContent ?? ""), null, 10000));
check("the maker's review shows inline in the same chat", await settled(() => /Keep it\?/.test(document.querySelector(".ch-thread .ch-decision")?.innerText ?? ""), null, 20000), await page.evaluate(() => document.querySelector(".ch-thread")?.innerText.slice(-200) ?? "none"));
await page.locator(".ch-thread .ch-decision .hs-primary").dispatchEvent("click");
check("keeping it there answers the maker, and its chat no longer needs you", await settled(() => !document.querySelector(".ch-thread .ch-decision") && document.querySelector(".ch-row.ch-on")?.dataset.standing !== "needs you", null, 30000), await page.evaluate(() => [...document.querySelectorAll(".ch-row[data-chat]")].map((row) => `${row.innerText} ${row.dataset.standing}`).join(" | ")));
await page.locator("textarea.ch-wide").fill("A draft for this chat");
await page.locator('.ch-made[data-made="Game2048"]').getByRole("button", { name: "Open", exact: true }).click();
check("Open shows the widget and a way back to the chat", await settled(() => !!document.querySelector('.hs-appbar[data-app="tab:doc:widget:Game2048"] .hs-app-back'), null, 20000));
await shoot("widget-back-1440");
await page.getByRole("button", { name: "Back to chat", exact: true }).click();
check("Back restores the same chat and draft", await settled(() => !!document.querySelector('.ch-made[data-made="Game2048"]') && document.querySelector("textarea.ch-wide")?.value === "A draft for this chat", null, 20000));
{
  const phone = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, reducedMotion: "reduce" });
  await phone.goto(`${url}&workspace=home`);
  await phone.locator('.hs-tray [data-dock="view:threads"]').click();
  await phone.locator(".ch-row[data-chat]").filter({ hasText: "make a 2048 widget for the IDE" }).first().click();
  check("the widget card displays its title on a phone", (await phone.locator('.ch-made[data-made="Game2048"] .ch-made-name').textContent()) === widgetTitle);
  await shoot("chats-widget-390", phone);
  await phone.locator('.ch-made[data-made="Game2048"]').getByRole("button", { name: "Open", exact: true }).click();
  const back = phone.getByRole("button", { name: "Back to chat", exact: true });
  await back.waitFor();
  check("on a phone the widget's Back control has a full touch target", await back.evaluate(node => node.getBoundingClientRect().height >= 44));
  await shoot("widget-back-390", phone);
  await back.click();
  check("on a phone Back goes to the widget's chat", await phone.locator('.ch-made[data-made="Game2048"]').waitFor().then(() => true, () => false));
  await phone.close();
}
await page.keyboard.down("Alt");
await page.keyboard.press("Tab");
check("⌥Tab shows the switcher", await settled(() => !!document.querySelector(".hs-switcher .hs-card"), null, 5000));
await page.keyboard.up("Alt");
await page.locator(".hs-appbar [data-start-home]").click().catch(() => {});
await page.keyboard.press("Meta+Escape");
check("Home (⌘Esc) goes back to the home screen", await settled(() => !!document.querySelector(".hs-at-home"), null, 5000));

// one geometry sweep over the widths, with F and G drawn at each
const widths = [
  [360, 740],
  [390, 844],
  [430, 932],
  [768, 1024],
  [820, 1180],
  [1024, 768],
  [1180, 820],
  [1440, 900],
  [1920, 1080],
];
const geometry = () => {
    const problems = [];
    const visible = (element) => {
      const style = getComputedStyle(element);
      const box = element.getBoundingClientRect();
      return style.display !== "none" && style.visibility !== "hidden" && box.width > 0 && box.height > 0 && box.right > 0 && box.left < innerWidth;
    };
    if (document.documentElement.scrollWidth > innerWidth + 1) problems.push(`page wider than the window: ${document.documentElement.scrollWidth}`);
    const pieces = [".hs-top .hs-edit", ".hs-prompt-top .hs-ask", ".hs-widget-prompt .hs-ask", ".hs-prompt-page .hs-ask", ".hs-island", ".hs-banner", ".hs-rising", ".hs-dots", ".hs-dock", ".hs-tray", ".hs-appbar", ".ch-composer input:not([style*=none])"]
      .flatMap((selector) => [...document.querySelectorAll(selector)])
      .filter(visible);
    const scrolled = (element) => {
      const page = element.closest(".hs-widgets")?.getBoundingClientRect();
      const box = element.getBoundingClientRect();
      return page ? new DOMRect(box.left, Math.max(box.top, page.top), box.width, Math.max(0, Math.min(box.bottom, page.bottom) - Math.max(box.top, page.top))) : box;
    };
    const cells = [...document.querySelectorAll(".hs-cell")].filter(visible).filter((cell) => scrolled(cell).height > 0);
    for (const element of [...pieces, ...cells]) {
      const box = scrolled(element);
      if (box.left < -1 || box.right > innerWidth + 1 || box.bottom > innerHeight + 1 || box.top < -1) problems.push(`${element.className} leaves the window: ${Math.round(box.left)},${Math.round(box.top)} ${Math.round(box.width)}×${Math.round(box.height)}`);
    }
    const overlap = (a, b) => {
      const p = scrolled(a);
      const q = scrolled(b);
      return Math.min(p.right, q.right) - Math.max(p.left, q.left) > 1 && Math.min(p.bottom, q.bottom) - Math.max(p.top, q.top) > 1;
    };
    const all = [...pieces, ...cells];
    for (let i = 0; i < all.length; i += 1)
      for (let j = i + 1; j < all.length; j += 1)
        if (!all[i].contains(all[j]) && !all[j].contains(all[i]) && overlap(all[i], all[j])) problems.push(`${all[i].className.split(" ")[0]} overlaps ${all[j].className.split(" ")[0]}`);
    for (const card of [...document.querySelectorAll(".hs-system > *, .hs-app > .hs-banner")].filter(visible))
      if (card.innerText.trim() === "") problems.push(`an empty system card: ${card.className}`);
    for (const text of [...document.querySelectorAll(".wb-home :is(.hs-word, .hs-agent-name, .hs-agent-step, .hs-widget-title, .hs-decision-question, .hs-decision-about, .hs-place, .hs-edit, .hs-primary, .hs-secondary, .ch-row-title, .ch-row-word, .hs-appbar-title, .hs-appbar-live, .hs-bar-button, .hs-calm, .hs-held-about, .hs-held-text)")].filter(visible)) {
      const ellipsis = getComputedStyle(text).textOverflow === "ellipsis";
      if (!ellipsis && (text.scrollWidth > text.clientWidth + 1 || text.scrollHeight > text.clientHeight + 2)) problems.push(`text cut: ${text.className} "${text.textContent.slice(0, 30)}"`);
    }
    if (innerWidth < 768 || matchMedia("(pointer: coarse)").matches)
      for (const target of [...document.querySelectorAll(".wb-home :is(button, input)")].filter(visible)) {
        const box = target.getBoundingClientRect();
        const after = getComputedStyle(target, "::after");
        const grown = after.content !== "none" && after.position === "absolute";
        if (!grown && (box.width < 43.5 || box.height < 43.5) && !target.closest(".hs-island, .ch-composer")) problems.push(`small target: ${target.className} ${Math.round(box.width)}×${Math.round(box.height)}`);
      }
    return problems;
  };
const widgetApp = async (tab, width, height) => {
  await tab.locator('.hs-cell [data-widget$="QueryLab"]').click();
  await tab.waitForFunction(() => !!document.querySelector('.wb-layer > [data-surface$="QueryLab"][data-placed="here"] cds-select'), null, { timeout: 30000 }).catch(() => {});
  await tab.waitForTimeout(900);
  const app = await tab.evaluate(() => {
    const surface = document.querySelector('.wb-layer > [data-surface$="QueryLab"][data-placed="here"]');
    if (!surface) return { missing: true };
    const slot = document.querySelector(".hs-app-slot").getBoundingClientRect();
    const controls = "cds-select, cds-dropdown, cds-button, cds-icon-button, cds-textarea, x-editor";
    const shown = (element) => {
      const box = element.getBoundingClientRect();
      return box.width > 0 && box.height > 0 && getComputedStyle(element).visibility !== "hidden";
    };
    const said = (element) => [...element.childNodes].some((node) => node.nodeType === Node.TEXT_NODE && node.textContent.trim() !== "");
    const pieces = [];
    const gather = (node) => {
      for (const element of node.children) {
        if (element.matches(controls)) {
          if (shown(element)) pieces.push(element);
          continue;
        }
        if (said(element) && shown(element)) pieces.push(element);
        if (element.shadowRoot) gather(element.shadowRoot);
        gather(element);
      }
    };
    gather(surface);
    const name = (element) => `${element.tagName.toLowerCase()} "${(element.getAttribute("label") ?? element.textContent).trim().slice(0, 24)}"`;
    const boxes = pieces.map((element) => element.getBoundingClientRect());
    const overlaps = [];
    boxes.forEach((p, i) => boxes.forEach((q, j) => j > i && !pieces[i].contains(pieces[j]) && !pieces[j].contains(pieces[i]) && Math.min(p.right, q.right) - Math.max(p.left, q.left) > 1 && Math.min(p.bottom, q.bottom) - Math.max(p.top, q.top) > 1 && overlaps.push(`${name(pieces[i])} / ${name(pieces[j])}`)));
    const box = surface.getBoundingClientRect();
    return { pieces: pieces.length, gap: Math.round(boxes[0].top - slot.top), right: Math.round(Math.max(box.right, ...boxes.map((found) => found.right)) - innerWidth), wide: document.documentElement.scrollWidth - innerWidth, overlaps };
  });
  check(`${width}×${height}: a widget app (QueryLab: two selects in a toolbar, an editor beside a second column) starts at the top under the bar, fits the width, and no two of its controls or texts overlap`, !app.missing && app.pieces >= 8 && app.gap >= 0 && app.gap <= 24 && app.right <= 1 && app.wide <= 1 && app.overlaps.length === 0, JSON.stringify(app));
  if (shots) await tab.screenshot({ path: join(shots, `QueryLab-${width}.png`) });
  const covered = await tab.evaluate(() => {
    const banner = document.querySelector(".hs-app > .hs-banner")?.getBoundingClientRect();
    if (!banner || banner.width === 0) return [];
    const found = [];
    const walk = (node) => {
      for (const element of node.children) {
        if (element.matches("cds-select, cds-button, cds-icon-button, button, x-editor, cds-textarea")) {
          const box = element.getBoundingClientRect();
          if (box.width > 0 && Math.min(box.right, banner.right) - Math.max(box.left, banner.left) > 0 && Math.min(box.bottom, banner.bottom) - Math.max(box.top, banner.top) > 0) found.push(element.tagName.toLowerCase());
        }
        if (element.shadowRoot) walk(element.shadowRoot);
        walk(element);
      }
    };
    walk(document.querySelector('.wb-layer > [data-surface$="QueryLab"][data-placed="here"]'));
    return found;
  });
  check(`${width}×${height}: the system banner covers none of the widget app's controls: the app starts below it`, covered.length === 0, covered.join(", "));
};
for (const [width, height] of widths) {
  const phone = width < 768;
  const view = await browser.newContext({ viewport: { width, height }, hasTouch: phone || width <= 1180, isMobile: phone, deviceScaleFactor: 2, colorScheme: "dark" });
  const tab = await view.newPage();
  tab.on("pageerror", (e) => errors.push(`${width}: ${e}`));
  await tab.goto(`${url}&workspace=home`);
  const ready = await tab.waitForFunction(() => !!document.querySelector(".wb-home .hs-dot"), null, { timeout: 30000 }).then(() => true, () => false);
  await tab.waitForTimeout(800);
  if (!ready && shots) await tab.screenshot({ path: join(shots, `unready-${width}.png`) });
  if (!ready) console.log(await tab.evaluate(() => document.body.innerText.slice(0, 400)));
  const firstPage = await tab.evaluate(geometry);
  check(`${width}×${height}: the home screen fits — nothing out, nothing overlapping, no text cut, targets big enough`, ready && firstPage.length === 0, firstPage.join("; "));
  if ([390, 820, 1440].includes(width) && shots) await tab.screenshot({ path: join(shots, `F-page1-${width}.png`) });
  const pending = phone
    ? await tab.evaluate(() => {
        const pill = document.querySelector(".hs-island");
        return !!pill && pill.classList.contains("hs-island-needs") && /needs you/.test(pill.innerText) && getComputedStyle(document.querySelector(".hs-banner") ?? document.body).display !== "block";
      })
    : await tab.evaluate(() => !!document.querySelector('.hs-banner[data-held^="consent:"]'));
  check(`${width}: the consent waits in the ${phone ? "pill, magenta with its count" : "banner"}`, pending);
  const caughtHere = await intercepted(tab);
  check(`${width}: the system layer takes the pointer only inside its cards`, caughtHere.length === 0, caughtHere.slice(0, 6).join("; "));
  if (phone) {
    await tab.locator(".hs-island-line").click();
    check(`${width}: a tap opens the pill to the consent, answerable in place`, await tab.waitForFunction(() => !!document.querySelector('.hs-island-held[data-held^="consent:"] [data-answer="Allow once"]'), null, { timeout: 5000 }).then(() => true, () => false));
    await tab.waitForTimeout(600);
    if (width === 390 && shots) await tab.screenshot({ path: join(shots, "F-pill-open-390.png") });
    await tab.locator(".hs-island-line").click();
  }
  await toWidgets(tab);
  const widgetsPage = await tab.evaluate(geometry);
  check(`${width}×${height}: the widgets' page fits`, widgetsPage.length === 0, widgetsPage.join("; "));
  const columns = await tab.evaluate(() => getComputedStyle(document.querySelector(".hs-grid")).gridTemplateColumns.split(" ").length);
  check(`${width}: ${width < 768 ? 2 : width < 1024 ? 3 : 4} columns`, columns === (width < 768 ? 2 : width < 1024 ? 3 : 4), String(columns));
  if ([390, 820, 1440].includes(width) && shots) await tab.screenshot({ path: join(shots, `F-page2-${width}.png`) });
  if ([390, 820, 1440].includes(width)) {
    await widgetApp(tab, width, height);
    if (phone) await tab.locator(".hs-indicator").click();
    else await tab.locator("[data-start-home]").click();
    await tab.waitForFunction(() => !!document.querySelector(".hs-at-home"), null, { timeout: 5000 }).catch(() => {});
  }
  await tab.locator('[data-dock="view:threads"]:visible').click();
  await tab.waitForTimeout(700);
  if (!phone && (await tab.locator(".ch-row[data-chat]").count()) > 0) {
    await tab.locator(".ch-row[data-chat]").first().dispatchEvent("click");
    await tab.waitForFunction(() => document.querySelectorAll(".ch-thread [data-turn]").length > 0, null, { timeout: 10000 }).catch(() => {});
    await tab.waitForTimeout(600);
    await tab.evaluate(() => Promise.all([...document.querySelectorAll(".ch-thread *")].flatMap((element) => element.getAnimations()).map((animation) => animation.finished)));
    const bubbles = await tab.evaluate(() => [...document.querySelectorAll(".ch-you")].map((bubble) => `${getComputedStyle(bubble).opacity} ${getComputedStyle(bubble).color}`));
    check(`${width}: the person's bubbles have settled, opaque and light on dark`, bubbles.length > 0 && bubbles.every((seen) => seen === "1 rgb(244, 244, 244)"), bubbles.join(", "));
  }
  const inChats = await tab.evaluate(geometry);
  check(`${width}×${height}: Chats fits`, inChats.length === 0, inChats.join("; "));
  if ([390, 820, 1440].includes(width) && shots) await tab.screenshot({ path: join(shots, `G-${width}.png`) });
  if (!phone) {
    const below = await tab.evaluate(() => {
      const banner = document.querySelector(".hs-banner")?.getBoundingClientRect();
      return banner ? Math.round(banner.top - document.querySelector(".hs-appbar").getBoundingClientRect().bottom) : null;
    });
    check(`${width}: inside an app the banner sits under the app bar`, below !== null && below >= 8, String(below));
  }
  if (phone) {
    const rows = await tab.locator(".ch-row[data-chat]").count();
    if (rows > 0) {
      await tab.locator(".ch-row[data-chat]").first().dispatchEvent("click");
      check(`${width}: a thread pushes in over the list, with a way back`, await tab.waitForFunction(() => getComputedStyle(document.querySelector(".ch-list")).display === "none" && !!document.querySelector(".ch-back"), null, { timeout: 5000 }).then(() => true, () => false));
      await tab.waitForTimeout(500);
      const clear = await tab.evaluate(() => {
        const pill = document.querySelector(".hs-island")?.getBoundingClientRect();
        const covered = [...document.querySelectorAll(".ch-head, .ch-composer")].filter((element) => {
          const box = element.getBoundingClientRect();
          return pill && Math.min(pill.right, box.right) - Math.max(pill.left, box.left) > 0 && Math.min(pill.bottom, box.bottom) - Math.max(pill.top, box.top) > 0;
        });
        return pill ? covered.map((element) => element.className) : ["no pill"];
      });
      check(`${width}: inside an app the pill waits above the thread's header and never covers it or the composer`, clear.length === 0, clear.join(", "));
      if (width === 390 && shots) await tab.screenshot({ path: join(shots, "G-thread-390.png") });
      await tab.getByRole("button", { name: "All chats", exact: true }).click();
    }
    await tab.locator(".hs-indicator").click();
    check(`${width}: the home indicator goes home`, await tab.waitForFunction(() => !!document.querySelector(".hs-at-home"), null, { timeout: 5000 }).then(() => true, () => false));
  }
  if (width === 1920) {
    const held = await tab.evaluate(() => [...document.querySelectorAll(".hs-banner[data-held]")].map((banner) => `${banner.dataset.held} ${banner.innerText.replace(/\s+/g, " ").slice(0, 120)}`));
    const answered = await tab.evaluate(() => document.querySelector('.hs-banner[data-held^="consent:"]')?.dataset.held ?? "none");
    const queued = await tab.evaluate(() => /\+\d+ more/.test(document.querySelector(".hs-banner")?.innerText ?? ""));
    await tab.locator('.hs-banner [data-answer="Allow once"]').click();
    check(
      "Allow in the banner answers the consent in place: it leaves the banner, and only the next one waiting takes its place",
      await tab
        .waitForFunction(
          ([held, more]) => {
            const front = document.querySelector('.hs-banner[data-held^="consent:"]');
            return front?.dataset.held !== held && (more || !front);
          },
          [answered, queued],
          { timeout: 15000 },
        )
        .then(() => true, () => false),
      `before: ${held.join(" | ")}; after: ${(await tab.evaluate(() => [...document.querySelectorAll(".hs-banner[data-held]")].map((banner) => `${banner.dataset.held} ${banner.innerText.replace(/\s+/g, " ").slice(0, 120)}`))).join(" | ")}`,
    );
  }
  await view.close();
}
{
  const view = await browser.newContext({ viewport: { width: 1288, height: 560 }, deviceScaleFactor: 2, colorScheme: "dark" });
  const tab = await view.newPage();
  tab.on("pageerror", (e) => errors.push(`1288: ${e}`));
  await tab.goto(`${url}&workspace=home`);
  await tab.waitForFunction(() => !!document.querySelector(".wb-home .hs-dot"), null, { timeout: 30000 }).catch(() => {});
  await toWidgets(tab);
  await widgetApp(tab, 1288, 560);
  await view.close();
}

// one consent, one place: a widget's shell call waits only in the system layer (the banner, the pill on a phone), with
// the review's grants, and the app draws no second copy beside the control; Review opens the system sheet
// (ConsentSheet.dc.html), 560 px and centred on a desktop, a bottom sheet with a grab handle on a phone
for (const [width, height] of [
  [1440, 900],
  [390, 844],
]) {
  const phone = width < 768;
  const view = await browser.newContext({ viewport: { width, height }, hasTouch: phone, isMobile: phone, deviceScaleFactor: 2, colorScheme: "dark" });
  const tab = await view.newPage();
  tab.on("pageerror", (e) => errors.push(`consent ${width}: ${e}`));
  await tab.goto(`${url}&workspace=home`);
  await tab.waitForFunction(() => !!document.querySelector(".wb-home .hs-dot"), null, { timeout: 30000 }).catch(() => {});
  await toWidgets(tab);
  await tab.locator('.hs-cell [data-widget$="QueryLab"]').click();
  await tab.waitForFunction(() => !!document.querySelector('.wb-layer > [data-surface$="QueryLab"][data-placed="here"] cds-select'), null, { timeout: 30000 }).catch(() => {});
  await tab.waitForTimeout(600);
  const card = phone ? '.hs-island-held[data-held^="consent:"]' : '.hs-app > .hs-banner[data-held^="consent:"]';
  if (phone) await tab.locator(".hs-island-line").click();
  for (let left = 0; left < 12 && (await tab.locator(`${card} .hs-aside`).count()) > 0; left += 1) {
    await tab.locator(`${card} .hs-aside`).first().click();
    await tab.waitForTimeout(250);
  }
  if (phone && (await tab.locator(".hs-island-open").count()) > 0) await tab.locator(".hs-island-line").click();
  await tab.waitForTimeout(300);
  const queryLab = tab.locator('.wb-layer > [data-surface$="QueryLab"][data-placed="here"]');
  await queryLab.getByRole("button", { name: "Run generator", exact: true }).click();
  if (phone) {
    await tab.waitForFunction(() => /needs you/.test(document.querySelector(".hs-island")?.innerText ?? ""), null, { timeout: 30000 }).catch(() => {});
    await tab.locator(".hs-island-line").click();
  }
  const asked = await tab
    .waitForFunction((card) => /Query lab wants to run a shell command: sqlgg -gen caml -dialect mysql - …$/.test(document.querySelector(`${card} .hs-held-text`)?.textContent ?? ""), card, { timeout: 30000 })
    .then(() => true, () => false);
  const held = await tab.evaluate((card) => {
    const shown = document.querySelector(card);
    const layer = document.querySelector(".wb-layer");
    const deep = (node) => [...node.childNodes].map((child) => (child.nodeType === Node.TEXT_NODE ? child.textContent : child.nodeType === Node.ELEMENT_NODE ? (child.shadowRoot ? deep(child.shadowRoot) : "") + deep(child) : "")).join(" ");
    return {
      text: shown?.querySelector(".hs-held-text")?.textContent ?? "",
      answers: [...(shown?.querySelectorAll("[data-answer]") ?? [])].map((button) => button.dataset.answer),
      copies: layer.querySelectorAll(".wb-waiting-for-you, [data-asking]").length,
      said: /Waiting for your (yes|OK)|Review the call/.test(deep(layer)),
    };
  }, card);
  check(
    `${width}: one consent, one place: a widget's shell call waits only in the ${phone ? "pill" : "system banner"}, the command's first line only, with the review's grants (Allow once · Always allow this command · Deny · Review: a script binds to its exact text), and the app draws no second copy beside the control`,
    asked && JSON.stringify(held.answers) === JSON.stringify(["Allow once", "Always allow this command", "Deny", "Review"]) && held.copies === 0 && !held.said,
    JSON.stringify(held),
  );
  await tab.locator(`${card} [data-answer="Review"]`).click();
  const opened = await tab.waitForFunction(() => !!document.querySelector(".hs-sheet-layer .hs-sheet"), null, { timeout: 5000 }).then(() => true, () => false);
  await tab.waitForTimeout(500);
  const sheet = await tab.evaluate(() => {
    const element = document.querySelector(".hs-sheet");
    if (!element) return null;
    const box = element.getBoundingClientRect();
    const style = getComputedStyle(element);
    return {
      width: Math.round(box.width),
      centre: Math.round(box.left + box.width / 2),
      bottom: Math.round(innerHeight - box.bottom),
      radius: style.borderTopLeftRadius,
      background: style.backgroundColor,
      handle: getComputedStyle(document.querySelector(".hs-sheet-handle")).display,
      heading: document.querySelector(".hs-sheet-heading").textContent,
      presses: [...element.querySelectorAll("[data-press]")].map((button) => `${button.dataset.press}:${button.className}`),
      command: Math.round(document.querySelector(".hs-sheet .hs-command")?.getBoundingClientRect().height ?? 0),
      caution: document.querySelector(".hs-sheet .hs-caution")?.textContent.trim() ?? "",
      modal: !!document.querySelector("cds-modal[open]"),
      scrim: getComputedStyle(document.querySelector(".hs-sheet-scrim")).backgroundColor,
    };
  });
  check(
    `${width}: Review opens the system sheet, not a Carbon modal: ${phone ? "a bottom sheet with a grab handle" : "560 wide, centred"}, rounded 18, #262626 on a dimmed screen, "Query lab wants to run a shell command", the command folded to its first line, one caution line, Always allow this command (ghost), Deny (secondary) and Allow once (primary)`,
    opened &&
      sheet !== null &&
      !sheet.modal &&
      sheet.radius === "18px" &&
      sheet.background === "rgb(38, 38, 38)" &&
      sheet.scrim === "rgba(0, 0, 0, 0.6)" &&
      sheet.heading === "Query lab wants to run a shell command" &&
      sheet.presses.join(",") === "Always allow this command:hs-ghost,Deny:hs-secondary,Allow once:hs-primary" &&
      sheet.command === 44 &&
      /^It /.test(sheet.caution) &&
      (phone ? sheet.width === width && sheet.bottom === 0 && sheet.handle === "block" : sheet.width === 560 && sheet.centre === width / 2 && sheet.handle === "none"),
    JSON.stringify(sheet),
  );
  if (shots) await tab.screenshot({ path: join(shots, `consent-sheet-${width}.png`) });
  await tab.locator(".hs-sheet .hs-command-more > summary").click();
  const unfolded = await tab.evaluate(() => Math.round(document.querySelector(".hs-sheet .hs-command").getBoundingClientRect().height));
  check(`${width}: the command unfolds in its own block`, unfolded > 44, String(unfolded));
  if (phone) {
    await tab.keyboard.press("Escape");
    check(`${width}: Escape closes the sheet`, await tab.waitForFunction(() => !document.querySelector(".hs-sheet"), null, { timeout: 5000 }).then(() => true, () => false));
  } else {
    const waiting = await tab.evaluate(() => Number(/of (\d+)/.exec(document.querySelector(".hs-sheet-label")?.textContent ?? "")?.[1] ?? 0));
    await tab.locator('.hs-sheet [data-press="Allow once"]').click();
    check(
      `${width}: Allow once answers it and the sheet moves on to what is left, one fewer`,
      await tab.waitForFunction((waiting) => !/Query lab/.test(document.querySelector(".hs-sheet-heading")?.textContent ?? "") && (waiting === 1 ? !document.querySelector(".hs-sheet") : new RegExp(`of ${waiting - 1}$`).test(document.querySelector(".hs-sheet-label")?.textContent ?? "")), waiting, { timeout: 10000 }).then(() => true, () => false),
      String(waiting),
    );
    await tab.keyboard.press("Escape");
    check(`${width}: Escape closes the sheet`, await tab.waitForFunction(() => !document.querySelector(".hs-sheet"), null, { timeout: 5000 }).then(() => true, () => false));
    check("QueryLab explains why the preview cannot run the generator", await queryLab.getByText("The preview does not include the sqlgg executable.").waitFor({ timeout: 30000 }).then(() => true, () => false));
  }
  await view.close();
}

// D112 amended: Always on every shell card. A read-only command offers "Always allow cat" (per program, in this
// project); pressing it runs, a later cat of another file runs with no card, and rm still asks, offering only
// "Always allow this command". The phone shows the same card in the pill.
for (const [width, height] of [
  [390, 844],
  [1440, 900],
]) {
  const phone = width < 768;
  const view = await browser.newContext({ viewport: { width, height }, hasTouch: phone, isMobile: phone, deviceScaleFactor: 2, colorScheme: "dark" });
  const tab = await view.newPage();
  tab.on("pageerror", (e) => errors.push(`always ${width}: ${e}`));
  await tab.goto(`${url}&workspace=home`);
  await tab.waitForFunction(() => !!document.querySelector(".wb-home .hs-dot"), null, { timeout: 30000 }).catch(() => {});
  await toWidgets(tab);
  await tab.locator('.hs-cell [data-widget$="QueryLab"]').click();
  await tab.waitForFunction(() => !!document.querySelector('.wb-layer > [data-surface$="QueryLab"][data-placed="here"] cds-select'), null, { timeout: 30000 }).catch(() => {});
  await tab.waitForTimeout(600);
  const card = phone ? '.hs-island-held[data-held^="consent:"]' : '.hs-app > .hs-banner[data-held^="consent:"]';
  if (phone) await tab.locator(".hs-island-line").click();
  for (let left = 0; left < 12 && (await tab.locator(`${card} .hs-aside`).count()) > 0; left += 1) {
    await tab.locator(`${card} .hs-aside`).first().click();
    await tab.waitForTimeout(250);
  }
  if (phone && (await tab.locator(".hs-island-open").count()) > 0) await tab.locator(".hs-island-line").click();
  await tab.waitForTimeout(300);
  const queryLab = tab.locator('.wb-layer > [data-surface$="QueryLab"][data-placed="here"]');
  const asking = async (pattern) => {
    if (phone) {
      await tab.waitForFunction(() => /needs you/.test(document.querySelector(".hs-island")?.innerText ?? ""), null, { timeout: 30000 }).catch(() => {});
      await tab.locator(".hs-island-line").click();
    }
    const shown = await tab
      .waitForFunction(([card, pattern]) => new RegExp(pattern).test(document.querySelector(`${card} .hs-held-text`)?.textContent ?? ""), [card, pattern], { timeout: 30000 })
      .then(() => true, () => false);
    const answers = await tab.evaluate((card) => [...(document.querySelector(card)?.querySelectorAll("[data-answer]") ?? [])].map((button) => button.dataset.answer), card);
    return { shown, answers };
  };
  await queryLab.getByRole("button", { name: "Read the readme", exact: true }).click();
  const cat = await asking("Query lab wants to run a shell command: cat README\\.md$");
  check(
    `${width}: a read-only shell command offers Always allow cat, after Allow once and before Deny and Review`,
    cat.shown && JSON.stringify(cat.answers) === JSON.stringify(["Allow once", "Always allow cat", "Deny", "Review"]),
    JSON.stringify(cat),
  );
  if (shots) await tab.screenshot({ path: join(shots, `always-cat-${width}.png`) });
  if (phone) {
    await tab.locator(`${card} [data-answer="Deny"]`).click();
    await view.close();
    continue;
  }
  await tab.locator(`${card} [data-answer="Always allow cat"]`).click();
  check(
    "pressing Always allow cat runs it",
    await queryLab.getByText("Read 1 files").waitFor({ timeout: 30000 }).then(() => true, () => false),
  );
  const asked = () =>
    readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8")
      .trim()
      .split("\n")
      .map((line) => JSON.parse(line))
      .filter((event) => event.kind === "consent.asked" && event.payload.call[1].integration === "terminal").length;
  const before = asked();
  await queryLab.getByRole("button", { name: "Read the package", exact: true }).click();
  check(
    "a second cat, of another file, runs without a card",
    (await queryLab.getByText("Read 2 files").waitFor({ timeout: 30000 }).then(() => true, () => false)) && asked() === before && (await tab.locator(card).count()) === 0,
    String(asked() - before),
  );
  await queryLab.getByRole("button", { name: "Remove the output", exact: true }).click();
  const rm = await asking("Query lab wants to run a shell command: rm -f query\\.out$");
  check(
    "rm still asks, and its Always binds only to that exact command",
    rm.shown && JSON.stringify(rm.answers) === JSON.stringify(["Allow once", "Always allow this command", "Deny", "Review"]),
    JSON.stringify(rm),
  );
  if (shots) await tab.screenshot({ path: join(shots, `always-rm-${width}.png`) });
  await tab.locator(`${card} [data-answer="Deny"]`).click();
  await view.close();
}

// back and forward in the app bar: the editor's history, every file it showed, each where the cursor was
{
  const view = await browser.newContext({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 1, colorScheme: "dark" });
  const tab = await view.newPage();
  tab.on("pageerror", (e) => errors.push(`history: ${e}`));
  await tab.goto(`${url}&workspace=home`);
  await tab.waitForFunction(() => !!document.querySelector(".wb-home .hs-dot"), null, { timeout: 30000 }).catch(() => {});
  const open = (path, line) => tab.evaluate(([path, line]) => document.querySelector(".app").dispatchEvent(new CustomEvent("teaide-open-file", { detail: { path, line, column: 1 }, bubbles: true })), [path, line]);
  const at = (expected) =>
    tab
      .waitForFunction(
        (expected) => {
          const editor = [...document.querySelectorAll('.wb-layer > [data-placed="here"] .code-editor[data-path]')].find((found) => found.getBoundingClientRect().width > 0);
          const view = editor?.querySelector(".cm-content")?.cmTile?.root?.view;
          return !!view && `${editor.dataset.path}:${view.state.doc.lineAt(view.state.selection.main.head).number}` === expected;
        },
        expected,
        { timeout: 15000 },
      )
      .then(() => true, () => false);
  await open("app/api/posts/route.ts", 14);
  const first = await at("app/api/posts/route.ts:14");
  await tab.waitForTimeout(400);
  const disabled = await tab.evaluate(() => document.querySelector('.hs-appbar [data-step="forward"]')?.disabled ?? null);
  await open("package.json", 3);
  const second = await at("package.json:3");
  await tab.waitForTimeout(400);
  await tab.locator('.hs-appbar [data-step="back"]').click();
  const back = await at("app/api/posts/route.ts:14");
  await tab.locator('.hs-appbar [data-step="forward"]').click();
  const forward = await at("package.json:3");
  await tab.locator(".hs-appbar-title").click();
  await tab.keyboard.press("ControlOrMeta+BracketLeft");
  const keyedBack = await at("app/api/posts/route.ts:14");
  await tab.locator(".hs-appbar-title").click();
  await tab.keyboard.press("ControlOrMeta+BracketRight");
  const keyedForward = await at("package.json:3");
  check(
    "the app bar's ‹ › walk the editor's history: Back returns to the first file at its line, Forward to the second, ⌘[ and ⌘] step too; › is off with nowhere to go",
    first && second && back && forward && keyedBack && keyedForward && disabled === true,
    `${first} ${second} back ${back} forward ${forward} ⌘[ ${keyedBack} ⌘] ${keyedForward} forward-off ${disabled}`,
  );
  if (shots) await tab.screenshot({ path: join(shots, "history-1440.png") });
  await view.close();
}

// Exercise the typed delivery command independently of the draft composer.
await page.bringToFront();
await page.locator('.hs-dock [data-dock="view:threads"]').dispatchEvent("click").catch(() => {});
await page.waitForSelector("[data-chat-new]", { timeout: 10000 });
await newChatHere();
const queueOpening = "Make a widget for the queue scenario";
await page.locator("textarea.ch-wide").fill(queueOpening);
await page.locator("textarea.ch-wide").press("Enter");
await page.locator('.ch-made[data-made="QueueDemo"]').waitFor({ timeout: 60000 });
const journal = () => readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").trim().split("\n").map(line => JSON.parse(line));
const queueGoal = journal().find(event => event.kind === "goal.created" && event.payload.text === queueOpening).payload.goal;
const queuedText = "Keep the queue scenario compact.";
await page.locator("textarea.ch-wide").fill(queuedText);
await page.locator("textarea.ch-wide").press("Enter");
const queuedMessage = page.getByRole("region", { name: "Message queue" }).getByText(queuedText, { exact: true });
await queuedMessage.waitFor();
const queued = journal().find(event => event.kind === "chat.queued" && event.payload.text === queuedText);
check("the core records a queued message without dispatching while the widget awaits a decision", queued &&
  !journal().some(event => event.kind === "chat.queue_started" && event.payload.number === queued.seq), `entry=${queued?.seq}`);
await page.locator(".ch-thread .ch-decision .hs-primary").click();
check("the queued message starts after Keep and updates the original widget", await settled(() =>
  document.querySelectorAll('.ch-made[data-made="QueueDemo"]').length === 2 && !!document.querySelector(".ch-thread .ch-decision"), null, 60000));
const delivered = journal();
const finishedQueue = delivered.filter(event => event.kind === "chat.queue_finished" && event.payload.number === queued?.seq);
check("the queue dispatches the message once", finishedQueue.length === 1 && finishedQueue[0].payload.failure === null &&
  delivered.filter(event => event.kind === "goal.followed" && event.payload.goal === queueGoal && event.payload.text === queuedText).length === 1);
const usedHistory = () => readFileSync(join(project, ".teaide/replay/received.jsonl"), "utf8").trim().split("\n").map(line => JSON.parse(line));
check("the queued follow-up gives the maker the original widget request", usedHistory().some(turn =>
  turn.cue === "widget: " + queuedText && turn.last.includes(queueOpening) && turn.last.includes(queuedText)));
await page.locator(".ch-thread .ch-decision .hs-primary").click();

await newChatHere();
await page.locator("textarea.ch-wide").fill(forecastRequest);
await page.locator("textarea.ch-wide").press("Enter");
await page.locator(".ch-thread").getByText(/This widget can.t do what you asked yet: it needs.*A live forecast source is required/).waitFor();
await page.locator("textarea.ch-wide").fill(forecastFollowup);
await page.locator("textarea.ch-wide").press("Enter");
await page.locator(".ch-thread").getByText(/This widget can.t do what you asked yet: it needs.*The live forecast source is still required/).waitFor();
check("a short retry preserves the requested widget and the missing data source", usedHistory().some(turn =>
  turn.cue === "widget: " + forecastFollowup && turn.last.includes(forecastRequest) && turn.last.includes("A live forecast source is required.")));
check("the blocked retry stays in the same chat and makes no substitute widget", await page.locator(".ch-thread .ch-made").count() === 0 &&
  journal().some(event => event.kind === "goal.followed" && event.payload.text === forecastFollowup &&
    journal().some(opened => opened.kind === "goal.created" && opened.payload.goal === event.payload.goal && opened.payload.text === forecastRequest)));

// a project the model cannot find: it asks where in words, the composer answers, and there is no folder field
await newChatHere();
await page.locator("textarea.ch-wide").fill(navigationExample);
await page.locator("textarea.ch-wide").press("Enter");
const whereAsked = page.locator(".ch-thread .ch-decision").filter({ hasText: navigationQuestion });
await whereAsked.waitFor({ timeout: 30000 });
check("a project the model cannot find is asked about in words, with no folder field",
  await whereAsked.getByRole("button").count() === 0 && await page.getByRole("region", { name: "Workspace choices" }).count() === 0 &&
  await page.getByLabel("Project folder").count() === 0 && !await page.locator(".ch-thread [data-made]").count());
await shoot("workspace-ask-1440");
if (shots) {
  const mobile = await browser.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, colorScheme: "dark" });
  await mobile.goto(`${url}&workspace=home`);
  await mobile.locator('[data-dock="view:threads"]:visible').click();
  await mobile.locator(`[data-chat^="thread:"]`).filter({ hasText: navigationExample }).first().click();
  const card = mobile.locator(".ch-thread .ch-decision");
  await card.scrollIntoViewIfNeeded();
  await mobile.waitForTimeout(800);
  check("390: the question fits the phone", await card.evaluate(element => element.getBoundingClientRect().right <= window.innerWidth));
  await shoot("workspace-ask-390", mobile);
  await mobile.close();
}
await page.locator("textarea.ch-wide").fill(navigationMissing);
await page.locator("textarea.ch-wide").press("Enter");
check("a folder that cannot open is said in the chat", await settled((failed) => document.querySelector(".ch-thread")?.innerText.includes(failed), navigationFailed, 30000));

// a new chat in a project with no model says so in place, with the way out, and never spins
unlinkSync(join(project, ".teaide/model.json"));
await page.bringToFront();
await page.locator('.hs-dock [data-dock="view:threads"]').dispatchEvent("click").catch(() => {});
await page.waitForSelector("[data-chat-new]", { timeout: 10000 });
await newChatHere();
await page.locator("textarea.ch-wide").fill("Fix the posts API crash once more");
await page.locator("textarea.ch-wide").press("Enter");
check(
  "a new chat with no model set offers Model Settings and never spins",
  await settled(() => /No model yet/.test(document.querySelector(".ch-thread .ch-blocked")?.innerText ?? "") && document.querySelector(".ch-blocked button")?.textContent === "Set up a model" && !document.querySelector('.ch-thread [data-steps="doing"]'), null, 15000),
  await page.evaluate(() => document.querySelector(".ch-thread")?.innerText.slice(-300) ?? "none"),
);
if (shots) await page.screenshot({ path: join(shots, "chats-blocked-1440.png") });

check("no page errors", errors.length === 0, errors.join("\n").slice(0, 2000));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
