// Rooms (board L: agent-roles, reassign, driving): two agents work in one chat at once, each in its own lane. The owner
// calls Claude by name and the chat becomes a room on its branch; Claude writes the plan and claims tasks 1 and 2. Asya
// joins the chat and calls Codex, which joins in her lane. The owner reassigns task 2 to Codex from the plan: the Gave
// line says the claim moved and the lease went up. Both agents then edit lib/syntax.ml at once, each in its lane, in
// adjacent definitions: each turn ends in a checkpoint, and the second merges into the room's branch by definition;
// git holds both lanes' commits. Codex tells Claude about it with Room.say, and Claude's answer reads "answering
// Codex". With two agents here the composer has a To chip (board L: to, to-pick): each person's own agent by default,
// a list of who answers that the arrow keys, Enter and Escape drive, @Name moving the chip instead of staying in the
// words, and words sent to the chip's agent with no @ prefix. Asya's + says how she would bring her own agent. The
// owner's @ opens a picker of the room's agents, the project's others and the people here, which the arrow keys move
// through; the owner's + opens Share → Agents ready to add one, and Add to this chat calls Qwen in as typing "@Qwen join
// us here" would. Replay only, a scratch home and a scratch clone.
// Usage: node room.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir, userInfo } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-room-")));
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
mkdirSync(join(repo, "lib"), { recursive: true });
mkdirSync(join(repo, "test"));
const git = (...args) => execFileSync("git", ["-C", repo, ...args], { encoding: "utf8" });
git("init", "-q", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
const syntax = [
  "let infer_schema env stmt =",
  "  match stmt with",
  "  | Select s -> s.columns",
  "  | Union (a, _) -> infer_schema env a",
  "let parse_cte name body =",
  "  Cte { name; body }",
  "",
].join("\n");
writeFileSync(join(repo, "lib", "syntax.ml"), syntax);
writeFileSync(join(repo, "test", "cte.sql"), "-- CTE cases\n");
git("add", ".");
git("commit", "-q", "-m", "Fixture");
mkdirSync(join(repo, ".teaide"));

const program = (lines) => ["```elm", "module Main exposing (main)", "", "import Agent exposing (..)", "import Room", "", "", "main : Task String String", "main =", ...lines, "```"].join("\n");
const turns = (first, final, wait) => [{ reply: first, ...(wait ? { wait } : {}) }, ...Array.from({ length: 6 }, () => ({ reply: final }))];
const plain = (words) => Array.from({ length: 6 }, () => ({ reply: words }));
const opening = "Fix CTE with UNION";
const opened = "Looking at the CTE schema.";
const planWords = "@Claude plan the CTE fix";
const planned = "Planned three tasks; I took 1 and 2.";
const joinWords = "@Codex join us here";
const joined = "Here, in Asya’s lane.";
const testsWords = "write the UNION tests";
const tested = "Wrote the UNION tests and gave parse_cte its columns.";
const fixWords = "fix infer_schema for UNION";
const fixed = "infer_schema checks both branches now.";
const told = "I changed parse_cte’s signature; Claude, your call site needs the new argument.";
const picked = "Picked it up.";
const claudeScript = join(repo, ".teaide", "claude.json");
const codexScript = join(repo, ".teaide", "codex.json");
const qwenScript = join(repo, ".teaide", "qwen.json");
const added = "Here, in your lane.";
writeFileSync(qwenScript, JSON.stringify({ agent: { name: "Qwen", brand: "qwen", model: "Qwen 3.5 Coder" }, questions: [{ question: "join us here", turns: plain(added) }], goals: [] }));
writeFileSync(claudeScript, JSON.stringify({
  agent: { name: "Claude", brand: "claude", model: "Claude Sonnet 5.5" },
  questions: [
    { question: opening.toLowerCase(), turns: plain(opened) },
    {
      question: "plan the cte fix",
      turns: turns(
        program([
          '    Room.plan { title = "CTE schema from both branches" } Room.planOptions',
          '        |> andThen (\\_ -> Room.plan { title = "Tests for UNION CTEs" } Room.planOptions)',
          '        |> andThen (\\_ -> Room.plan { title = "Docs" } Room.planOptions)',
          '        |> andThen (\\_ -> Room.claim { task = 1 } { thread = Nothing, holds = Just [ "infer_schema" ], lease = Nothing })',
          '        |> andThen (\\_ -> Room.claim { task = 2 } { thread = Nothing, holds = Just [ "test/cte.sql" ], lease = Nothing })',
          '        |> mapErr (\\_ -> "the plan was refused")',
          '        |> map (\\_ -> "Planned.")',
        ]),
        planned,
      ),
    },
    {
      question: "fix infer_schema",
      turns: turns(
        program([
          '    edit { path = "lib/syntax.ml", old = "  | Union (a, _) -> infer_schema env a", new = "  | Union (a, b) -> check_arity env a b; infer_schema env a" }',
          '        |> mapErr (\\_ -> "the edit did not fit")',
          '        |> map (\\_ -> "Fixed.")',
        ]),
        fixed,
        2,
      ),
    },
    { question: "parse_cte’s signature", turns: plain(picked) },
  ],
  goals: [],
}));
writeFileSync(codexScript, JSON.stringify({
  agent: { name: "Codex", brand: "openai", model: "GPT-6.2 Astra" },
  questions: [
    { question: "join us here", turns: plain(joined) },
    {
      question: "write the union tests",
      turns: turns(
        program([
          '    edit { path = "lib/syntax.ml", old = "let parse_cte name body =", new = "let parse_cte ~columns name body =" }',
          '        |> andThen (\\_ -> write "test/cte.sql" "-- CTE cases\\nWITH t AS (SELECT 1 UNION SELECT 2) SELECT * FROM t;\\n")',
          '        |> mapErr (\\_ -> "the edit did not fit")',
          '        |> andThen (\\_ -> Room.say { to = "Claude", text = "' + told + '" } Room.sayOptions |> mapErr (\\_ -> "Claude did not hear it"))',
          '        |> map (\\_ -> "Wrote the tests.")',
        ]),
        tested,
        4,
      ),
    },
  ],
  goals: [],
}));
writeFileSync(join(repo, ".teaide", "model.json"), JSON.stringify({
  provider: "replay",
  script: claudeScript,
  profiles: [["replay_model", { script: claudeScript }], ["replay_model", { script: codexScript }], ["replay_model", { script: qwenScript }]],
}));

let browser;
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + String(detail).slice(0, 600) : ""}`);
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
  const page = async (who) => {
    const opened = await (await browser.newContext({ viewport: { width: 1440, height: 900 }, colorScheme: "dark", reducedMotion: "reduce" })).newPage();
    opened.on("pageerror", (error) => errors.push(`${who}: ${error}`));
    return opened;
  };
  const owner = await page("owner");
  const settled = (on, fn, arg, timeout = 30000) => on.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
  const inThread = (on, words, timeout = 30000) => settled(on, (words) => (document.querySelector(".ch-thread")?.textContent ?? "").includes(words), words, timeout);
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
  const say = async (on, words) => {
    await on.locator("#ch-say").fill(words);
    await on.locator("#ch-say").press("Enter");
  };
  const system = userInfo().username;
  const host = system.charAt(0).toUpperCase() + system.slice(1);

  await owner.goto(url.href);
  await owner.locator('.hs-dock [data-dock="view:threads"]').click();
  await owner.getByRole("button", { name: "New chat in sqlgg", exact: true }).click();
  await say(owner, opening);
  check("the owner starts a chat and its agent answers", await inThread(owner, opened, 60000));

  await say(owner, planWords);
  check("calling Claude by name makes the chat a room on its branch", await settled(owner, () => /fix-cte · 1 agent working · head [0-9a-f]{7}|fix-cte · head [0-9a-f]{7}/.test(document.querySelector(".ch-title")?.textContent ?? "")), await owner.locator(".ch-title").innerText());
  check("Claude writes the plan and claims tasks 1 and 2", await inThread(owner, planned, 60000));
  check(
    "the plan lists the three tasks with holders, holds and leases",
    await settled(owner, (host) => {
      const rows = [...document.querySelectorAll(".ch-plan li")].map((row) => row.textContent);
      return rows.length === 3 && rows[0].includes("1 · CTE schema from both branches") && rows[0].includes(`Claude (${host}) · holds infer_schema · lease 1`) && rows[1].includes("holds test/cte.sql · lease 2") && rows[2].includes("3 · Docs") && rows[2].includes("open") && rows[2].includes("Assign…");
    }, host),
    await owner.locator(".ch-plan").innerText().catch(() => ""),
  );
  check("Claude's words carry its lane and whom it answers", await settled(owner, (host) => [...document.querySelectorAll(".ch-who")].some((who) => who.textContent.includes(`Claude· ${host}’s lane· answering you`) || who.textContent.replace(/\s+/g, " ").includes(`Claude · ${host}’s lane · answering you`)), host));

  await owner.locator(".hs-appbar [data-share]").click();
  await owner.locator(".hs-sheet-blocks .hs-entry-input").fill("Asya");
  await sheet.locator('[data-press="Create link"]').click();
  check("the owner invites Asya to this chat", await allowIfAsked(async () => (await owner.locator(".hs-link-text").count()) > 0));
  const link = (await owner.locator(".hs-link-text").inputValue()).replace(tailnet, url.origin);
  await owner.locator(".hs-sheet-blocks .hs-sheet-close").first().click().catch(() => owner.keyboard.press("Escape"));
  const asya = await page("asya");
  await asya.goto(`${link}&workspace=home`);
  await asya.locator("#guest-join").click({ timeout: 60000 });
  check("Asya lands in the room", await inThread(asya, planned));

  await say(asya, joinWords);
  check("Asya calls Codex and it joins in her lane", await inThread(owner, joined, 60000));
  check("the header shows both agents over their lane owners' ink", await settled(owner, () => document.querySelectorAll("[data-viewing] .ch-lane").length >= 2));
  check("Codex's words read Asya's lane", await settled(owner, () => [...document.querySelectorAll('.ch-who[data-who="Codex"]')].some((who) => who.textContent.includes("Asya’s lane"))));

  const chip = (on) => on.evaluate(() => ({ to: document.querySelector(".ch-to")?.getAttribute("data-to"), placeholder: document.querySelector("#ch-say")?.getAttribute("placeholder"), open: document.querySelector(".ch-to")?.getAttribute("aria-expanded"), pointed: document.querySelector('#ch-to-list [aria-selected="true"]')?.getAttribute("data-addressee") ?? null, active: document.querySelector(".ch-to")?.getAttribute("aria-activedescendant") ?? null }));
  check("with two agents here, the owner's To chip is his own Claude: Message Claude…", await settled(owner, () => document.querySelector(".ch-to")?.getAttribute("data-to") === "Claude · yours" && document.querySelector("#ch-say")?.getAttribute("placeholder") === "Message Claude…"), JSON.stringify(await chip(owner)));
  check("Asya's To chip is her own Codex: Message Codex…", await settled(asya, () => document.querySelector(".ch-to")?.getAttribute("data-to") === "Codex · yours" && document.querySelector("#ch-say")?.getAttribute("placeholder") === "Message Codex…"), JSON.stringify(await chip(asya)));
  await shoot(asya, "e2e-room-to-1440");
  await narrow(asya, "e2e-room-to");
  await asya.locator(".ch-to").click();
  check(
    "the chip opens Who answers: each agent with where it thinks and who pays, then Everyone here",
    await settled(asya, (host) => {
      const rows = [...document.querySelectorAll("#ch-to-list [role=option] .ch-mention-text")].map((row) => row.textContent);
      return rows.length === 3 && rows.includes(`Claude · ${host}’s${host}’s lane · ${host} pays`) && rows.includes("Codex · yoursyour lane · you pay") && rows[2] === "Everyone herethe agents share it by the plan" && document.querySelector('#ch-to-list [aria-selected="true"]')?.getAttribute("data-addressee") === "Codex · yours";
    }, host),
    await asya.locator("#ch-to-list").innerText().catch(() => ""),
  );
  await shoot(asya, "e2e-room-to-pick-1440");
  await asya.setViewportSize({ width: 390, height: 844 });
  await asya.waitForTimeout(400);
  if (shots) await shoot(asya, "e2e-room-to-pick-390");
  await asya.setViewportSize({ width: 1440, height: 900 });
  await asya.keyboard.press("Escape");
  check("Escape shuts the list and keeps her Codex", await settled(asya, () => !document.querySelector("#ch-to-list") && document.querySelector(".ch-to")?.getAttribute("data-to") === "Codex · yours"));

  await owner.locator(".ch-to").focus();
  await owner.keyboard.press("ArrowDown");
  await owner.waitForTimeout(150);
  check("ArrowDown on the chip opens the list on the chosen agent", await settled(owner, () => document.querySelector(".ch-to")?.getAttribute("aria-expanded") === "true" && document.querySelector('#ch-to-list [aria-selected="true"]')?.getAttribute("data-addressee") === "Claude · yours"), JSON.stringify(await chip(owner)));
  await owner.keyboard.press("ArrowDown");
  await owner.waitForTimeout(150);
  check("ArrowDown moves to Codex, named by aria-activedescendant", await settled(owner, () => document.querySelector('#ch-to-list [aria-selected="true"]')?.getAttribute("data-addressee") === "Codex · Asya’s" && document.querySelector(".ch-to")?.getAttribute("aria-activedescendant") === "ch-to-1"), JSON.stringify(await chip(owner)));
  check("the pointed row shows the focus", await owner.evaluate(() => getComputedStyle(document.querySelector('#ch-to-list [aria-selected="true"]')).outlineStyle === "solid"));
  await owner.keyboard.press("Enter");
  check("Enter picks Codex: Message Codex…, the list shut", await settled(owner, () => document.querySelector(".ch-to")?.getAttribute("data-to") === "Codex · Asya’s" && document.querySelector("#ch-say")?.getAttribute("placeholder") === "Message Codex…" && !document.querySelector("#ch-to-list")), JSON.stringify(await chip(owner)));
  await owner.locator(".ch-to").click();
  await owner.locator('#ch-to-list [aria-selected="true"]').waitFor();
  await owner.keyboard.press("ArrowUp");
  await owner.waitForTimeout(150);
  await owner.keyboard.press("ArrowUp");
  await owner.waitForTimeout(150);
  check("ArrowUp wraps from Codex past Claude to Everyone here", await settled(owner, () => document.querySelector('#ch-to-list [aria-selected="true"]')?.getAttribute("data-addressee") === "Everyone here"), JSON.stringify(await chip(owner)));
  await owner.keyboard.press("Escape");
  check("Escape keeps Codex", await settled(owner, () => !document.querySelector("#ch-to-list") && document.querySelector(".ch-to")?.getAttribute("data-to") === "Codex · Asya’s"));
  await owner.locator("#ch-say").fill("@Claude ");
  check("typing @Claude moves the chip to Claude and leaves no @Claude in the words", await settled(owner, () => document.querySelector(".ch-to")?.getAttribute("data-to") === "Claude · yours" && document.querySelector("#ch-say")?.value === ""), JSON.stringify(await chip(owner)));

  await owner.locator(".ch-plan li").nth(1).getByRole("button", { name: "Reassign" }).click();
  check("Reassign asks to give task 2 to Asya's Codex", await settled(owner, () => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent === "Give task 2 to Asya’s Codex?"), await sheet.innerText().catch(() => ""));
  check("its claim moves with it, lease 2 → 3", (await sheet.innerText()).includes("Its claim · test/cte.sql · lease 2 → 3"), await sheet.innerText());
  await shoot(owner, "e2e-room-reassign-1440");
  await narrow(owner, "e2e-room-reassign");
  await sheet.locator('[data-press="Reassign"]').click();
  check("the Gave line says the claim moved and the lease went up", await inThread(owner, "Gave task 2 to Codex (Asya)") && (await inThread(owner, "its claim moved, lease 2 → 3")));
  check("the plan now has Codex holding task 2 at lease 3", await settled(owner, () => (document.querySelectorAll(".ch-plan li")[1]?.textContent ?? "").includes("Codex (Asya) · holds test/cte.sql · lease 3")));

  await say(asya, testsWords);
  await owner.waitForTimeout(500);
  await say(owner, fixWords);
  check("words sent to the chip's agent carry no @ prefix", (await inThread(owner, testsWords)) && (await inThread(owner, fixWords)) && !(await owner.locator(".ch-thread").innerText()).includes("@Codex write"), await owner.locator(".ch-thread").innerText());
  check("both agents work at once: two live lines and 2 agents working", await settled(owner, () => document.querySelectorAll(".ch-live").length >= 2 && (document.querySelector(".ch-title")?.textContent ?? "").includes("2 agents working"), null, 20000), await owner.locator(".ch-title").innerText());
  await shoot(owner, "e2e-room-working-1440");
  check("Claude edits lib/syntax.ml in its lane", await inThread(owner, fixed, 60000));
  check("Codex edits lib/syntax.ml in its lane", await inThread(owner, tested, 60000));
  check(
    "a checkpoint merges both lanes by definition",
    await inThread(owner, "merged by definition: infer_schema (Claude) and parse_cte (Codex)", 30000) || (await inThread(owner, "merged by definition: parse_cte (Codex) and infer_schema (Claude)", 1000)),
    await owner.locator(".ch-thread").innerText(),
  );
  const merged = git("show", "fix-cte:lib/syntax.ml");
  check("the room's branch holds both lanes' edits", merged.includes("check_arity env a b") && merged.includes("let parse_cte ~columns name body ="), merged);
  const log = git("log", "--format=%an %s%n%b", "fix-cte");
  check("each lane's checkpoint is on it, authored by its agent's owner, with Assisted-by, TeaIDE-Host and our checkpoint id", log.includes("TeaIDE-Agent: Claude") && log.includes("TeaIDE-Agent: Codex") && log.includes(`${host} `) && log.includes("Asya ") && log.includes("Assisted-by: Codex/GPT-6.2 Astra") && log.includes("TeaIDE-Host: ") && log.includes("TeaIDE-Checkpoint: fix-cte/") && log.includes("TeaIDE-Claim:"), log);
  check("Codex's word to Claude comes back answering Codex", await settled(owner, () => [...document.querySelectorAll('.ch-who[data-who="Claude"]')].some((who) => who.textContent.includes("answering Codex")), null, 60000) && (await inThread(owner, picked)));
  check("the header is back in sync with the room's head", await settled(owner, () => /fix-cte · head [0-9a-f]{7} · in sync/.test(document.querySelector(".ch-title")?.textContent ?? ""), null, 30000), await owner.locator(".ch-title").innerText());
  const show = owner.locator(".ch-act-git").last();
  await show.click();
  check("Show in git opens the room branch's log and the trailers", await settled(owner, () => [...document.querySelectorAll(".ch-git code")].some((line) => line.textContent.startsWith("$ git log --oneline -2 fix-cte"))));
  await owner.locator(".ch-thread").evaluate((thread) => thread.lastElementChild?.scrollIntoView({ block: "end" }));
  await shoot(owner, "e2e-room-driving-1440");
  if (shots) {
    const measured = await owner.evaluate(() => {
      const parts = { who: ".ch-who", act: ".ch-line > .ch-act", by: ".ch-act-by", plan: ".ch-plan", row: ".ch-plan li", head: ".ch-plan-head", git: ".ch-git", lane: "[data-viewing] .ch-lane", subtitle: ".ch-title .ch-workspace" };
      return Object.fromEntries(Object.entries(parts).map(([name, selector]) => {
        const found = document.querySelector(selector);
        if (!found) return [name, null];
        const style = getComputedStyle(found);
        const box = found.getBoundingClientRect();
        return [name, { height: Math.round(box.height), font: style.fontSize, line: style.lineHeight, family: style.fontFamily.split(",")[0], colour: style.color, padding: style.padding, radius: style.borderRadius, background: style.backgroundColor }];
      }));
    });
    writeFileSync(join(shots, "e2e-room-measured.json"), JSON.stringify(measured, null, 1));
  }
  await narrow(owner, "e2e-room-driving");
  await show.click();

  await owner.locator('.ch-lane[data-agent="Codex"]').first().click();
  check("an agent's card shows its roles, set by its owner", await settled(owner, () => {
    const text = document.querySelector(".hs-sheet-blocks")?.textContent ?? "";
    return text.includes("Roles · Asya sets them") && text.includes("Builder") && text.includes("Answerer") && text.includes("In this room Codex is Builder and Answerer.");
  }), await sheet.innerText().catch(() => ""));
  await shoot(owner, "e2e-room-agent-1440");
  await narrow(owner, "e2e-room-agent");
  await owner.locator(".hs-sheet-blocks .hs-sheet-close").first().click();

  await asya.locator('.hs-appbar [aria-label="Bring your agent"]').click();
  check("Asya's + opens Your agent", await settled(asya, () => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent === "Your agent" && (document.querySelector(".hs-sheet-blocks")?.textContent ?? "").includes("Bring your own agent into")));
  await asya.keyboard.press("Escape");

  const options = () => [...document.querySelectorAll("#ch-mention [role=option] .ch-mention-text")].map((option) => option.textContent);
  await owner.locator("#ch-say").fill("@");
  check(
    "@ opens the picker: the room's agents, the project's others and the people here",
    await settled(owner, (host) => {
      const found = [...document.querySelectorAll("#ch-mention [role=option] .ch-mention-text")].map((option) => option.textContent);
      return found.some((text) => text === `Claudein this chat · ${host}’s lane`) && found.some((text) => text === "Codexin this chat · Asya’s lane") && found.some((text) => text === "Qwenon this Mac · add it to the chat") && found.some((text) => text === "Asyahere now");
    }, host),
    await owner.evaluate(options),
  );
  await owner.locator("#ch-say").press("ArrowDown");
  await owner.waitForTimeout(150);
  const pointed = () => document.querySelector('#ch-mention [aria-selected="true"]')?.getAttribute("data-callee");
  check("ArrowDown moves the @ picker's pointer to the second row", await settled(owner, () => document.querySelectorAll("#ch-mention [role=option]")[1]?.getAttribute("aria-selected") === "true" && document.querySelector("#ch-say")?.getAttribute("aria-activedescendant") === "ch-mention-1"), await owner.evaluate(pointed));
  await owner.locator("#ch-say").press("ArrowUp");
  await owner.waitForTimeout(150);
  await owner.locator("#ch-say").press("ArrowUp");
  await owner.waitForTimeout(150);
  check("ArrowUp wraps to the last row", await settled(owner, () => { const rows = document.querySelectorAll("#ch-mention [role=option]"); return rows[rows.length - 1]?.getAttribute("aria-selected") === "true"; }), await owner.evaluate(pointed));
  await owner.locator("#ch-say").press("ArrowDown");
  await owner.waitForTimeout(150);
  await owner.locator("#ch-say").press("ArrowDown");
  await owner.waitForTimeout(150);
  await owner.locator("#ch-say").press("Enter");
  check("Enter picks the pointed row: Codex moves the chip, no @ stays", await settled(owner, () => document.querySelector(".ch-to")?.getAttribute("data-to") === "Codex · Asya’s" && document.querySelector("#ch-say")?.value === "" && !document.querySelector("#ch-mention")), JSON.stringify(await chip(owner)));
  await owner.locator("#ch-say").fill("@");
  await shoot(owner, "e2e-room-mention-1440");
  await narrow(owner, "e2e-room-mention");
  await owner.locator("#ch-say").fill("@Q");
  check("what follows the @ filters the picker", await settled(owner, () => [...document.querySelectorAll("#ch-mention [role=option]")].length === 1), await owner.evaluate(options));
  await owner.locator('#ch-mention [data-callee="Qwen"]').click();
  check("choosing puts @Name in the composer", await settled(owner, () => document.querySelector("#ch-say")?.value === "@Qwen " && !document.querySelector("#ch-mention")), await owner.locator("#ch-say").inputValue());
  await owner.locator("#ch-say").fill("@C");
  check("@C opens the picker on Claude and Codex", await settled(owner, () => { const names = [...document.querySelectorAll("#ch-mention [role=option]")].map((option) => option.getAttribute("data-callee")); return names.includes("Claude") && names.includes("Codex") && names.every((name) => name.startsWith("C")); }), await owner.evaluate(options));
  await owner.locator("#ch-say").press("Escape");
  check("Escape shuts the picker", await settled(owner, () => !document.querySelector("#ch-mention")));
  await owner.locator("#ch-say").fill("");

  await owner.locator('.hs-appbar [aria-label="Add an agent"]').click();
  check(
    "the owner's + opens Share on Agents, adding",
    await settled(owner, () => {
      const text = document.querySelector(".hs-sheet-blocks")?.textContent ?? "";
      return document.querySelector('.hs-tabs [aria-selected="true"]')?.textContent === "Agents" && text.includes("Here now") && text.includes("Add one of yours") && !!document.querySelector('.hs-row[data-row="Qwen"] [data-press="Add to this chat"]') && !document.querySelector('.hs-row[data-row="Codex"] [data-press]');
    }),
    await sheet.innerText().catch(() => ""),
  );
  await shoot(owner, "e2e-room-agents-add-1440");
  await narrow(owner, "e2e-room-agents-add");
  await sheet.locator('.hs-row[data-row="Qwen"] [data-press="Add to this chat"]').click();
  check("Add to this chat calls Qwen in, in the owner's lane, as @Qwen join us here does", await inThread(owner, added, 60000) && (await settled(owner, (host) => [...document.querySelectorAll('.ch-who[data-who="Qwen"]')].some((who) => who.textContent.includes(`${host}’s lane`)), host)) && (await inThread(owner, "@Qwen join us here", 1000)), await owner.locator(".ch-thread").innerText());
  check("the sheet closes and the header shows three agents", (await sheet.count()) === 0 && (await settled(owner, () => document.querySelectorAll("[data-viewing] .ch-lane").length >= 3)));

  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  failed += 1;
  console.log("FAIL  " + (error?.stack ?? error));
} finally {
  if (browser) await browser.close();
  try { invoke(["daemon", "stop"]); } catch {}
}
console.log(failed === 0 ? "room: all passed" : `room: ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
