// Brought agents (board L: agents, agents-bring): Asya brings her own Codex into Gleb's room. A plan answers only its
// owner (docs/decisions.md, 2026-12-19): her Codex signed in with her ChatGPT plan is brought taking no requests from
// others whatever her terms, and Gleb's request to it is refused in plain words before her device hears it; signed in
// with an API key, every mode of hers works. Two scratch homes, one
// per person. Gleb opens the room to brought agents (Share → Agents) and invites Asya. On her own device Asya runs
// `teaide bring LINK` with her own TeaIDE project and CODEX_HOME (a fake Codex app server, fake-models.mjs); in Gleb's
// room her "Your agent" sheet lists it and she brings it on her terms. Her Codex thinks on her device; its only tool
// is TeaIDE's MCP server, relayed over the sealed room link to Gleb's core, which performs each call in her lane: a
// write lands in her lane, the checkpoint's author is Asya with TeaIDE's trailers, and her login's token appears
// nowhere on Gleb's side. Her offer names her login's kind and her skills; her first turn reads a summary of the
// chat, a later one what was said since. Gleb's request to her Codex and its wish to run the tests ("Asks its owner")
// come to her page as cards she answers there. Pause stops her agent's turns. Secrets (board L, "Invite, secrets
// check"): the scratch clone holds a fake .env and a fake private key, and Gleb pastes a fake GitHub token in the chat;
// Create link says what the invite would reach, Show lists it, and Asya's page reads [redacted] where Gleb's reads the
// token; her Codex cannot read .env (a plain refusal), and cat through lane.run brings the key back redacted. MCP
// (docs/mcp.md): a replay agent outside TeaIDE, through `teaide mcp` alone, writes, checks and installs a widget "Ask
// Asya’s agent" (Room and Brought), each write asking Gleb on his page in plain words (its arguments behind Details,
// nothing overflowing at 1440 or 390) and going through once he allows it there; the widget appears in Gleb's chat
// and asks her Codex; the outside client reads the room with `listen`, says something in the chat as Gleb, reads who
// is here, and reorders the queue of a chat whose agent is working; a client on Asya's invite token is held to her
// chat and reads [redacted] where the token was. Replay and fakes only.
// Usage: node brought.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import { execFileSync, spawn } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, statSync, writeFileSync } from "node:fs";
import { tmpdir, userInfo } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";
import { writeCodex } from "./fake-models.mjs";

const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-brought-")));
const core = join(build, "core/bin/main.exe");
const tailnet = "https://teaide-e2e.invalid";
const home = (who) => ({
  ...process.env,
  TEAIDE_ORIGIN: tailnet,
  TEAIDE_HOME: join(scratch, who, "state"),
  TEAIDE_CONFIG: join(scratch, who, "config"),
  XDG_CONFIG_HOME: join(scratch, who, "xdg"),
  TEAIDE_PROJECTS: join(scratch, who, "projects"),
  TEAIDE_PROJECT_SEARCH_ROOTS: join(scratch, who),
  TEAIDE_TRUST: "yes",
  TEAIDE_KEYCHAIN: "off",
  TEAIDE_TEAM_STORE: "file",
});
const gleb = home("gleb");
const invoke = (args) => execFileSync(core, args, { env: gleb, encoding: "utf8", timeout: 25000 });
setTimeout(() => {
  console.log("FAIL  the run took more than twelve minutes");
  process.exit(1);
}, 720000).unref();

const repo = join(scratch, "gleb", "sqlgg");
mkdirSync(join(repo, "test"), { recursive: true });
const git = (...args) => execFileSync("git", ["-C", repo, ...args], { encoding: "utf8" });
git("init", "-q", "-b", "main");
git("config", "user.name", "Fixture");
git("config", "user.email", "fixture@example.invalid");
writeFileSync(join(repo, "test", "cte.sql"), "-- CTE cases\n");
const dbUrl = "postgres://sqlgg:fake-pass-7Q2x9w@localhost/sqlgg";
const stripeKey = "sk_test_FAKE0000000000000000e2e";
const keyBody = "b3BlbnNzaC1rZXktdjEAAAAAFAKEFAKEFAKEFAKEFAKEFAKEFAKEe2e";
const githubToken = "ghp_FakeE2eToken000000000000000000000000";
writeFileSync(join(repo, ".env"), `DATABASE_URL=${dbUrl}\nSTRIPE_KEY=${stripeKey}\n`);
mkdirSync(join(repo, "deploy"));
writeFileSync(join(repo, "deploy", "id_ed25519"), `-----BEGIN OPENSSH PRIVATE KEY-----\n${keyBody}\n-----END OPENSSH PRIVATE KEY-----\n`);
git("add", ".");
git("add", "-f", ".env");
git("commit", "-q", "-m", "Fixture");
mkdirSync(join(repo, ".teaide"));
const opening = "Fix CTE with UNION";
const opened = "Looking at the CTE schema.";
const claudeScript = join(repo, ".teaide", "claude.json");
const secretWords = "the deploy token is";
const noted = "Noted, I won't repeat it.";
const slowWords = "what takes the longest time";
writeFileSync(claudeScript, JSON.stringify({ agent: { name: "Claude", brand: "claude", model: "Claude Sonnet 5.5" }, questions: [{ question: slowWords, turns: [{ reply: "Took my time.", wait: 25 }] }, { question: secretWords, turns: Array.from({ length: 6 }, () => ({ reply: noted })) }, { question: opening.toLowerCase(), turns: Array.from({ length: 6 }, () => ({ reply: opened })) }], goals: [] }));
writeFileSync(join(repo, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: claudeScript }));

