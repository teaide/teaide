// People (board L, People.dc.html), scopes b and c. Scope b, before the owner has a chat: Share in the Chats app
// invites Asya to all of sqlgg (This chat waits for a chat); her Join card names the owner (the system name,
// capitalised) and sqlgg; after Join she reads "<Owner> hasn’t opened a chat yet. You’ll land in it when they do."
// with no composer, New chat or +, under "<Owner>’s TeaIDE · sqlgg". The owner starts a chat and she lands in it
// live. An owner-only command reaches her in plain words naming the owner. The owner sees her face and "Asya is
// viewing"; Leave brings the Join card back; her message reaches the owner's thread; Revoke ends her invite and her
// page stops reconnecting. Scope c: the owner opens a second chat and Share defaults to This chat; Asya's new link
// opens a Join card titled with that chat and lands her in it alone (no list, no way back, the chat's title in the
// bar, "<Owner>’s TeaIDE · one chat"); nothing of the first chat or of other files ever reaches her page, and the
// other chat and a file outside hers are refused in plain words. Together (typing, queued): while the agent works, the
// owner sees "Asya is typing…"; her words queue under her name, his under You (hers under the owner's name on her page);
// the owner moves one up and she removes another, each page following with no error; once the agent is free the rest land in the
// thread in that order, each under its author, never looking like the reader's own. Here now lists the chat's agent
// after the people: once the chat's model is Claude, "Claude · agent" with Claude's mark. No page errors. Replay only,
// a scratch home. With Asya in the project, an agent's question she answers is hers on both screens and in the log;
// when the owner rests with Eye Break (his widget, allowed by him) the cover is his alone: her screen stays as it was;
// and the owner's top bar and the chat's head keep their centred titles clear of the faces, Share and the rest at 960,
// 1024, 1180, 1440 and 390. Bo, invited to run and approve, neither sees the owner's own Eye Break ask nor can answer it,
// take its access to chats away or move it out of the owner's bar.
// Usage: node people.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { cpSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir, userInfo } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-people-")));
const core = join(build, "core/bin/main.exe");
const tailnet = "https://teaide-e2e.invalid";
const env = {
  ...process.env,
  TEAIDE_ORIGIN: tailnet,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_PROJECTS: join(scratch, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: scratch,
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
  TEAIDE_TEAM_STORE: "file",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 25000 });
setTimeout(() => {
  console.log("FAIL  the run took more than six minutes");
  process.exit(1);
}, 360000).unref();

