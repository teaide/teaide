// A company in the cloud (docs/cloud.md, "Companies"; board People.dc.html, the company-* and share-company states). On
// loopback: fake GitHub and a fake DNS resolver (fake-providers.mjs), a cloud server, and a Mac's core. The owner signs in,
// sets Acme up from Your devices, sees the record its domain must show, puts it up, and is its admin. Share then makes a
// link for Acme unless Anyone with the link is picked; once the rule says Only Acme, Share offers no choice and the link
// already open to anyone ends. Asya opens the company's link in a browser: she is asked for her work account, refused as
// anyone outside, and let in once the company's own Google vouches for her. No live models. Screenshots of each state when a folder is given.
// Usage: node company.mjs [build dir] [screenshots dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createServer } from "node:http";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync, existsSync, statSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname, extname, normalize } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { fakeProviders } from "./fake-providers.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
setTimeout(() => {
  console.log("FAIL  the run took more than three minutes");
  process.exit(1);
}, 180000).unref();

const scratch = mkdtempSync(join(tmpdir(), "teaide-company-"));
const fakes = await fakeProviders(scratch);
writeFileSync(fakes.go, "");
const port = 20000 + Math.floor(Math.random() * 20000);
const cloud = `http://127.0.0.1:${port}`;

const app = createServer((request, response) => {
  const url = new URL(request.url, "http://127.0.0.1");
  const path = normalize(join(packaged, url.pathname === "/" ? "index.html" : url.pathname));
  if (!path.startsWith(packaged) || !existsSync(path) || statSync(path).isDirectory()) {
    response.writeHead(404);
    return response.end();
  }
  const types = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".css": "text/css", ".json": "application/json", ".webmanifest": "application/manifest+json", ".png": "image/png", ".woff2": "font/woff2", ".woff": "font/woff", ".svg": "image/svg+xml" };
  response.writeHead(200, { "content-type": types[extname(path)] ?? "application/octet-stream", "cache-control": "no-store" });
  response.end(readFileSync(path));
});
await new Promise((done) => app.listen(0, "127.0.0.1", done));
const origin = `http://127.0.0.1:${app.address().port}`;
const packaged = join(scratch, "app");
execFileSync(join(root, "scripts/package-app.sh"), [join(build, "shell/www"), packaged, cloud], { stdio: "inherit" });

const serverOut = { text: "" };
const server = start(join(build, "cloud/server/main.exe"), ["--port", String(port), "--db", join(scratch, "cloud.sqlite"), "--config", fakes.config, "--app-origin", origin], { stdio: ["ignore", "pipe", "pipe"] });
server.stdout.on("data", (chunk) => (serverOut.text += chunk));
server.stderr.on("data", (chunk) => (serverOut.text += chunk));
for (let tries = 0; tries < 75 && !serverOut.text.includes(cloud); tries++) await sleep(200);
check("the cloud server starts, serving the app's origin", serverOut.text.includes(cloud), serverOut.text);