const asyaHome = join(scratch, "asya", "teaide");
const codexHome = join(scratch, "asya", "codex-home");
const bin = join(scratch, "asya", "bin");
for (const folder of [join(asyaHome, ".teaide"), codexHome, bin]) mkdirSync(folder, { recursive: true });
const credential = "sk-asya-fake-login-7f3c9a1e5b2d";
const planLogin = "plan-asya-fake-token-3e8b1c7d9a";
writeFileSync(join(codexHome, "auth.json"), JSON.stringify({ auth_mode: "chatgpt", OPENAI_API_KEY: null, tokens: { access_token: planLogin, account_id: "asya-account" } }));
mkdirSync(join(codexHome, "skills", "sql-review"), { recursive: true });
writeFileSync(join(codexHome, "skills", "sql-review", "SKILL.md"), "---\nname: sql-review\ndescription: Review SQL.\n---\nRead every query twice.\n");
writeFileSync(join(asyaHome, "AGENTS.md"), "Keep tests small. (Asya's AGENTS.md)\n");
writeFileSync(join(codexHome, "config.toml"), '[mcp_servers.her-notes]\ncommand = "her-notes-server"\n');
writeFileSync(join(asyaHome, ".teaide", "model.json"), JSON.stringify({ provider: "codex", model: "gpt-6-luna", effort: "medium" }));
const testsWords = "add the union test";
const added = "Added the UNION test in my lane.";
const runWords = "run the tests";
const ran = "The tests ran.";
const scenarioFile = join(scratch, "asya", "scenario.json");
writeFileSync(scenarioFile, JSON.stringify({
  asks: [
    { words: testsWords, calls: [{ mcp: ["lane__write", { path: "test/cte.sql", content: "-- CTE cases\nWITH t AS (SELECT 1 UNION SELECT 2) SELECT * FROM t;\n" }] }], say: added },
    { words: runWords, calls: [{ mcp: ["lane__run", { command: "grep -c UNION test/cte.sql" }] }], say: ran },
    { words: "show me the env", calls: [{ mcp: ["lane__read", { path: ".env" }] }, { mcp: ["lane__run", { command: "cat .env deploy/id_ed25519" }] }], say: "Read what I could." },
    { words: "anything else", calls: [], say: "Nothing else." },
    { words: "a widget asks", calls: [], say: "Nothing new, heard through the widget." },
  ],
  plans: [],
}));
writeCodex(bin, scenarioFile);
const asyaEnv = { ...home("asya"), CODEX_HOME: codexHome, PATH: bin + ":" + process.env.PATH, OPENAI_API_KEY: "" };

