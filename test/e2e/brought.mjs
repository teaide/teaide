// Brought agents (board L: agents, agents-bring): Asya brings her own Codex into Gleb's room. Two scratch homes, one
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
// token; her Codex cannot read .env (a plain refusal), and cat through lane.run brings the key back redacted. Replay and
// fakes only.
// Usage: node brought.mjs [build dir] [screenshots dir].
import { execFileSync, spawn } from "node:child_process";
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, statSync, writeFileSync } from "node:fs";
import { tmpdir, userInfo } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";
import { writeCodex } from "./fake-models.mjs";

const build = resolve(process.argv[2] ?? "../../_build/default");
const shots = process.argv[3];
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-brought-")));
const core = join(build, "core/bin/main.exe");
const home = (who) => ({
  ...process.env,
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
  console.log("FAIL  the run took more than five minutes");
  process.exit(1);
}, 300000).unref();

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
writeFileSync(claudeScript, JSON.stringify({ agent: { name: "Claude", brand: "claude", model: "Claude Sonnet 5.5" }, questions: [{ question: secretWords, turns: Array.from({ length: 6 }, () => ({ reply: noted })) }, { question: opening.toLowerCase(), turns: Array.from({ length: 6 }, () => ({ reply: opened })) }], goals: [] }));
writeFileSync(join(repo, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: claudeScript }));

const asyaHome = join(scratch, "asya", "teaide");
const codexHome = join(scratch, "asya", "codex-home");
const bin = join(scratch, "asya", "bin");
for (const folder of [join(asyaHome, ".teaide"), codexHome, bin]) mkdirSync(folder, { recursive: true });
const credential = "sk-asya-fake-login-7f3c9a1e5b2d";
writeFileSync(join(codexHome, "auth.json"), JSON.stringify({ auth_mode: "chatgpt", OPENAI_API_KEY: null, tokens: { access_token: credential, account_id: "asya-account" } }));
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
  ],
  plans: [],
}));
writeCodex(bin, scenarioFile);
const asyaEnv = { ...home("asya"), CODEX_HOME: codexHome, PATH: bin + ":" + process.env.PATH, OPENAI_API_KEY: "" };

let browser;
let bringing;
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
  check("before Create link, the secrets check says what the invite would reach, in plain words", await secretsLine.waitFor({ timeout: 30000 }).then(async () => (await secretsLine.innerText()).includes(checkWords), () => false), await secretsLine.innerText().catch(() => ""));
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
  const link = await owner.locator(".hs-link-text").inputValue();
  await owner.locator(".hs-sheet-blocks .hs-sheet-close").first().click().catch(() => owner.keyboard.press("Escape"));

  const heard = [];
  bringing = spawn(core, ["bring", link, "--project", asyaHome, "--name", "Asya", "--email", "asya@example.invalid"], { env: asyaEnv, stdio: ["pipe", "pipe", "pipe"] });
  bringing.stdout.on("data", (chunk) => heard.push(...chunk.toString().split("\n").filter(Boolean)));
  bringing.stderr.on("data", (chunk) => heard.push(...chunk.toString().split("\n").filter(Boolean)));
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
  check("her + opens Your agent with Codex from her device", await settled(asya, () => {
    const text = document.querySelector(".hs-sheet-blocks")?.textContent ?? "";
    return text.includes("Your agent") && text.includes("On this device") && text.includes("Codex") && text.includes("chosen");
  }), await sheet(asya).innerText().catch(() => ""));
  check("her offer names her login's kind, never the token, and her skills", await settled(asya, () => {
    const text = document.querySelector(".hs-sheet-blocks")?.textContent ?? "";
    return text.includes("Codex · your ChatGPT login") && text.includes("Skills: sql-review · AGENTS.md · memory stays here");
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
      return readFileSync(file).includes(credential);
    } catch {
      return false;
    }
  });
  check("her login's token is nowhere on Gleb's side", leaked.length === 0, leaked.join("\n"));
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
  await browser?.close();
  try {
    invoke(["close", repo]);
  } catch {}
}
console.log(failed ? `brought: ${failed} failed` : "brought: all passed");
process.exit(failed ? 1 : 0);
