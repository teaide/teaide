// People (board L, People.dc.html, scope b: the project): the owner opens a chat in sqlgg, presses Share and the People
// sheet invites Asya to drive the agents; Create link (after the system sheet, if it asks) shows the link once. A
// second browser opens it: the Join card names who invited her to sqlgg, her name read-only and when the link stops;
// Join lands her in the chat the owner is in, under the top line "<owner>’s TeaIDE · sqlgg" with Leave, and the
// composer says what she may do. The owner sees her face in the bar and "Asya is viewing". Leave brings the Join card
// back. Her message reaches the owner's thread. The owner revokes the link in the sheet: she sees "This invite has
// ended" and her page stops reconnecting. No page errors. Replay only, a scratch home.
// Usage: node people.mjs [build dir] [screenshots dir].
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-people-")));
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
  TEAIDE_TEAM_STORE: "file",
};
const invoke = (args) => execFileSync(core, args, { env, encoding: "utf8", timeout: 25000 });
setTimeout(() => {
  console.log("FAIL  the run took more than four minutes");
  process.exit(1);
}, 240000).unref();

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
const said = (words) => ["```json", JSON.stringify({ target: "project", no_work: words }), "```"];
const replay = join(repo, ".teaide", "replay.json");
writeFileSync(replay, JSON.stringify({
  questions: [request, asked].map((question, at) => ({ question, turns: Array.from({ length: 3 }, () => ({ reply: [answer, told][at] })) })),
  goals: [request, asked].map((goal, at) => ({ goal, planner: Array.from({ length: 3 }, () => ({ reply: said([answer, told][at]) })) })),
}));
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

  await owner.goto(url.href);
  await owner.locator('.hs-dock [data-dock="view:threads"]').click();
  await owner.getByRole("button", { name: "New chat in sqlgg", exact: true }).click();
  await owner.locator("#ch-say").fill(request);
  await owner.locator("#ch-say").press("Enter");
  await owner.locator(".ch-thread").getByText(answer, { exact: true }).first().waitFor({ timeout: 60000 });
  check("the owner has a chat in sqlgg with the agent's answer", true);

  await owner.locator(".hs-appbar [data-share]").click();
  check("Share opens the People sheet", await settled(owner, () => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent === "People"));
  check(
    "the sheet invites to sqlgg by name, in the board's scope-b words",
    await settled(owner, () => {
      const text = document.querySelector(".hs-sheet-blocks")?.textContent ?? "";
      return text.includes("Invite to sqlgg") && text.includes("All of sqlgg") && text.includes("They see sqlgg’s chats and files. Not your other projects.");
    }),
  );
  await owner.locator(".hs-sheet-blocks .hs-entry-input").fill("Asya");
  await shoot(owner, "e2e-owner-sheet-1440");
  await narrow(owner, "e2e-owner-sheet");
  await sheet.locator('[data-press="Create link"]').click();
  check("Create link (after the system sheet, if it asks) shows the link", await allowIfAsked(async () => (await owner.locator(".hs-link-text").count()) > 0));
  const link = await owner.locator(".hs-link-text").inputValue();
  check("the link carries a token", link.includes("token="), link);
  check("its helper says she can drive the agents in sqlgg", /can drive the agents in sqlgg until/.test(await sheet.innerText()), await sheet.innerText());
  await shoot(owner, "e2e-owner-link-1440");
  await narrow(owner, "e2e-owner-link");
  await owner.locator(".hs-sheet-blocks .hs-sheet-close, .hs-sheet-blocks [aria-label=Close]").first().click().catch(() => owner.keyboard.press("Escape"));

  const guestContext = await browser.newContext({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" });
  const guest = await guestContext.newPage();
  guest.on("pageerror", (error) => errors.push(`guest: ${error}`));
  const sockets = [];
  guest.on("websocket", (socket) => sockets.push({ url: socket.url(), at: Date.now() }));
  await guest.goto(`${link}&workspace=home`);
  await guest.locator("[data-join]").waitFor({ timeout: 60000 });
  const label = await guest.locator(".hs-guest-label").innerText();
  const host = (label.match(/^(.+) invited you to a project$/) ?? [])[1];
  check("the Join card says who invited her to a project", host !== undefined, label);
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
  await guest.locator(".ch-thread").getByText(answer, { exact: true }).first().waitFor({ timeout: 30000 });
  check("Join lands her in the chat the owner is in", true);
  check("her top line is the owner's TeaIDE and sqlgg, with Leave and no Home", (await guest.locator("[data-host]").innerText()) === `${host}’s TeaIDE · sqlgg` && (await guest.locator("[data-leave]").count()) === 1 && (await guest.locator("[data-start-home], [data-share]").count()) === 0);
  check(
    "her composer says what she may do",
    (await guest.locator("#ch-say").getAttribute("placeholder")) === "Message the agents…" &&
      (await guest.locator("[data-guest-note]").innerText()) === `You can drive the agents. ${host} answers anything that runs code or leaves ${host}’s computer.`,
  );
  check("the owner sees Asya's face in the bar", await settled(owner, () => !!document.querySelector('.hs-appbar .hs-people [aria-label="Asya"]')));
  check("and Asya is viewing the chat", await settled(owner, () => document.querySelector("[data-viewing]")?.textContent.trim().endsWith("Asya is viewing")));
  await shoot(owner, "e2e-owner-viewing-1440");
  await narrow(owner, "e2e-owner-viewing");
  await shoot(guest, "e2e-guest-in-1440");
  await narrow(guest, "e2e-guest-in");

  await guest.locator("[data-leave]").click();
  check("Leave brings the Join card back", await settled(guest, () => !!document.querySelector("[data-join]")));
  await guest.locator("#guest-join").click();
  await guest.locator(".ch-thread").getByText(answer, { exact: true }).first().waitFor({ timeout: 30000 });

  await guest.locator("#ch-say").fill(asked);
  await guest.locator("#ch-say").press("Enter");
  check("her message reaches the owner's thread", await settled(owner, (words) => (document.querySelector(".ch-thread")?.textContent ?? "").includes(words), asked, 30000));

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
  check("her page stops reconnecting", sockets.filter((socket) => socket.at > ended && socket.url.includes("/ws?")).length === 0, JSON.stringify(sockets.filter((socket) => socket.at > ended)));
  check("and the card stays", (await guest.locator("[data-ended]").count()) === 1);
  await shoot(guest, "e2e-guest-ended-1440");
  await narrow(guest, "e2e-guest-ended");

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