const project = join(scratch, "project");
mkdirSync(project);
execFileSync("git", ["init", "-q", project]);
writeFileSync(join(project, "README.md"), "# a guest through the cloud\n");
execFileSync("git", ["-C", project, "-c", "user.name=Gleb", "-c", "user.email=gleb@example.com", "commit", "-q", "--allow-empty", "-m", "Fixture"]);
mkdirSync(join(project, ".teaide", "log"), { recursive: true });
const asked = "What is in this project?";
const answered = "One readme, for a guest through the cloud.";
writeFileSync(join(project, ".teaide", "replay.json"), JSON.stringify({ questions: [{ question: asked, turns: Array.from({ length: 4 }, () => ({ reply: answered })) }], goals: [] }));
writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: join(project, ".teaide", "replay.json") }));
const seeded = 3200;
writeFileSync(
  join(project, ".teaide", "log", "events.jsonl"),
  Array.from({ length: seeded }, (_, at) => JSON.stringify({ seq: at + 1, ts: 1797000000 + at, session: "s_seeded", kind: "pack.installed", payload: { widget: "HomeWorkspace", pack: "home" } })).join("\n") + "\n",
);
const codexHome = join(scratch, "codex-home");
mkdirSync(codexHome);
writeFileSync(join(codexHome, "auth.json"), JSON.stringify({ auth_mode: "chatgpt", OPENAI_API_KEY: null, tokens: { access_token: "plan-login", account_id: "gleb-account" } }));
const config = join(scratch, "config");
const home = join(scratch, "home");
mkdirSync(config);
mkdirSync(home);
const coreEnv = { ...process.env, CODEX_HOME: codexHome, OPENAI_API_KEY: "", TEAIDE_CONFIG: config, TEAIDE_HOME: home, TEAIDE_CLOUD: cloud, TEAIDE_BROWSER: fakes.browser, TEAIDE_FAKE_BROWSER_LOG: fakes.log, TEAIDE_APP_ORIGIN: origin };
const runCore = (target) => start(join(build, "core/bin/main.exe"), [target, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "pipe"],
  env: coreEnv,
});
const core = runCore(project);
const coreErr = { text: "" };
core.stderr.on("data", (chunk) => (coreErr.text += chunk));
const url = await new Promise((r) => createInterface({ input: core.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const corePort = new URL(url).port;

const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const mac = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
mac.on("pageerror", (e) => errors.push(`mac: ${e}`));
const onMac = (fn, arg, timeout = 20000) => mac.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
await mac.goto(`${url}&workspace=home`);
check("the Mac's Home says Sign in", await onMac(() => document.querySelector("[data-account]")?.textContent.trim() === "Sign in", null, 60000));
const sized = (page, width) => page.setViewportSize(width === 390 ? { width: 390, height: 844 } : { width: 1440, height: 900 });
const macShot = async (page, name, width) => {
  if (!shots) return;
  mkdirSync(shots, { recursive: true });
  await page.waitForTimeout(300);
  await page.screenshot({ path: join(shots, `built-${name}-${width}.png`) });
};
const openShare = async (page) => {
  await sized(page, 1440);
  await page.locator('.hs-dock [data-dock="view:threads"]').click();
  await page.locator(".hs-appbar [data-share]").click();
  await page.locator(".hs-sheet-blocks[role=dialog]").waitFor({ timeout: 20000 });
};
const closeShare = async (page, home) => {
  await page.locator(".hs-sheet-blocks [aria-label=Close]").first().click().catch(() => page.keyboard.press("Escape"));
  await sized(page, 1440);
  await page.goto(home);
};

const macHome = `${url}&workspace=home`;
const launcher = runCore("core");
const launchUrl = await new Promise((r) => createInterface({ input: launcher.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const login = await browser.newPage();
await login.goto(launchUrl + "&workspace=home");
await login.locator("[data-account]").click();
await login.locator('.hs-sheet-blocks [data-press="Continue with GitHub"]').first().click();
check("the Mac signs in with GitHub", await login.waitForFunction(() => document.querySelector("[data-account]")?.textContent.trim() === "GGleb", null, { timeout: 30000 }).then(() => true, () => false));
await login.close();
await mac.reload();

const sheet = mac.locator(".hs-sheet-blocks[role=dialog]");
const consent = mac.locator(".hs-sheet[role=dialog]:not(.hs-sheet-blocks)");
const press = (label) => sheet.locator(`[data-press="${label}"]`).first().click();
const says = async (name, words, unwanted = []) => {
  let text = "";
  for (let tries = 0; tries < 100; tries++) {
    if (await consent.count()) await consent.locator(".hs-sheet-actions button").last().click().catch(() => {});
    text = (await sheet.count()) ? await sheet.innerText() : "";
    if (words.every((each) => text.includes(each)) && unwanted.every((each) => !text.includes(each))) break;
    await sleep(200);
  }
  check(name, words.every((each) => text.includes(each)) && unwanted.every((each) => !text.includes(each)), text.slice(0, 900));
};
const both = async (name) => {
  for (const width of [390, 1440]) {
    await sized(mac, width);
    await macShot(mac, name, width);
    check(`${name} at ${width} fits its width`, await mac.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth && [...document.querySelectorAll(".hs-sheet-blocks")].every((node) => node.scrollWidth <= node.clientWidth + 1)));
  }
};
const openCompany = async (label) => {
  await mac.goto(macHome);
  await mac.locator("[data-account]").click();
  await sheet.waitFor({ timeout: 20000 });
  if (await sheet.locator('[data-press="Save"]').count()) await press("Close");
  await says(`Your devices offers ${label}`, ["Company", label]);
  await sheet.locator(".hs-sheet-row, .hs-row, li, div").filter({ has: mac.locator(`[data-press="${label}"]`) }).last().locator(`[data-press="${label}"]`).click();
};

await openCompany("Set up");
await says("setting a company up asks its name and a work email", ["Set up your company", "Company name", "Your work email", "gmail.com"]);
await both("company-new");
await sheet.locator(".hs-entry-input").nth(0).fill("Acme");
await sheet.locator(".hs-entry-input").nth(1).fill("gleb@gmail.com");
await press("Continue");
await says("a personal address stops at a record nobody but its owner can add", ["Show that gmail.com is yours"]);
await press("Check now");
await says("and never becomes a company", ["Show that gmail.com is yours", "Not found yet."]);
await press("Back");
await says("Back lets the address be put right", ["Set up your company", "Your work email"]);
await sheet.locator(".hs-entry-input").nth(1).fill("gleb@acme.example");
await press("Continue");
await says("then the sheet shows the record to add", ["Show that acme.example is yours", "TXT record for acme.example", "A new record can take up to an hour to appear."]);
const record = await sheet.locator(".hs-link-text").inputValue();
check("the record is the company's own", /^teaide-domain=[0-9a-z]{4}-[0-9a-z]{4}-[0-9a-z]{4}$/.test(record), record);
await press("Check now");
await says("looked for and not there, it says so", ["Not found yet."]);
await both("company-domain");
fakes.records.set("TXT acme.example", ['"v=spf1 -all"', `"${record}"`]);
fakes.records.set("MX acme.example", ["10 aspmx.l.google.com."]);
await press("Check now");
await says("with the record up, the domain is the company's and the person its admin", ["Acme", "acme.example", "Yours since", "Gleb (you)", "Admin", "Who may colleagues share with", "Only Acme, unless they choose otherwise"]);
await both("company");
await press("Add an admin");
await says("an admin is added by their work email", ["Add an admin", "Their work email"]);
await both("company-admin");
await sheet.locator(".hs-entry-input").fill("asya@acme.example");
await press("Add");
await says("and waits until they sign in", ["asya@acme.example", "Becomes an admin on signing in with this address"]);

const link = async (name, audience) => {
  await sheet.locator(".hs-entry-input").fill(name);
  if (audience) await sheet.locator(`[data-pick="${audience}"]`).click();
  await press("Create link");
  await says(`the link for ${name} is made`, [`Link for ${name}`]);
  return new URLSearchParams(new URL(await sheet.locator(".hs-link-text").inputValue()).hash.slice(1));
};
await mac.goto(macHome);
await openShare(mac);
await says("Share is for Acme unless something else is picked", ["Who can open it", "Only Acme", "Anyone with the link", "They sign in with their acme.example account. Forwarded outside Acme, the link opens for no one."]);
await both("share-company");
const kept = await link("Asya", null);
await says("the link says whom it is for", ["Only Acme: they sign in with their acme.example account. Asya can drive the agents"], ["Send it only to"]);
check("and names the company to whoever opens it", kept.get("domain") === "acme.example" && !!kept.get("company") && !!kept.get("invite"), kept.toString());
await both("link-company");

const keptLink = await sheet.locator(".hs-link-text").inputValue();
const visiting = await (await browser.newContext({ viewport: { width: 390, height: 844 } })).newPage();
visiting.on("pageerror", (e) => errors.push(`guest: ${e}`));
const guestSays = async (name, words) => {
  let text = "";
  for (let tries = 0; tries < 100 && !(text && words.every((each) => text.includes(each))); tries++) {
    text = await visiting.evaluate(() => document.body?.innerText ?? "").catch(() => "");
    await sleep(200);
  }
  check(name, words.every((each) => text.includes(each)), text.slice(0, 700));
};
const guestBoth = async (name) => {
  for (const width of [1440, 390]) {
    await sized(visiting, width);
    await macShot(visiting, name, width);
  }
};
const signInAs = async (email) => {
  await visiting.locator("input[type=email]").fill(email);
  await visiting.locator('[data-press="Continue"]').click();
};
await visiting.goto(keptLink);
await guestSays("whoever opens it is asked for a work account first", ["Gleb shared a project with Acme.", "Sign in with your work account to open it.", "Work email", "TeaIDE gets your name, email and picture only."]);
await guestBoth("w-company");
await signInAs("asya@example.com");
await guestSays("an address elsewhere goes nowhere", ["Type your acme.example address."]);
await signInAs("asya@acme.example");
await guestSays("signed in with an account outside, the link is not for them", ["This link is only for Acme.", "You signed in as asya@example.com", "ask Gleb for a link for people outside Acme."]);
await guestBoth("w-outside");
fakes.google.who = { sub: "g-2", name: "Asya", email: "asya@acme.example" };
await visiting.locator('[data-press="Use another account"]').click();
await signInAs("asya@acme.example");
await guestSays("the address alone, not vouched for by the company's own Google, is outside too", ["This link is only for Acme."]);
fakes.google.who = { sub: "g-3", name: "Asya", email: "asya@acme.example", hd: "acme.example" };
await visiting.locator('[data-press="Use another account"]').click();
await signInAs("asya@acme.example");
check("signed in at work, she reads the Join card", await visiting.waitForSelector("[data-join]", { timeout: 40000 }).then(() => true, () => false), await visiting.evaluate(() => document.body.innerText));
await visiting.locator("#guest-join").click();
check("and lands in Chats", await visiting.waitForFunction(() => !document.querySelector("[data-join]") && /Gleb hasn’t opened a chat yet\./.test(document.body.innerText), null, { timeout: 30000 }).then(() => true, () => false), await visiting.evaluate(() => document.body.innerText));
await visiting.reload();
check("a reload brings her back with no second sign-in", await visiting.waitForFunction(() => document.querySelector("[data-join]") || /Gleb hasn’t opened a chat yet\./.test(document.body.innerText), null, { timeout: 30000 }).then(() => true, () => false), await visiting.evaluate(() => document.body.innerText));
const bare = await (await browser.newContext({ viewport: { width: 390, height: 844 } })).newPage();
await bare.goto(keptLink.replace(/&opens=.*$/, ""));
check("a link with its company cut out opens nothing", await bare.waitForFunction(() => /Can’t open this invite right now/.test(document.body.innerText), null, { timeout: 30000 }).then(() => true, () => false), await bare.evaluate(() => document.body.innerText));
await bare.close();
await press("Invite someone else");
const open = await link("Sam", "Anyone with the link");
await says("a link for anyone still can be made", ["Whoever opens it joins as Sam"]);
check("and names no company", !open.get("domain") && !open.get("company"), open.toString());

await openCompany("Open");
await says("the company opens again from Your devices, Asya its admin since she signed in", ["Who may colleagues share with", "Asya"], ["asya@acme.example"]);
await sheet.locator(".hs-radio").last().click();
await press("Save");
await says("the rule is saved", ["Your devices"], ["Who may colleagues share with"]);
await mac.goto(macHome);
await openShare(mac);
await says("then Share offers no choice, and the link for anyone has ended", ["Who can open it", "Acme allows no links for people outside.", "Asya · Drive the agents"], ["Anyone with the link", "Sam · Drive the agents"]);
await both("share-company-only");
check("no page errors", errors.length === 0, errors.join("\n"));

await browser.close();
for (const each of [core, launcher, server]) each.kill();
fakes.close();
app.close();
rmSync(scratch, { recursive: true, force: true, maxRetries: 20, retryDelay: 250 });
const failed = results.filter((each) => !each.ok).length;
console.log(`${results.length - failed} ok, ${failed} failed`);
process.exit(failed ? 1 : 0);