const repo = join(scratch, "sqlgg");
mkdirSync(repo);
const git = (...args) => execFileSync("git", ["-C", repo, ...args], { stdio: "ignore" });
git("init", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
writeFileSync(join(repo, "README.md"), "sqlgg: a SQL code generator\n");
git("add", "README.md");
git("commit", "-m", "Fixture");
mkdirSync(join(repo, ".teaide"));
const request = "Explain what sqlgg does";
const answer = "sqlgg turns SQL queries into typed code.";
const asked = "Which languages does it generate?";
const told = "OCaml, C++, Java and more.";
const second = "Where does sqlgg keep its tests?";
const secondAnswer = "In the test folder, run by dune.";
const said = (words) => ["```json", JSON.stringify({ target: "project", no_work: words }), "```"];
const replay = join(repo, ".teaide", "replay.json");
const slow = "Run the tests and tell me what fails";
const slowAnswer = "Nothing fails: all 212 tests pass.";
const later = "Noted.";
const first = "Does INTERSECT break the same way?";
const mine = "Then add a test for both.";
const third = "And EXCEPT too?";
const asks = [request, asked, second, slow, first, mine, third];
const answers = [answer, told, secondAnswer, slowAnswer, later, later, later];
const cache = "Cache parsed modules between builds";
const question = "Keep the module cache in memory or on disk?";
const cached = "Parsed modules are cached in memory now.";
const elmTask = (words, lines, imports = []) => [words, "```elm", "module Main exposing (main)", "", "import Agent exposing (..)", ...imports.map((name) => "import " + name), "", "", "main : Task String String", "main =", ...lines, "```"];
const readme = elmTask("Reading the README.", ['    read "README.md"', '        |> mapErr (\\_ -> "unreadable")']);
const replies = (at, words) => Array.from({ length: 8 }, () => (asks[at] === slow ? { reply: words(answers[at]), wait: 25 } : { reply: words(answers[at]) }));
writeFileSync(replay, JSON.stringify({
  questions: asks.map((question, at) => ({ question, turns: replies(at, (words) => words) })),
  goals: [
    ...asks.map((goal, at) => ({ goal, planner: replies(at, said) })),
    {
      goal: cache,
      planner: [{ reply: readme }, { reply: ["One task.", "```json", JSON.stringify({ target: "project", tasks: [{ title: "Cache parsed modules", brief: "Keep each parsed module by its digest" }] }), "```"] }],
      parts: [
        {
          part: "Keep each parsed module by its digest",
          turns: [
            { reply: readme },
            { reply: elmTask("One choice first.", [`    Person.ask ${JSON.stringify(question)}`, '        [ "In memory", "On disk" ]', '        |> mapErr (\\_ -> "nobody answered")'], ["Person"]) },
            { reply: [cached] },
          ],
        },
      ],
    },
  ],
}));
cpSync(join(dirname(fileURLToPath(import.meta.url)), "../../examples/apps/eye-break"), join(env.TEAIDE_CONFIG, "widgets/eye-break"), { recursive: true });
const events = () => readFileSync(join(repo, ".teaide/log/events.jsonl"), "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line));
writeFileSync(join(repo, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: replay }));

let browser;
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const shoot = async (page, name) => {
  if (!shots) return;
  mkdirSync(shots, { recursive: true });
  await page.screenshot({ path: join(shots, `${name}.png`) });
};
const narrow = async (page, name) => {
  if (!shots) return;
  await page.setViewportSize({ width: 390, height: 844 });
  await page.waitForTimeout(400);
  await shoot(page, `${name}-390`);
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.waitForTimeout(400);
};
try {
  const url = new URL(JSON.parse(invoke(["open", repo, "--json"])).project.url);
  url.searchParams.set("workspace", "home");
  browser = await chromium.launch({ channel: "chrome", headless: true });
  const errors = [];
  const owner = await (await browser.newContext({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" })).newPage();
  owner.on("pageerror", (error) => errors.push(`owner: ${error}`));
  const settled = (page, fn, arg, timeout = 20000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
  const sheet = owner.locator(".hs-sheet-blocks[role=dialog]");
  const consent = owner.locator(".hs-sheet[role=dialog]:not(.hs-sheet-blocks)");
  const allowIfAsked = async (done) => {
    for (let tries = 0; tries < 100; tries++) {
      if (await done()) return true;
      if (await consent.count()) await consent.locator(".hs-sheet-actions button").last().click();
      await owner.waitForTimeout(200);
    }
    return false;
  };
  const closeSheet = () => owner.locator(".hs-sheet-blocks .hs-sheet-close, .hs-sheet-blocks [aria-label=Close]").first().click().catch(() => owner.keyboard.press("Escape"));
  const visitor = async (who) => {
    const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
    const page = await context.newPage();
    page.on("pageerror", (error) => errors.push(`${who}: ${error}`));
    const seen = { sockets: [], frames: [], core: undefined };
    await page.routeWebSocket(/\/ws\?/, (socket) => {
      seen.sockets.push({ url: socket.url(), at: Date.now() });
      const server = socket.connectToServer();
      seen.core = server;
      server.onMessage((message) => {
        seen.frames.push(message.toString());
        socket.send(message);
      });
    });
    return { page, seen, send: (kind, payload) => seen.core.send(JSON.stringify({ kind, payload })) };
  };
  const says = (page, words) => settled(page, (words) => document.body.innerText.includes(words), words);
  const inThread = (page, words, timeout = 30000) => settled(page, (words) => (document.querySelector(".ch-thread")?.textContent ?? "").includes(words), words, timeout);
  const system = userInfo().username;
  const capitalised = system.charAt(0).toUpperCase() + system.slice(1);
  const ownSocket = { core: undefined };
  await owner.routeWebSocket(/\/ws\?/, (socket) => {
    const server = socket.connectToServer();
    ownSocket.core = server;
    server.onMessage((message) => socket.send(message));
  });

  await owner.goto(url.href);
  await owner.locator('.hs-dock [data-dock="view:threads"]').click();
  await owner.locator(".hs-appbar [data-share]").click();
  check("Share opens the People sheet before the owner has a chat", await settled(owner, () => document.querySelector('.hs-sheet-blocks [role="tab"][aria-selected="true"]')?.textContent === "People"));
  check(
    "with no chat open it invites to sqlgg, and This chat waits for a chat",
    await settled(owner, () => {
      const text = document.querySelector(".hs-sheet-blocks")?.textContent ?? "";
      return text.includes("Invite to sqlgg") && text.includes("All of sqlgg") && text.includes("This chat") && text.includes("They see sqlgg’s chats and files. Not your other projects. To share one chat, open it and press Share.");
    }),
  );
  await owner.locator(".hs-sheet-blocks .hs-entry-input").fill("Asya");
  await shoot(owner, "e2e-owner-sheet-1440");
  await narrow(owner, "e2e-owner-sheet");
  await sheet.locator('[data-press="Create link"]').click();
  check("Create link (after the system sheet, if it asks) shows the link", await allowIfAsked(async () => (await owner.locator(".hs-link-text").count()) > 0));
  const link = (await owner.locator(".hs-link-text").inputValue()).replace(tailnet, url.origin);
  check("the link carries a token", link.includes("token="), link);
  check("its helper says she can drive the agents in sqlgg", /can drive the agents in sqlgg until/.test(await sheet.innerText()), await sheet.innerText());
  await shoot(owner, "e2e-owner-link-1440");
  await narrow(owner, "e2e-owner-link");
  await closeSheet();

  const { page: guest, seen, send } = await visitor("guest");
  await guest.goto(`${link}&workspace=home`);
  await guest.locator("[data-join]").waitFor({ timeout: 60000 });
  const label = await guest.locator(".hs-guest-label").innerText();
  const host = (label.match(/^(.+) invited you to a project$/) ?? [])[1];
  check("the Join card says who invited her to a project", host !== undefined, label);
  check("the owner goes by the system name, capitalised", host === capitalised, `${host} vs ${capitalised}`);
  check("its heading is sqlgg and its line names the folder", (await guest.locator(".hs-guest-card h2").innerText()) === "sqlgg" && /sqlgg · its chats and files$/.test(await guest.locator(".hs-guest-context").innerText()));
  check("the name is Asya and cannot be changed", (await guest.locator("[data-guest-name]").inputValue()) === "Asya" && (await guest.locator("[data-guest-name]").getAttribute("readonly")) !== null);
  const card = await guest.locator("[data-join]").innerText();
  check(
    "the card says what a driver can do and until when the link works",
    card.includes(`You can drive the agents and see what they change. ${host}’s computer runs it all, and ${host} answers anything that runs code or leaves it.`) &&
      card.includes("Everyone in the room sees this name.") &&
      new RegExp(`This link works until (Sun|Mon|Tue|Wed|Thu|Fri|Sat) \\d{1,2} [A-Z][a-z]{2}, \\d\\d:\\d\\d\\. ${host} can end it sooner\\.`).test(card),
    card,
  );
  await shoot(guest, "e2e-guest-join-1440");
  await narrow(guest, "e2e-guest-join");

  await guest.locator("#guest-join").click();
  check("with no chat to land in she reads that the owner hasn't opened one", await says(guest, `${host} hasn’t opened a chat yet. You’ll land in it when they do.`));
  check("her top line is the owner's TeaIDE and sqlgg, with Leave and no Home", (await guest.locator("[data-host]").innerText()) === `${host}’s TeaIDE · sqlgg` && (await guest.locator("[data-leave]").count()) === 1 && (await guest.locator("[data-start-home], [data-share]").count()) === 0);
  check("and nothing she can't use: no composer, no New chat, no +", (await guest.locator("#ch-say, #ch-say-phone, [data-chat-new], [data-chat-new-in]").count()) === 0);
  await shoot(guest, "e2e-guest-waiting-1440");
  await narrow(guest, "e2e-guest-waiting");

  await owner.locator(".hs-appbar [data-share]").click();
  await sheet.locator('[data-press="Invite someone else"]').click();
  await owner.locator(".hs-sheet-blocks .hs-entry-input").fill("Bo");
  await sheet.locator("[role=radio]", { hasText: "Run and approve" }).click();
  await sheet.locator('[data-press="Create link"]').click();
  const linked = async () => (await owner.locator(".hs-link-text").inputValue().catch(() => "")).replace(tailnet, url.origin);
  check("a second link lets Bo run and approve", await allowIfAsked(async () => { const made = await linked(); return made.includes("token=") && made !== link; }));
  const boLink = await linked();
  await closeSheet();
  const { page: bo, seen: bos, send: sendBo } = await visitor("bo");
  await bo.goto(`${boLink}&workspace=home`);
  await bo.locator("[data-join]").waitFor({ timeout: 60000 });
  await bo.locator("#guest-join").click();
  await says(bo, `${host} hasn’t opened a chat yet. You’ll land in it when they do.`);

  await owner.getByRole("button", { name: "New chat in sqlgg", exact: true }).click();
  await owner.locator("#ch-say").fill(request);
  await owner.locator("#ch-say").press("Enter");
  await owner.locator(".ch-thread").getByText(answer, { exact: true }).first().waitFor({ timeout: 60000 });
  check("the owner starts a chat in sqlgg and the agent answers", true);
  const eyeAsks = owner.getByRole("region", { name: "Allow Eye Break to remind you?" });
  await eyeAsks.waitFor({ timeout: 30000 });
  await inThread(bo, answer);
  const eyeAsk = events().find((event) => event.kind === "consent.asked" && JSON.stringify(event.payload.call).includes("eye-break"));
  check(
    "Bo, who may run and approve, never sees the owner's own Eye Break ask",
    (await bo.getByRole("region", { name: "Allow Eye Break to remind you?" }).count()) === 0 && !bos.frames.some((frame) => frame.includes('"consent.asked"') && frame.includes("eye-break")),
  );
  sendBo("consent.answer", { consent: eyeAsk.payload.consent, grant: "once" });
  check("nor can Bo answer it: it is the owner’s", await says(bo, `Only ${host} can do that.`));
  check("so it stays open for him", !events().some((event) => event.kind === "consent.answered" && event.payload.consent === eyeAsk.payload.consent) && (await eyeAsks.isVisible()));
  await eyeAsks.getByRole("button", { name: "Allow access", exact: true }).click();
  check("the owner allows his Eye Break and it waits in his bar", await owner.locator(".hs-extra-item[data-extra=EyeBreak]").waitFor({ timeout: 30000 }).then(() => true, () => false));
  const eyeApp = events().find((event) => event.kind === "chat.access_granted").payload.app;
  const refusals = () => bos.frames.filter((frame) => frame.includes('"owner_only"')).length;
  const refusedBefore = refusals();
  sendBo("chat.access_remove", { app: eyeApp });
  sendBo("bar.place", { app: eyeApp, standing: "out_of_bar" });
  const bothRefused = async () => {
    for (const _ of Array.from({ length: 50 })) {
      if (refusals() >= refusedBefore + 2) return true;
      await bo.waitForTimeout(100);
    }
    return false;
  };
  check("nor can Bo take Eye Break's access to chats away or move it out of the bar: both are refused as the owner's", await bothRefused(), refusals() - refusedBefore);
  check(
    "so Eye Break keeps its access and its place in the owner's bar",
    !events().some((event) => event.kind === "chat.access_removed" || (event.kind === "bar.placed" && event.payload.standing === "out_of_bar")) &&
      (await owner.locator(".hs-extra-item[data-extra=EyeBreak]").isVisible()),
  );
  await bo.context().close();
  await owner.locator(".hs-appbar [data-share]").click();
  await sheet.locator(".hs-row").filter({ hasText: "Bo" }).locator('[data-press="Revoke"]').click();
  await sheet.locator('.hs-row-confirm [data-press="Revoke"]').click();
  check("the owner revokes Bo's link", await allowIfAsked(async () => (await sheet.locator(".hs-row").filter({ hasText: "Bo" }).count()) === 0));
  await sheet.locator("[role=radio]", { hasText: "Drive the agents" }).click();
  await closeSheet();
  await sheet.waitFor({ state: "detached", timeout: 10000 });
  check("she lands in it live, without a reload", await inThread(guest, answer));
  check(
    "her composer says what she may do, without the owner's model chip",
    (await guest.locator("#ch-say").getAttribute("placeholder")) === "Message the agents…" &&
      (await guest.locator("[data-guest-note]").innerText()) === `You can drive the agents. ${host} answers anything that runs code or leaves ${host}’s computer.` &&
      (await guest.locator(".ch-model").count()) === 0,
  );
  check("still no New chat or + for her", (await guest.locator("[data-chat-new], [data-chat-new-in]").count()) === 0);
  send("dictation.prepare", {});
  check("an owner-only command is refused in plain words naming the owner", await says(guest, `Only ${host} can do that.`));
  check("the session jargon never reaches her", !(await guest.locator("body").innerText()).includes("owner of the session"));
  check("the owner sees Asya's face in the bar", await settled(owner, () => !!document.querySelector('.hs-appbar .hs-people [aria-label="Asya"]')));
  check("and Asya is viewing the chat", await settled(owner, () => document.querySelector("[data-viewing]")?.textContent.trim().endsWith("Asya is viewing")));
  await shoot(owner, "e2e-owner-viewing-1440");
  await narrow(owner, "e2e-owner-viewing");
  const crossing = () =>
    owner.evaluate(() => {
      const box = (element) => element.getBoundingClientRect();
      const shown = (element) => box(element).width > 0 && box(element).height > 0 && getComputedStyle(element).visibility !== "hidden";
      return [
        [".hs-appbar-title", ".hs-appbar-trail > *, .hs-appbar-trail .hs-people > *, .hs-appbar-lead > *"],
        [".ch-title h1, .ch-title .ch-workspace", ".ch-head-trail > *, .ch-head-trail .ch-here > *, .ch-head-trail .hs-people > *, .ch-head-lead > *"],
      ].flatMap(([titles, around]) =>
        [...document.querySelectorAll(titles)].filter(shown).flatMap((title) => {
          const t = box(title);
          return [...document.querySelectorAll(around)]
            .filter(shown)
            .filter((control) => {
              const c = box(control);
              return c.left < t.right && t.left < c.right && c.top < t.bottom && t.top < c.bottom;
            })
            .map((control) => `${control.className || control.tagName} [${Math.round(box(control).left)}–${Math.round(box(control).right)}] over ${title.className || title.tagName} [${Math.round(t.left)}–${Math.round(t.right)}]`);
        }),
      );
    });
  for (const width of [960, 1024, 1180, 1440, 390]) {
    await owner.setViewportSize({ width, height: width === 390 ? 844 : 900 });
    await owner.waitForTimeout(400);
    const crossed = await crossing();
    check(`at ${width} with Asya here the bars' titles and their controls never overlap`, crossed.length === 0, crossed.join("; "));
    if ([1440, 1024, 390].includes(width)) await shoot(owner, `e2e-owner-bar-guest-${width}`);
  }
  await owner.setViewportSize({ width: 1440, height: 900 });
  await owner.waitForTimeout(400);
  await shoot(guest, "e2e-guest-in-1440");
  await narrow(guest, "e2e-guest-in");

  await guest.locator("[data-leave]").click();
  check("Leave brings the Join card back", await settled(guest, () => !!document.querySelector("[data-join]")));
  await guest.locator("#guest-join").click();
  await guest.locator(".ch-thread").getByText(answer, { exact: true }).first().waitFor({ timeout: 30000 });

  await guest.locator("#ch-say").fill(asked);
  await guest.locator("#ch-say").press("Enter");
  check("her message reaches the owner's thread", await inThread(owner, asked));
  await inThread(owner, told, 60000);

  await owner.getByRole("button", { name: "New chat in sqlgg", exact: true }).click();
  await owner.locator("#ch-say").fill(cache);
  await owner.locator("#ch-say").press("Enter");
  const option = (page) => page.locator(".ch-thread").getByRole("button", { name: "In memory", exact: true }).first();
  check("the agent asks in the new chat", await option(owner).waitFor({ timeout: 60000 }).then(() => true, () => false));
  await guest.locator("[data-chat]").filter({ hasText: cache }).first().click();
  check("Asya sees the question in that chat", await option(guest).waitFor({ timeout: 30000 }).then(() => true, () => false));
  await option(guest).click();
  const answered = (page, voice, who) =>
    settled(
      page,
      ([voice, who]) =>
        [...document.querySelectorAll(".ch-thread .ch-you-wrap[data-voice]")].some(
          (wrap) => wrap.dataset.voice === voice && wrap.querySelector(".ch-who")?.lastChild?.textContent.trim() === who && wrap.querySelector(".ch-you")?.textContent === "In memory",
        ),
      [voice, who],
    );
  check("she answers it: the owner's thread shows the answer under Asya, on the left", await answered(owner, "theirs", "Asya"));
  check("and hers under You, on the right", await answered(guest, "yours", "You"));
  const credited = events().find((event) => event.kind === "decision.answered");
  check("the log credits the answer to her", credited?.payload.by?.name === "Asya" && credited?.payload.choice === "In memory", JSON.stringify(credited));
  check("the agent goes on with her answer", await inThread(owner, cached, 60000));
  await shoot(owner, "e2e-answered-owner-1440");
  await shoot(guest, "e2e-answered-guest-1440");

  const frames = seen.frames.length;
  await owner.locator(".hs-extra-item[data-extra=EyeBreak]").click();
  await owner.locator(".hs-extra-pop").getByRole("button", { name: "Rest now" }).click();
  const cover = owner.locator(".ch-cover[data-cover=EyeBreak]");
  check("the owner rests: Eye Break covers his screen", await cover.waitFor({ timeout: 10000 }).then(() => true, () => false));
  await guest.waitForTimeout(2000);
  check("her screen stays as it was: no cover, no banner, no Eye Break", (await guest.locator(".ch-cover, .hs-extra-banner, [data-extra=EyeBreak], [data-extra-card=EyeBreak]").count()) === 0);
  check("the core never sent her his widget's appearance", !seen.frames.slice(frames).some((frame) => frame.includes('"chat.appeared"')) && !seen.frames.some((frame) => frame.includes('"chat.access_granted"')));
  await shoot(owner, "e2e-rest-owner-1440");
  await shoot(guest, "e2e-rest-guest-1440");
  const skip = await cover.locator(".ch-cover-skip").boundingBox();
  await owner.mouse.move(skip.x + skip.width / 2, skip.y + skip.height / 2);
  await owner.mouse.down();
  await owner.waitForTimeout(1400);
  await owner.mouse.up();
  await cover.waitFor({ state: "detached", timeout: 10000 });
  if (await owner.locator(".hs-extra-pop").count()) await owner.keyboard.press("Escape");
  await owner.locator(".hs-extra-pop").waitFor({ state: "detached", timeout: 5000 });

  await owner.locator(".hs-appbar [data-share]").click();
  const row = sheet.locator(".hs-row").filter({ hasText: "Asya" });
  await row.locator('[data-press="Revoke"]').click();
  await sheet.locator('.hs-row-confirm [data-press="Revoke"]').click();
  check(
    "Revoke (confirmed in the row) ends her invite: she sees This invite has ended",
    await allowIfAsked(async () => (await guest.locator("[data-ended]").count()) > 0),
  );
  check("in the owner's words", (await guest.locator("[data-ended]").innerText()).includes(`${host} ended it, or it ran out. Ask ${host} for a new link.`));
  const ended = Date.now();
  await guest.waitForTimeout(3000);
  check("her page stops reconnecting", seen.sockets.filter((socket) => socket.at > ended).length === 0, JSON.stringify(seen.sockets.filter((socket) => socket.at > ended)));
  check("and the card stays", (await guest.locator("[data-ended]").count()) === 1);
  check("and the sheet drops the dead link", await settled(owner, () => !document.querySelector(".hs-sheet-blocks .hs-link-text")));
  await shoot(guest, "e2e-guest-ended-1440");
  await narrow(guest, "e2e-guest-ended");
  await closeSheet();

  const firstKey = await owner.locator(".ch-list [data-chat]").first().getAttribute("data-chat");
  await owner.getByRole("button", { name: "New chat in sqlgg", exact: true }).click();
  await owner.locator("#ch-say").fill(second);
  await owner.locator("#ch-say").press("Enter");
  await owner.locator(".ch-thread").getByText(secondAnswer, { exact: true }).first().waitFor({ timeout: 60000 });
  const title = (await owner.locator(".ch-title h1").innerText()).trim();
  const keys = await owner.locator(".ch-list [data-chat]").evaluateAll((rows) => rows.map((row) => row.getAttribute("data-chat")));
  check("the owner now has three chats in sqlgg", keys.length === 3 && keys.includes(firstKey), JSON.stringify(keys));

  await owner.locator(".hs-appbar [data-share]").click();
  check(
    "Share in a chat invites to this chat by default, in the board's scope-c words",
    await settled(owner, () => {
      const blocks = document.querySelector(".hs-sheet-blocks");
      const text = blocks?.textContent ?? "";
      return (
        text.includes("Invite to this chat") &&
        text.includes("All of sqlgg") &&
        text.includes("They see this chat, its changes and the files it touches. Nothing else of yours.") &&
        blocks.querySelector('[role=radio][data-pick="This chat"]')?.getAttribute("aria-checked") === "true"
      );
    }),
  );
  await owner.locator(".hs-sheet-blocks .hs-entry-input").fill("Asya");
  await shoot(owner, "e2e-owner-chat-sheet-1440");
  await narrow(owner, "e2e-owner-chat-sheet");
  await sheet.locator('[data-press="Create link"]').click();
  check("Create link shows a link to this chat", await allowIfAsked(async () => /can drive the agents in this chat until/.test(await sheet.innerText())), await sheet.innerText());
  const chatLink = (await owner.locator(".hs-link-text").inputValue()).replace(tailnet, url.origin);
  check("its row says This chat", (await sheet.locator(".hs-row").filter({ hasText: "Asya" }).last().innerText()).includes("This chat"));
  await closeSheet();

  const { page: asya, seen: hers, send: sendHers } = await visitor("asya");
  await asya.goto(`${chatLink}&workspace=home`);
  await asya.locator("[data-join]").waitFor({ timeout: 60000 });
  check("the Join card says the owner invited her to a chat", (await asya.locator(".hs-guest-label").innerText()) === `${host} invited you to a chat`);
  check("its heading is the chat's title and its line the project", (await asya.locator(".hs-guest-card h2").innerText()) === title && (await asya.locator(".hs-guest-context").innerText()).trim().startsWith("sqlgg"), title);
  check("everyone in the chat sees her name", (await asya.locator("[data-join]").innerText()).includes("Everyone in the chat sees this name."));
  await shoot(asya, "e2e-chat-join-1440");
  await narrow(asya, "e2e-chat-join");

  await asya.locator("#guest-join").click();
  check("Join lands her in that chat", await inThread(asya, secondAnswer), (await asya.locator("body").innerText()).slice(0, 400));
  check("her top line says one chat", (await asya.locator("[data-host]").innerText()) === `${host}’s TeaIDE · one chat`);
  check("the bar names the app, Chats, and leaves the chat's title to the thread's own header", (await asya.locator(".hs-appbar-title").innerText()).trim() === "Chats", await asya.locator(".hs-appbar-title").innerText());
  check(
    "the chat stands alone: no list, no way back, no panel, no New chat",
    !(await asya.locator(".ch-list").isVisible()) && (await asya.locator(".ch-thread-back, .ch-panel-toggle, [data-chat-new], [data-chat-new-in]").count()) === 0,
  );
  const listed = await asya.locator(".ch-list [data-chat]").evaluateAll((rows) => rows.map((row) => row.getAttribute("data-chat")));
  check("her list holds only her chat", listed.length <= 1 && !listed.includes(firstKey), JSON.stringify(listed));
  const [kind, rest] = firstKey.split(/:(.*)/s);
  const id = rest.split("@")[0];
  const session = kind === "goal" ? ["goal", { goal: id }] : ["thread", { conversation: id }];
  sendHers("chat.say", { text: "Hello from outside", session, delivery: null, attachments: null });
  check("writing in the other chat is refused in plain words", await says(asya, `You were invited to one chat. Other chats stay with ${host}.`));
  sendHers("tool.call", { call: "peek", integration: "agents", tool: "chat", arguments: kind === "goal" ? { goal: id } : { thread: id } });
  sendHers("file.open", { path: "README.md" });
  check("a file outside her chat is refused in plain words", await says(asya, "README.md is outside this chat. You can open the files it touches."));
  await asya.waitForTimeout(1500);
  const leaked = hers.frames.find((frame) => [request, answer, asked, told, "a SQL code generator"].some((words) => frame.includes(words)));
  check("nothing of the other chat or the outside file ever reaches her page", leaked === undefined, leaked?.slice(0, 300));
  await shoot(asya, "e2e-chat-in-1440");
  await narrow(asya, "e2e-chat-in");

  // Together (board L: typing, queued, viewing). While the agent works on the owner's words, Asya types and writes;
  // her words queue under her name, anyone reorders or removes them, and each lands in the thread under its author.
  await owner.locator("#ch-say").fill(slow);
  await owner.locator("#ch-say").press("Enter");
  await owner.locator(".ch-thread").getByText(slow, { exact: true }).first().waitFor({ timeout: 30000 });
  await asya.locator("#ch-say").pressSequentially(first.slice(0, 14), { delay: 60 });
  check(
    "the owner sees Asya is typing above the composer and in the presence strip",
    await settled(owner, () => document.querySelector("[data-typing]")?.lastChild?.textContent === "Asya is typing…" && document.querySelector(".ch-presence-words")?.textContent === "Asya is typing…", null, 8000),
  );
  await shoot(owner, "e2e-typing-owner-1440");
  await narrow(owner, "e2e-typing-owner");
  await asya.locator("#ch-say").fill(first);
  await asya.locator("#ch-say").press("Enter");
  check("the typing line goes once she sends", await settled(owner, () => !document.querySelector("[data-typing]"), null, 8000));
  const rows = (page) => page.locator(".ch-queued li").evaluateAll((items) => items.map((item) => [item.dataset.queuedBy, item.querySelector(".ch-queued-text")?.textContent]));
  check("her message queues under her name", await settled(owner, (words) => [...document.querySelectorAll(".ch-queued li")].some((item) => item.dataset.queuedBy === "Asya" && item.textContent.includes(words)), first));
  await owner.locator("#ch-say").fill(mine);
  await owner.locator("#ch-say").press("Enter");
  await asya.locator("#ch-say").fill(third);
  await asya.locator("#ch-say").press("Enter");
  const three = await settled(owner, () => document.querySelectorAll(".ch-queued li").length === 3);
  check(
    "the owner's queue reads Asya, You, Asya under Queued · 3 and who may change it",
    three &&
      JSON.stringify(await rows(owner)) === JSON.stringify([["Asya", first], ["You", mine], ["Asya", third]]) &&
      (await owner.locator(".ch-queued-head").innerText()).replace(/\s+/g, " ") === "Queued · 3 Anyone here can reorder, send now or remove",
    JSON.stringify(await rows(owner)),
  );
  check("hers reads You, the owner, You", await settled(asya, (host) => JSON.stringify([...document.querySelectorAll(".ch-queued li")].map((item) => item.dataset.queuedBy)) === JSON.stringify(["You", host, "You"]), host));
  check(
    "Move up is on every row but the first",
    (await owner.locator(".ch-queued li").first().getByRole("button", { name: "Move up" }).count()) === 0 && (await owner.locator(".ch-queued li").nth(2).getByRole("button", { name: "Move up" }).count()) === 1,
  );
  await shoot(owner, "e2e-queued-owner-1440");
  await narrow(owner, "e2e-queued-owner");
  await shoot(asya, "e2e-queued-guest-1440");
  await narrow(asya, "e2e-queued-guest");
  await owner.locator(".ch-queued li").nth(2).getByRole("button", { name: "Move up" }).click();
  check(
    "the owner moves her second message up, and her page sees the new order",
    await settled(asya, (words) => [...document.querySelectorAll(".ch-queued li .ch-queued-text")].map((text) => text.textContent).join("|") === words, [first, third, mine].join("|")),
  );
  await asya.locator(".ch-queued li").first().getByRole("button", { name: "Remove" }).click();
  check(
    "she removes her first, and the owner's queue drops it",
    await settled(owner, (words) => [...document.querySelectorAll(".ch-queued li .ch-queued-text")].map((text) => text.textContent).join("|") === words, [third, mine].join("|")),
  );
  const refused = async (page) => (await page.locator("body").innerText()).includes("was not confirmed");
  check("moving and removing raise no error on either page", !(await refused(owner)) && !(await refused(asya)));
  const order = await inThread(owner, mine, 60000);
  const thread = await owner.locator(".ch-thread").innerText();
  check("the queued words reach the thread in the new order once the agent is free", order && thread.indexOf(third) >= 0 && thread.indexOf(third) < thread.indexOf(mine));
  const labelled = (page) =>
    page.locator(".ch-thread .ch-you-wrap[data-voice]").evaluateAll((wraps) => wraps.map((wrap) => [wrap.dataset.voice, wrap.querySelector(".ch-who")?.lastChild?.textContent.trim(), wrap.querySelector(".ch-you")?.textContent]));
  const ownerLabels = await labelled(owner);
  check(
    "in the owner's thread her words sit left under Asya, his right under You",
    ownerLabels.some(([voice, who, text]) => voice === "theirs" && who === "Asya" && text === third) && ownerLabels.some(([voice, who, text]) => voice === "yours" && who === "You" && text === mine),
    JSON.stringify(ownerLabels),
  );
  check("the removed message never reached the agent", !thread.includes(first));
  check(
    "the agent's turns carry its own label, its unknown model (replay) a neutral agent face, never a letter",
    await owner.locator(".ch-thread > .ch-who[data-who=Agent]").evaluateAll((labels) => labels.length > 0 && labels.every((label) => label.querySelector(".hs-face .hs-face-mark") && label.querySelector(".hs-face").textContent === "")),
  );
  await inThread(asya, mine, 30000);
  const hersLabels = await labelled(asya);
  check(
    "on her page the owner's words never look like hers: they sit left under his name",
    hersLabels.some(([voice, who, text]) => voice === "theirs" && who === host && text === mine) && hersLabels.some(([voice, who, text]) => voice === "yours" && who === "You" && text === third),
    JSON.stringify(hersLabels),
  );
  await shoot(owner, "e2e-viewing-owner-1440");
  await narrow(owner, "e2e-viewing-owner");
  await shoot(asya, "e2e-viewing-guest-1440");
  await narrow(asya, "e2e-viewing-guest");

  const [ownKind, ownRest] = (await owner.locator(".ch-list [data-chat]").evaluateAll((rows, first) => rows.map((row) => row.getAttribute("data-chat")).find((key) => key !== first), firstKey)).split(/:(.*)/s);
  const ownId = ownRest.split("@")[0];
  ownSocket.core.send(JSON.stringify({ kind: "model.configure", payload: { choice: ["claude_model", { model: "sonnet" }], key: null } }));
  await owner.waitForTimeout(800);
  ownSocket.core.send(JSON.stringify({ kind: "chat.model", payload: { session: ownKind === "goal" ? ["goal", { goal: ownId }] : ["thread", { conversation: ownId }], choice: ["claude_model", { model: "sonnet" }] } }));
  await owner.waitForTimeout(800);
  await owner.locator(".hs-appbar [data-share]").click();
  check(
    "Here now lists the chat's agent after the people: Claude · agent with Claude's mark",
    await settled(
      owner,
      (host) => {
        const words = [...document.querySelectorAll(".hs-sheet-blocks .hs-here-now > span")].map((span) => span.textContent);
        const claude = [...document.querySelectorAll(".hs-sheet-blocks .hs-here-now > span")].find((span) => span.textContent === "Claude · agent");
        return words[0] === `${host.charAt(0)}${host} (you) · owner` && words.indexOf("Claude · agent") > 0 && !!claude?.querySelector('.hs-face[data-ink="cyan"] .hs-face-mark');
      },
      capitalised,
    ),
    await owner.locator(".hs-sheet-blocks .hs-here-now").first().textContent().catch(() => ""),
  );
  await shoot(owner, "e2e-here-agents-1440");
  await narrow(owner, "e2e-here-agents");
  await closeSheet();
  const claudeTurns = () => [...document.querySelectorAll(".ch-thread > .ch-who[data-who=Claude]")].some((label) => label.querySelector('.hs-face[data-ink="cyan"] .hs-face-mark'));
  check("the chat's model labels its turns Claude with Claude's mark for the owner", await settled(owner, claudeTurns));
  check("and for her", await settled(asya, claudeTurns));

  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failed === 0 ? "people: all passed" : `people: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