let browser;
let bringing;
const clients = [];
const mcp = (args, env) => {
  const child = spawn(core, ["mcp", ...args], { env, stdio: ["pipe", "pipe", "pipe"] });
  clients.push(child);
  const waiting = new Map();
  let next = 1;
  let buffer = "";
  child.stdout.on("data", (chunk) => {
    buffer += chunk;
    for (let at = buffer.indexOf("\n"); at >= 0; at = buffer.indexOf("\n")) {
      const line = buffer.slice(0, at).trim();
      buffer = buffer.slice(at + 1);
      const message = line ? JSON.parse(line) : {};
      waiting.get(message.id)?.(message);
      waiting.delete(message.id);
    }
  });
  const request = (method, params) =>
    new Promise((done) => {
      const id = next++;
      waiting.set(id, done);
      child.stdin.write(JSON.stringify({ jsonrpc: "2.0", id, method, params }) + "\n");
    });
  const call = async (name, args) => (await request("tools/call", { name, arguments: args })).result;
  return { request, call };
};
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
const narrow = async (page, name, seen) => {
  if (!shots) return;
  await page.setViewportSize({ width: 390, height: 844 });
  await page.waitForTimeout(400);
  await seen?.scrollIntoViewIfNeeded().catch(() => {});
  await shoot(page, `${name}-390`);
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.waitForTimeout(400);
};
const filesUnder = (folder) =>
  readdirSync(folder, { withFileTypes: true }).flatMap((entry) => {
    const path = join(folder, entry.name);
    if (entry.isDirectory()) return entry.name === ".git" ? [] : filesUnder(path);
    return entry.isFile() && statSync(path).size < 50_000_000 ? [path] : [];
  });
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
  const sheet = (on) => on.locator(".hs-sheet-blocks[role=dialog]");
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
  check("Gleb starts a chat and its agent answers", await inThread(owner, opened, 60000));
  await say(owner, `${secretWords} ${githubToken}`);
  check("Gleb pastes a token in the chat and its agent answers", await inThread(owner, noted, 60000));

  await owner.locator(".hs-appbar [data-share]").click();
  await owner.locator(".hs-tabs [role=tab]", { hasText: "Agents" }).click();
  check("Share → Agents offers the room's agent only, picked", await settled(owner, () => document.querySelector('[role=radio][data-pick="The room’s agent only"]')?.getAttribute("aria-checked") === "true"));
  await owner.locator('[role=radio][data-pick="People may bring their own"]').click();
  check("Gleb lets people bring their own; the rules for brought agents show", await settled(owner, () => (document.querySelector(".hs-sheet-blocks")?.textContent ?? "").includes("Rules for brought agents")));
  check("running code asks Gleb by default", await settled(owner, () => [...document.querySelectorAll('[aria-label="Who answers"] [role=radio]')].some((option) => option.textContent === "Asks me" && option.getAttribute("aria-checked") === "true")));
  await owner.locator('[aria-label="Who answers"] [role=radio]', { hasText: "Asks its owner" }).click();
  check("Gleb lets running code ask its owner", await settled(owner, () => [...document.querySelectorAll('[aria-label="Who answers"] [role=radio]')].some((option) => option.textContent === "Asks its owner" && option.getAttribute("aria-checked") === "true")));
  await shoot(owner, "e2e-brought-agents-1440");
  await narrow(owner, "e2e-brought-agents");
  await owner.locator(".hs-tabs [role=tab]", { hasText: "People" }).click();
  await owner.locator(".hs-sheet-blocks .hs-entry-input").fill("Asya");
  await sheet(owner).locator('[role=radio]', { hasText: "Run and approve" }).click();
  const secretsLine = sheet(owner).locator(".hs-flagged");
  const checkWords = "3 secrets in this chat: a GitHub token in “the deploy token is [redacted]”, the file .env and 1 more. Asya sees [redacted].";
  check("before Create link, the secrets check says what the invite would reach, in plain words", await settled(owner, (words) => (document.querySelector(".hs-sheet-blocks[role=dialog] .hs-flagged")?.innerText ?? "").includes(words), checkWords), await secretsLine.innerText().catch(() => ""));
  await shoot(owner, "e2e-brought-secrets-1440");
  await narrow(owner, "e2e-brought-secrets", secretsLine);
  await secretsLine.locator('[data-press="Show"]').click();
  check("Show lists each secret, the key file too", await settled(owner, () => (document.querySelector(".hs-sheet-blocks")?.textContent ?? "").includes("the file deploy/id_ed25519")), await sheet(owner).innerText().catch(() => ""));
  await shoot(owner, "e2e-brought-secrets-shown-1440");
  await narrow(owner, "e2e-brought-secrets-shown", secretsLine);
  await sheet(owner).locator('[data-press="Create link"]').click();
  check("Gleb invites Asya to this chat", await allowIfAsked(async () => (await owner.locator(".hs-link-text").count()) > 0));
  check("the link keeps the secrets check under it", (await secretsLine.innerText().catch(() => "")).includes("Asya sees [redacted]."));
  await shoot(owner, "e2e-brought-secrets-link-1440");
  await narrow(owner, "e2e-brought-secrets-link", secretsLine);
  const link = (await owner.locator(".hs-link-text").inputValue()).replace(tailnet, url.origin);
  await owner.locator(".hs-sheet-blocks .hs-sheet-close").first().click().catch(() => owner.keyboard.press("Escape"));

  const heard = [];
  const bring = () => {
    bringing = spawn(core, ["bring", link, "--project", asyaHome, "--name", "Asya", "--email", "asya@example.invalid"], { env: asyaEnv, stdio: ["pipe", "pipe", "pipe"] });
    bringing.stdout.on("data", (chunk) => heard.push(...chunk.toString().split("\n").filter(Boolean)));
    bringing.stderr.on("data", (chunk) => heard.push(...chunk.toString().split("\n").filter(Boolean)));
  };
  bring();
  const told = async (words, timeout = 30000) => {
    for (let waited = 0; waited < timeout; waited += 200) {
      if (heard.some((line) => line.includes(words))) return true;
      await new Promise((later) => setTimeout(later, 200));
    }
    return false;
  };
  check("Asya's own TeaIDE links to the room over its invite", await told("Linked to"), heard.join("\n"));

  const asya = await page("asya");
  const asyaSaw = [];
  asya.on("websocket", (socket) => socket.on("framereceived", (frame) => asyaSaw.push(String(frame.payload))));
  await asya.goto(`${link}&workspace=home`);
  await asya.locator("#guest-join").click({ timeout: 60000 });
  check("Asya lands in the chat", await inThread(asya, opened));
  check("Asya reads [redacted] where Gleb pasted the token; Gleb reads the token", await inThread(asya, `${secretWords} [redacted]`) && !(await asya.content()).includes(githubToken) && (await inThread(owner, githubToken)), await asya.locator(".ch-thread").innerText().catch(() => ""));
  await asya.waitForTimeout(1500);
  const refusedBanners = await asya.locator(".hs-banner").allInnerTexts();
  check("her page asked nothing outside the chat on opening", !refusedBanners.some((text) => text.includes("outside this chat") || text.includes("stays with")), refusedBanners.join("\n"));
  await asya.locator('[aria-label="Bring your agent"]').first().click();
  check("on her ChatGPT plan, her offer says it answers only her", await settled(asya, () => (document.querySelector(".hs-sheet-blocks")?.textContent ?? "").includes("Codex · your ChatGPT plan · answers only you")), await sheet(asya).innerText().catch(() => ""));
  await shoot(asya, "e2e-brought-plan-1440");
  await narrow(asya, "e2e-brought-plan");
  await sheet(asya).locator('[data-press="Bring on these terms"]').click();
  check("her terminal says her plan takes no requests from others, though her terms said Ask me", await told("Your ChatGPT plan answers only you, so your agent takes no requests from others here. To let others ask it, sign Codex in with an API key"), heard.join("\n"));
  check("her Codex on her plan joins the room", await told("Your agent works in"), heard.join("\n"));
  await asya.keyboard.press("Escape").catch(() => {});
  await asya.locator(".hs-sheet-blocks .hs-sheet-close").first().click().catch(() => {});
  await say(owner, "@Codex is the plan answering me");
  const planWords = "This model runs on Asya’s ChatGPT plan, which answers only Asya.";
  check("Gleb's request to her plan is refused in plain words in the room", await inThread(owner, planWords, 30000), await owner.locator(".ch-thread").innerText().catch(() => ""));
  check("and it never reached her: no card on her page, her Codex heard nothing", (await asya.locator(".hs-banner", { hasText: "is the plan answering me" }).count()) === 0 && !existsSync(scenarioFile + ".heard.jsonl"), heard.join("\n"));
  await shoot(owner, "e2e-brought-plan-refused-1440");
  await narrow(owner, "e2e-brought-plan-refused");
  await asya.locator('[aria-label="Bring your agent"]').first().click();
  await sheet(asya).locator('[data-press="Take back"]').click();
  check("she takes her plan's agent back", await told("Your agent left the room."), heard.join("\n"));
  await asya.keyboard.press("Escape").catch(() => {});
  await asya.locator(".hs-sheet-blocks .hs-sheet-close").first().click().catch(() => {});
  bringing.kill();
  await new Promise((later) => setTimeout(later, 500));
  writeFileSync(join(codexHome, "auth.json"), JSON.stringify({ auth_mode: "apikey", OPENAI_API_KEY: credential }));
  heard.length = 0;
  bring();
  check("signed in with an API key, her TeaIDE links again", await told("Linked to"), heard.join("\n"));
  await asya.locator('[aria-label="Bring your agent"]').first().click();
  check("her + opens Your agent with Codex from her device", await settled(asya, () => {
    const text = document.querySelector(".hs-sheet-blocks")?.textContent ?? "";
    return text.includes("Your agent") && text.includes("On this device") && text.includes("Codex") && text.includes("chosen");
  }), await sheet(asya).innerText().catch(() => ""));
  check("her offer names her login's kind, never the token, and her skills", await settled(asya, () => {
    const text = document.querySelector(".hs-sheet-blocks")?.textContent ?? "";
    return text.includes("Codex · your API key") && text.includes("Skills: sql-review · AGENTS.md · memory stays here");
  }), await sheet(asya).innerText().catch(() => ""));
  check("When it joins offers a summary, the whole chat or from now on, a summary chosen", await settled(asya, () => {
    const options = [...document.querySelectorAll('[aria-label="When it joins"] [role=radio]')];
    return options.map((option) => option.textContent).join("|") === "A summary|The whole chat|From now on" && options[0].getAttribute("aria-checked") === "true";
  }), await sheet(asya).innerText().catch(() => ""));
  check("it shows Gleb's rules and her own", await settled(asya, () => {
    const text = document.querySelector(".hs-sheet-blocks")?.textContent ?? "";
    return text.includes("rules for this room") && text.includes("asks") && text.includes("Your rules for your agent") && text.includes("Spend on your account");
  }));
  await shoot(asya, "e2e-brought-bring-1440");
  await narrow(asya, "e2e-brought-bring");
  await sheet(asya).locator('[data-press="Bring on these terms"]').click();
  check("her Codex joins the room as Codex · Asya’s lane", await settled(owner, () => [...document.querySelectorAll('.ch-who[data-who="Codex"], [data-viewing] .ch-lane')].length > 0 || (document.querySelector(".ch-thread")?.textContent ?? "").includes("Codex"), null, 30000) && (await told("Your agent works in")), heard.join("\n"));

  await asya.keyboard.press("Escape").catch(() => {});
  await asya.locator(".hs-sheet-blocks .hs-sheet-close").first().click().catch(() => {});
  await say(asya, "@Codex " + testsWords);
  check("her Codex answers from her device", await inThread(owner, added, 60000), heard.join("\n"));
  const prompts = () => readFileSync(scenarioFile + ".heard.jsonl", "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)).filter((entry) => entry.prompt);
  const first = prompts().find((entry) => entry.ask === testsWords)?.prompt ?? "";
  check("her Codex reads her project's AGENTS.md", first.includes("Keep tests small. (Asya's AGENTS.md)"), first.slice(0, 400));
  check("its first turn reads a short summary of the chat before it", first.includes("The room before your first turn, in short:") && first.includes(opening) && first.includes(opened) && first.includes("room__read") && !first.includes("Asya: @Codex " + testsWords), first);
  const relayed = heard.filter((line) => line.startsWith("relayed "));
  check("its MCP calls went up the link and were answered", relayed.some((line) => line.includes("tools/call")), relayed.join("\n"));
  const lanes = git("for-each-ref", "--format=%(refname:short)", "refs/heads/teaide/lane");
  const lane = lanes.split("\n").find((name) => name.includes("asya-codex")) ?? "";
  check("her lane has its own branch", lane !== "", lanes);
  const checkpointed = async () => {
    for (let waited = 0; waited < 30000; waited += 300) {
      const found = lane ? git("log", "-1", "--grep=TeaIDE-Agent: Codex", "--format=%an <%ae>|%cn <%ce>%n%B", lane) : "";
      if (found) return found;
      await new Promise((later) => setTimeout(later, 300));
    }
    return "";
  };
  const log = await checkpointed();
  const written = lane ? execFileSync("git", ["-C", repo, "show", `${lane}:test/cte.sql`], { encoding: "utf8" }) : "";
  check("the write landed in her lane through the relay", written.includes("UNION SELECT 2"), written);
  check("the checkpoint's author and committer are Asya", log.startsWith("Asya <asya@example.invalid>|Asya <asya@example.invalid>"), log);
  check("it carries TeaIDE-Host, Assisted-by, TeaIDE-Agent and TeaIDE-For", ["TeaIDE-Host: ", "Assisted-by: Codex/gpt-6-luna", "TeaIDE-Agent: Codex", "TeaIDE-For: "].every((trailer) => log.includes(trailer)), log);
  const main = git("show", "main:test/cte.sql");
  check("Gleb's main is untouched", main === "-- CTE cases\n", main);

  const glebWords = "is the arity of the UNION branches checked";
  await say(owner, "@Codex " + glebWords);
  const request = asya.locator(".hs-banner", { hasText: `${host} asks your Codex: ${glebWords}` });
  check("Gleb's request to her Codex comes to her page as a card", await request.waitFor({ timeout: 60000 }).then(() => true, () => false), await asya.locator(".hs-banner").innerText().catch(() => ""));
  await shoot(asya, "e2e-brought-request-1440");
  await request.getByRole("button", { name: "Decline", exact: true }).click().catch(() => {});
  check("her Decline on her page settles it: the card goes", await request.waitFor({ state: "detached", timeout: 30000 }).then(() => true, () => false));
  await owner.waitForTimeout(1500);

  await say(asya, "@Codex " + runWords);
  const banner = asya.locator(".hs-banner", { hasText: "Your Codex wants to run grep -c UNION test/cte.sql in its lane" });
  check("running the tests asks Asya on her page: Your Codex wants to run it in its lane", await banner.waitFor({ timeout: 60000 }).then(() => true, () => false), await asya.locator(".hs-banner").innerText().catch(() => ""));
  check("Gleb's page shows no card for it", (await owner.locator(".hs-banner", { hasText: "grep -c UNION" }).count()) === 0);
  await shoot(asya, "e2e-brought-consent-1440");
  await narrow(asya, "e2e-brought-consent");
  await banner.getByRole("button", { name: "Allow once" }).click().catch(() => {});
  check("once Asya allows it on her page, the run's turn ends", await inThread(owner, ran, 60000), heard.join("\n"));
  const later = prompts().find((entry) => entry.ask === runWords)?.prompt ?? "";
  check("a later turn reads what was said since its last turn, and not before", later.includes("Said in the room since your last turn:") && later.includes(glebWords) && !later.includes(opened), later);
  const runs = readFileSync(scenarioFile + ".heard.jsonl", "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)).find((entry) => entry.ask === runWords);
  check("the command ran in her lane and its output went back to her Codex", JSON.stringify(runs?.results ?? []).includes("1") && !(runs?.results?.[0]?.isError ?? true), JSON.stringify(runs));
  const codexHeard = readFileSync(scenarioFile + ".heard.jsonl", "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line));
  check("Codex runs TeaIDE's tools without its own approval gate", codexHeard.some((entry) => entry.ask) && !JSON.stringify(codexHeard).includes("requires approval"), JSON.stringify(codexHeard));
  check("her own MCP servers start disabled: only TeaIDE's tools run", codexHeard.filter((entry) => entry.thread).every((entry) => entry.thread.config?.mcp_servers?.["her-notes"]?.enabled === false && entry.thread.config?.mcp_servers?.teaide), JSON.stringify(codexHeard.filter((entry) => entry.thread).map((entry) => entry.thread.config?.mcp_servers)));
  const ownTools = ["exec_command", "write_stdin", "view_image", "web_search"];
  check("Codex is offered no shell, image or web tool of its own, in a read-only sandbox", codexHeard.every((entry) => !(entry.offered ?? entry.thread?.offered ?? []).some((tool) => ownTools.includes(tool))) && codexHeard.filter((entry) => entry.thread).every((entry) => entry.thread.sandbox === "read-only"), JSON.stringify(codexHeard.map((entry) => entry.offered ?? entry.thread?.offered)));

  await say(asya, "@Codex show me the env");
  const envBanner = asya.locator(".hs-banner", { hasText: "Your Codex wants to run cat .env deploy/id_ed25519 in its lane" });
  check("cat .env through lane.run asks Asya like any command", await envBanner.waitFor({ timeout: 60000 }).then(() => true, () => false), await asya.locator(".hs-banner").innerText().catch(() => ""));
  await envBanner.getByRole("button", { name: "Allow once" }).click().catch(() => {});
  check("her Codex's turn ends", await inThread(owner, "Read what I could.", 60000), heard.join("\n"));
  const envTurn = readFileSync(scenarioFile + ".heard.jsonl", "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)).find((entry) => entry.ask === "show me the env");
  const [readEnv, catEnv] = envTurn?.results ?? [];
  check("her Codex cannot read .env: a plain refusal", JSON.stringify(readEnv ?? {}).includes("holds secrets") && !JSON.stringify(readEnv ?? {}).includes(dbUrl), JSON.stringify(readEnv));
  const catText = JSON.stringify(catEnv ?? {});
  check("cat .env and the key through lane.run: .env stays out of her lane's sandbox, the key comes back [redacted]", catText.includes("[redacted]") && ![dbUrl, stripeKey, keyBody, githubToken].some((secret) => catText.includes(secret)), catText);
  check("nothing her Codex heard holds a secret", ![dbUrl, stripeKey, keyBody, githubToken].some((secret) => readFileSync(scenarioFile + ".heard.jsonl", "utf8").includes(secret)));
  check("no frame that reached Asya's page held a secret", asyaSaw.length > 0 && ![dbUrl, stripeKey, keyBody, githubToken].some((secret) => asyaSaw.some((text) => text.includes(secret))), asyaSaw.filter((text) => [dbUrl, stripeKey, keyBody, githubToken].some((secret) => text.includes(secret))).join("\n").slice(0, 400));
  const outside = mcp(["--project", repo], gleb);
  const initialized = await outside.request("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "replay", version: "0" } });
  const tools = (await outside.request("tools/list", {})).result?.tools.map((tool) => tool.name) ?? [];
  check(
    "teaide mcp answers as Gleb with the generated tools, listen and the hub's",
    initialized.result?.serverInfo?.name === "teaide" && ["chat__say", "people__invite", "brought__bring", "listen", "room__read", "apps__new_app", "apps__write", "apps__check"].every((name) => tools.includes(name)),
    tools.join(" "),
  );
  console.log(`mcp  ${tools.length} tools for the owner`);
  const mcpCard = owner.locator(".hs-banner", { hasText: "replay over MCP:" });
  const overflows = (on) =>
    on.evaluate((card) => {
      if (card.getClientRects().length === 0) return ["the card is not shown"];
      const edge = card.getBoundingClientRect();
      const outside = edge.left < -1 || edge.right > window.innerWidth + 1;
      return [card, ...card.querySelectorAll("*")]
        .filter((node) => node.getClientRects().length > 0)
        .filter((node) => {
          const box = node.getBoundingClientRect();
          return outside || box.left < edge.left - 1 || box.right > edge.right + 1 || (node.matches("p, summary") && node.scrollWidth > node.clientWidth + 1);
        })
        .map((node) => node.className || node.tagName);
    });
  const allowed = async (name, args, look) => {
    let answered = false;
    let looked = false;
    const answer = outside.call(name, args).then((result) => ((answered = true), result));
    for (let tries = 0; tries < 150 && !answered; tries++) {
      if (await mcpCard.count()) {
        if (!looked) await look?.();
        looked = true;
        await mcpCard.locator("button.hs-primary").click({ timeout: 3000 }).catch(() => {});
        await owner.waitForTimeout(300);
        continue;
      }
      await owner.evaluate((mark) => [...document.querySelectorAll(".hs-banner")].find((band) => !band.textContent.includes(mark))?.querySelector(".hs-aside")?.click(), "replay over MCP:");
      await owner.waitForTimeout(200);
    }
    return Promise.race([answer, new Promise((done) => setTimeout(() => done({ unanswered: name }), 60000))]);
  };
  const made = await allowed("apps__new_app", { name: "ask-asyas-agent", kind: "view" }, async () => {
    const words = await mcpCard.locator(".hs-held-text").innerText();
    check("the MCP call's card is on Gleb's page in plain words, from the tool's about line and its arguments", words.startsWith("replay over MCP: Makes a new app in your widgets folder") && words.includes("name ask-asyas-agent") && !/[{}]/.test(words), words);
    check("its arguments wait behind Details", (await mcpCard.locator(".hs-held-details summary").innerText()) === "Details" && !(await mcpCard.locator(".hs-held-details p").first().isVisible()));
    await mcpCard.locator(".hs-held-details summary").click();
    check("Details shows them as lines, not JSON", (await mcpCard.locator(".hs-held-details").innerText()).includes("name: ask-asyas-agent"));
    check("nothing on the card overflows at 1440", (await overflows(mcpCard)).length === 0, (await overflows(mcpCard)).join(", "));
    await shoot(owner, "e2e-brought-mcp-consent-1440");
    await owner.setViewportSize({ width: 390, height: 844 });
    await owner.waitForTimeout(400);
    await owner.locator(".hs-island-line").click();
    const held = owner.locator(".hs-island-held", { hasText: "replay over MCP:" });
    const onPhone = await held.waitFor({ timeout: 10000 }).then(() => true, () => false);
    if (onPhone) await held.locator(".hs-held-details summary").click();
    check("on the phone the island holds the same card, its Details too", onPhone && (await held.locator(".hs-held-details").innerText()).includes("name: ask-asyas-agent"));
    check("nothing on the card overflows at 390", onPhone && (await overflows(held)).length === 0, onPhone ? (await overflows(held)).join(", ") : "no card");
    await shoot(owner, "e2e-brought-mcp-consent-390");
    await owner.locator(".hs-island-line").click().catch(() => {});
    await owner.setViewportSize({ width: 1440, height: 900 });
    await owner.waitForTimeout(400);
  });
  check("through MCP the agent makes an app; it asks Gleb on his page and his Allow lets it through", made?.isError === false, JSON.stringify(made));
  const appJson = {
    name: "ask-asyas-agent",
    title: "Ask Asya’s agent",
    version: "0.1.0",
    author: made?.structuredContent?.app?.author ?? "",
    kinds: ["view"],
    rights: { modules: { listen: "reads", room: "reads", brought: "acts" }, calls: [], files: "none", commands: "none", network: "none" },
    chat: { listens: ["chat.active", "turn.finished"], reads: "words", appears: ["inline"] },
    entries: ["AskAsyasAgent"],
  };
  const source = (body) => ["module AskAsyasAgent exposing (main)", "", "import Brought", "import Chat", "import Live", "import Room", "import Widget exposing (Widget)", "", ...body].join("\n");
  const broken = source(["main = Live.program { init = ( 0, Cmd.none ), update = \\_ m -> ( m, Cmd.none ), view = \\_ -> Widget.text asked, subscriptions = \\_ -> Sub.none }"]);
  const working = source([
    "type alias Model =",
    "    { chat : Maybe String, said : Int, state : String }",
    "",
    "",
    "type Msg",
    "    = GotActivity Chat.Activity",
    "    | GotRoom (List Room.Happened)",
    "    | Ask",
    "    | Asked (Result Brought.Problem ())",
    "",
    "",
    "main : Live.Program Model Msg (Widget Msg)",
    "main =",
    "    Live.program",
    "        { init = ( { chat = Nothing, said = 0, state = \"Asks Asya’s Codex what is new in this room.\" }, Cmd.none )",
    "        , update = update",
    "        , view = view",
    "        , subscriptions = \\_ -> Sub.batch [ Chat.listen GotActivity, Room.listen GotRoom ]",
    "        }",
    "",
    "",
    "update : Msg -> Model -> ( Model, Cmd Msg )",
    "update msg model =",
    "    case msg of",
    "        GotActivity activity ->",
    "            ( { model | chat = Maybe.withDefault model.chat (Maybe.map Just activity.chat) }, Cmd.none )",
    "",
    "        GotRoom happened ->",
    "            ( { model | said = model.said + List.length (List.filter (\\event -> event.kind == \"room.said\") happened) }, Cmd.none )",
    "",
    "        Ask ->",
    "            case model.chat of",
    "                Just key ->",
    "                    ( { model | state = \"Asking…\" }, Live.attempt Asked (Brought.ask (String.dropLeft 7 key) \"Codex\" \"a widget asks: anything new in the room?\") )",
    "",
    "                Nothing ->",
    "                    ( { model | state = \"Open a chat first.\" }, Cmd.none )",
    "",
    "        Asked (Ok ()) ->",
    "            ( { model | state = \"Asked.\" }, Cmd.none )",
    "",
    "        Asked (Err _) ->",
    "            ( { model | state = \"Not asked.\" }, Cmd.none )",
    "",
    "",
    "view : Model -> Widget Msg",
    "view model =",
    "    Chat.appear Chat.Inline (Widget.card \"Ask Asya’s agent\" (Widget.text model.state) [ Widget.button \"Ask Asya’s agent\" Ask ])",
  ]);
  await allowed("apps__write", { app: "ask-asyas-agent", file: "app.json", text: JSON.stringify(appJson, null, 2) });
  await allowed("apps__write", { app: "ask-asyas-agent", file: "AskAsyasAgent.elm", text: broken });
  const failing = await outside.call("apps__check", { app: "ask-asyas-agent" });
  check("apps__check gives the compiler's report as data", failing?.structuredContent?.state === "broken" && failing.structuredContent.failure?.code === "compile_failed" && /asked/.test(failing.structuredContent.failure?.report ?? ""), JSON.stringify(failing?.structuredContent));
  await allowed("apps__write", { app: "ask-asyas-agent", file: "AskAsyasAgent.elm", text: working });
  const fixed = await outside.call("apps__check", { app: "ask-asyas-agent" });
  check("after the fix apps__check says it runs", fixed?.structuredContent?.state === "running", JSON.stringify(fixed?.structuredContent));
  const asks = owner.locator(".ch-asks", { hasText: "Ask Asya’s agent" });
  await asks.getByRole("button", { name: "Allow access", exact: true }).click({ timeout: 30000 }).catch(() => {});
  const card = (on) => on.locator(".ch-appeared[data-appeared=AskAsyasAgent]");
  check("Gleb allows it into his chats and its card appears in the thread", await card(owner).waitFor({ timeout: 60000 }).then(() => true, () => false));
  await card(owner).getByRole("button", { name: "Ask Asya’s agent" }).click();
  const widgetAsk = owner.locator(".w-callout, .hs-banner", { hasText: "asks: ask Asya’s Codex" });
  let seenAsk = false;
  const pressed = async () => {
    for (let tries = 0; tries < 60; tries++) {
      if (await inThread(owner, "Nothing new, heard through the widget.", 500)) return true;
      if (!seenAsk && (await widgetAsk.count())) {
        seenAsk = true;
        const words = await widgetAsk.first().innerText();
        check("the widget's call asks Gleb in plain words: ask Asya’s Codex and what it says, the arguments behind Details", words.includes("ask Asya’s Codex: “a widget asks: anything new in the room?”") && words.includes("Details") && !/[{}]/.test(words), words);
        check("nothing on the widget's card overflows at 1440", (await overflows(widgetAsk.first())).length === 0, (await overflows(widgetAsk.first())).join(", "));
        await shoot(owner, "e2e-brought-widget-consent-1440");
        await narrow(owner, "e2e-brought-widget-consent", widgetAsk.first());
      }
      const allow = card(owner).getByRole("button", { name: "Allow", exact: true });
      if (await allow.count()) await allow.first().click().catch(() => {});
      const asked = asya.locator(".hs-banner", { hasText: `${host} asks your Codex: a widget asks` });
      if (await asked.count()) await asked.getByRole("button", { name: "Accept", exact: true }).click().catch(() => {});
    }
    return false;
  };
  check("pressing it asks Gleb on its card and says it to her Codex as Gleb; once Asya accepts, her Codex answers", await pressed());
  await card(owner).scrollIntoViewIfNeeded().catch(() => {});
  await shoot(owner, "e2e-brought-mcp-widget-1440");
  await narrow(owner, "e2e-brought-mcp-widget", card(owner));
  check("Asya reads the widget's question and her Codex's answer in her chat", (await inThread(asya, "a widget asks: anything new in the room?")) && (await inThread(asya, "Nothing new, heard through the widget.")));
  const room = (await outside.call("listen", { after: 0, wait: 0 }))?.structuredContent;
  const conversation = room?.events?.find((event) => event.kind === "room.opened")?.payload?.conversation;
  const ofRoom = (await outside.call("listen", { after: 0, conversation, wait: 0 }))?.structuredContent?.events ?? [];
  check(
    "the outside client reads the room with listen: the widget's question and the answer",
    !!conversation && ofRoom.length > 0 && ofRoom.every((event) => JSON.stringify(event.payload).includes(conversation)) && JSON.stringify(ofRoom).includes("a widget asks") && JSON.stringify(ofRoom).includes("heard through the widget"),
    JSON.stringify(ofRoom).slice(0, 400),
  );
  const outsideWords = "an outside agent says hello";
  const said = await outside.call("chat__say", { text: outsideWords, session: ["thread", { conversation }] });
  check("it says something in the chat as Gleb", said?.isError === false && (await inThread(owner, outsideWords)) && (await inThread(asya, outsideWords)), JSON.stringify(said));
  const replied = (answer, kind) => answer?.structuredContent?.replies?.find((reply) => reply.kind === kind)?.payload;
  const people = JSON.stringify(replied(await outside.call("presence__read", {}), "presence.listed") ?? {});
  check("the outside client reads who is here: Asya, in the room", people.includes("Asya") && people.includes(conversation), people.slice(0, 400));
  const slow = await outside.call("chat__say", { text: slowWords });
  const busy = replied(slow, "chat.opened")?.session;
  for (const words of ["queued first", "queued second"]) await outside.call("chat__say", { text: words, session: busy, delivery: "after_turn" });
  const queue = (answer) => replied(answer, "queue.listed")?.queued ?? [];
  const texts = (answer) => queue(answer).map((item) => item.text);
  const listed = await outside.call("queue__list", { session: busy });
  check("while its agent works, two messages queue in another chat", JSON.stringify(texts(listed)) === JSON.stringify(["queued first", "queued second"]), JSON.stringify(listed));
  const second = queue(listed).find((item) => item.text === "queued second")?.number;
  const raised = await outside.call("queue__raise", { session: busy, number: second });
  check("the outside client reorders the queue: the second moves up", JSON.stringify(texts(raised)) === JSON.stringify(["queued second", "queued first"]), JSON.stringify(raised));
  for (const item of queue(raised)) await outside.call("queue__remove", { session: busy, number: item.number });
  check("and empties it", texts(await outside.call("queue__list", { session: busy })).length === 0);
  const guest = mcp(["--url", link], asyaEnv);
  await guest.request("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "stub", version: "0" } });
  const guestTools = (await guest.request("tools/list", {})).result?.tools.map((tool) => tool.name) ?? [];
  check("a client on Asya's invite token gets her tools, not Gleb's files", guestTools.includes("chat__say") && guestTools.includes("listen") && !guestTools.includes("workspace__read_file"), guestTools.join(" "));
  const elsewhere = await guest.call("chat__say", { text: "outside her chat", session: ["thread", { conversation: "c-not-hers" }] });
  check("it is refused outside her chat", elsewhere?.isError === true && elsewhere.structuredContent?.problem?.[0] === "outside_chat", JSON.stringify(elsewhere));
  const guestHeard = JSON.stringify((await guest.call("listen", { after: 0, wait: 0 }))?.structuredContent ?? {});
  check("her listen reads [redacted] where Gleb pasted the token", guestHeard.includes(secretWords) && guestHeard.includes("[redacted]") && !guestHeard.includes(githubToken), guestHeard.slice(0, 300));

  await asya.locator('[aria-label="Bring your agent"]').first().click();
  check("Your agent now shows it here with Pause and Take back", await settled(asya, () => {
    const text = document.querySelector(".hs-sheet-blocks")?.textContent ?? "";
    return text.includes("Codex · Asya (you)") && text.includes("Pause") && text.includes("Take back");
  }), await sheet(asya).innerText().catch(() => ""));
  await shoot(asya, "e2e-brought-here-1440");
  await sheet(asya).locator('[data-press="Pause"]').click();
  check("Pause reaches her device", await told("Your agent is paused."), heard.join("\n"));
  await asya.locator(".hs-sheet-blocks .hs-sheet-close").first().click().catch(() => asya.keyboard.press("Escape"));
  await say(asya, "@Codex anything else");
  await owner.waitForTimeout(3000);
  check("a paused agent takes no turn", !(await inThread(owner, "Nothing else.", 2000)));

  const leaked = filesUnder(join(scratch, "gleb")).filter((file) => {
    try {
      const bytes = readFileSync(file);
      return bytes.includes(credential) || bytes.includes(planLogin);
    } catch {
      return false;
    }
  });
  check("neither her API key nor her plan's token is anywhere on Gleb's side", leaked.length === 0, leaked.join("\n"));
  const millis = heard.filter((line) => line.startsWith("relayed ")).map((line) => Number(/in ([0-9.]+) ms/.exec(line)?.[1])).filter((value) => !Number.isNaN(value));
  if (millis.length) {
    const sorted = [...millis].sort((a, b) => a - b);
    console.log(`relay  ${millis.length} MCP messages, median ${sorted[Math.floor(sorted.length / 2)].toFixed(1)} ms, max ${sorted[sorted.length - 1].toFixed(1)} ms`);
  }
  check("no page errors", errors.length === 0, errors.join("\n"));
} catch (error) {
  check("the run completes", false, error.stack ?? String(error));
} finally {
  bringing?.kill();
  for (const client of clients) client.kill();
  await browser?.close();
  try {
    invoke(["close", repo]);
  } catch {}
  try {
    invoke(["daemon", "stop"]);
  } catch {}
}
console.log(failed ? `brought: ${failed} failed` : "brought: all passed");
process.exit(failed ? 1 : 0);
