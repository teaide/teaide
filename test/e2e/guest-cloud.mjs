// A guest invited through the cloud opens the link on any network, sealed end to end (docs/cloud.md, "Guests through the
// cloud"; board People.dc.html, the link-relay and guest-* states). On loopback: fake GitHub (fake-providers.mjs), a
// cloud server that serves the app's origin, a stand-in for app.teaide.dev serving the shell packaged by
// scripts/package-app.sh, and a Mac's core signed in with GitHub and linked. The owner invites Asya: the link is the
// app's, its secret in the fragment. Asya (headless Chrome at 390, a browser that never signed in) opens it, joins, and
// lands in Chats with no Home, dock or other app — every fetch and socket carried by sealed streams through the invite's door, none to the core's own
// port. Share's sheet says where its link opens at 1440 and 390: signed out with no address, its notice leads with Sign
// in and offers no link; signed in, The link opens anywhere and Create link makes the cloud link Asya opens; a build
// with no cloud keeps the Tailscale and Wi-Fi words. A second link made at 390 lets another guest join. A key that fits no door opens nothing. Vera, invited to one chat of a project whose log holds 3000+ events, opens it in Chrome and WebKit at 390: the thread loads within a few seconds, nothing outside the chat is reachable, and a dropped link shows Try now, never sign-in. The owner revokes the invite: her page says it has ended at once. The
// cloud never saw the secret. No live models. Screenshots of each state when a folder is given.
// Usage: node guest-cloud.mjs [build dir] [screenshots dir].
import { chromium, webkit } from "playwright-core";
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
  console.log("FAIL  the run took more than seven minutes");
  process.exit(1);
}, 420000).unref();

const scratch = mkdtempSync(join(tmpdir(), "teaide-guest-cloud-"));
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
const shareText = (page) =>
  page.evaluate(() => {
    const sheet = document.querySelector(".hs-sheet-blocks[role=dialog]");
    const deep = (root) => [...root.querySelectorAll("*")].flatMap((node) => [node.getAttribute("title") ?? "", node.getAttribute("subtitle") ?? "", node.shadowRoot ? deep(node.shadowRoot).join(" ") : ""]);
    return sheet ? { shown: sheet.innerText, all: `${sheet.innerText} ${deep(sheet).join(" ")}` } : { shown: "", all: "" };
  });
const shareSays = async (page, home, state, { wanted, once, unwanted }) => {
  await openShare(page);
  for (const width of [1440, 390]) {
    await sized(page, width);
    let text = { shown: "", all: "" };
    for (let tries = 0; tries < 100; tries++) {
      text = await shareText(page);
      if (wanted.every((words) => text.all.includes(words)) && once.every((words) => text.shown.split(words).length === 2) && unwanted.every((words) => !text.all.includes(words))) break;
      await sleep(200);
    }
    const shown = wanted.every((words) => text.all.includes(words)) && once.every((words) => text.shown.split(words).length === 2) && unwanted.every((words) => !text.all.includes(words));
    check(`${state} at ${width}: Share says ${[...wanted, ...once].join(" / ")}`, shown, text.all.slice(0, 900));
    await macShot(page, `share-${state}`, width);
  }
  await closeShare(page, home);
};
const signedOutWords = "Sign in and the link opens anywhere. Or use Tailscale, or this Wi-Fi once you allow it in Your devices.";
const noCloudWords = "Links work over Tailscale, or on this Wi-Fi once you allow it in Your devices.";
const macHome = `${url}&workspace=home`;
await shareSays(mac, macHome, "signed-out", { wanted: ["People can’t open a link yet.", signedOutWords], once: ["Sign in to invite from anywhere"], unwanted: ["Create link", noCloudWords] });
const launcher = runCore("core");
const launchErr = { text: "" };
launcher.stderr.on("data", (chunk) => (launchErr.text += chunk));
const launchUrl = await new Promise((r) => createInterface({ input: launcher.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const login = await browser.newPage();
await login.goto(launchUrl + "&workspace=home");
await login.locator("[data-account]").click();
await login.locator('.hs-sheet-blocks [data-press="Continue with GitHub"]').first().click();
check("the Mac signs in with GitHub in the launcher", await login.waitForFunction(() => document.querySelector("[data-account]")?.textContent.trim() === "GGleb", null, { timeout: 30000 }).then(() => true, () => false), launchErr.text.slice(-400));
await login.close();
await mac.reload();

await shareSays(mac, macHome, "signed-in", { wanted: ["The link opens anywhere."], once: ["Create link"], unwanted: ["can’t open a link", "Sign in to invite from anywhere"] });
const consent = mac.locator(".hs-sheet[role=dialog]:not(.hs-sheet-blocks)");
const shareLink = async (name, width) => {
  await openShare(mac);
  await sized(mac, width);
  const sheet = mac.locator(".hs-sheet-blocks[role=dialog]");
  const again = sheet.locator('[data-press="Invite someone else"]');
  if (await again.count()) await again.click();
  await sheet.locator(".hs-entry-input").fill(name);
  await sheet.locator('[data-press="Create link"]').click();
  for (let tries = 0; tries < 100 && (await mac.locator(".hs-link-text").count()) === 0; tries++) {
    if (await consent.count()) await consent.locator(".hs-sheet-actions button").last().click();
    await sleep(200);
  }
  const made = (await mac.locator(".hs-link-text").count()) > 0 ? await mac.locator(".hs-link-text").inputValue() : "";
  const words = await sheet.innerText();
  await macShot(mac, "share-link", width);
  await closeShare(mac, macHome);
  return { made, words };
};
const first = await shareLink("Asya", 1440);
const link = first.made;
check("signed in, Create link at 1440 makes a link to the app, its code in the fragment", link.startsWith(`${origin}/#invite=`), link);
check("and under it the sheet says the link opens anywhere, with no notice", first.words.includes("The link opens anywhere.") && !first.words.includes("can’t open a link"), first.words.slice(0, 600));
const fragment = new URLSearchParams(new URL(link).hash.slice(1));
const code = fragment.get("invite") ?? "";
const [invite, secret] = code.split(".");
check("the link names the Mac, its box key and its name", /^d_[0-9a-f]{32}$/.test(fragment.get("mac") ?? "") && (fragment.get("box") ?? "").length === 43 && !!fragment.get("name") && !!fragment.get("by"), link);
for (let tries = 0; tries < 50 && !/serves its core \([^)]*, 1 doors?\)/.test(serverOut.text); tries++) await sleep(200);
check("the Mac announces one door to the cloud", /serves its core \([^)]*, 1 doors?\)/.test(serverOut.text), serverOut.text.slice(-600));

const handset = () =>
  browser.newContext({
    viewport: { width: 390, height: 844 },
    deviceScaleFactor: 2,
    isMobile: true,
    hasTouch: true,
    userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
  });
const reached = [];
const context = await handset();
context.on("request", (request) => reached.push(request.url()));
const guest = await context.newPage();
guest.on("pageerror", (e) => errors.push(`guest: ${e}`));
const onGuest = (fn, arg, timeout = 20000) => guest.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const says = (page, pattern, timeout = 20000) => page.waitForFunction((source) => new RegExp(source).test(document.body.innerText), pattern.source, { timeout }).then(() => true, () => false);
const shoot = async (page, name) => {
  if (!shots) return;
  mkdirSync(shots, { recursive: true });
  await page.waitForTimeout(300);
  await page.screenshot({ path: join(shots, `built-${name}-390.png`) });
};

const astray = await (await handset()).newPage();
await astray.goto(link.replace(secret, secret.replace(/^./, (first) => (first === "0" ? "1" : "0"))));
check("guest-unreached: a key that fits no door opens nothing, and the page says why it may be", await says(astray, /Can’t open this invite right now\./, 30000), (await astray.evaluate(() => document.body.innerText)).slice(0, 300));
await shoot(astray, "guest-unreached");
await astray.context().close();

await guest.goto(link);
check("the guest's page keeps the invite in its address, so the link opens again in another browser", await onGuest(() => location.hash.startsWith("#invite="), null, 10000), guest.url());
check("guest-join: through the cloud Asya reads the Join card", await onGuest(() => !!document.querySelector("[data-join]"), null, 60000), (await guest.evaluate(() => document.body.innerText)).slice(0, 400));
await shoot(guest, "guest-join");
await guest.locator("#guest-join").click();
const heldInChats = () => !document.querySelector("[data-join]") && !!document.querySelector('.hs-appbar[data-app="view:threads"]') && !document.querySelector(".hs-dock, [data-dock], [data-account], [data-start-home]");
check("she joins and lands in Chats, with no Home, dock or account button", await onGuest(heldInChats, null, 40000), (await guest.evaluate(() => document.body.innerText)).slice(0, 400));
await shoot(guest, "guest-in");
check("her page never reached the core's own port", !reached.some((address) => address.includes(`:${corePort}`)), reached.filter((address) => address.includes(`:${corePort}`)).join(" "));
check("nor the cloud with anything but its link", reached.filter((address) => address.startsWith(cloud)).every((address) => new URL(address).pathname === "/link"), reached.filter((address) => address.startsWith(cloud)).join(" "));

const second = await shareLink("Mira", 390);
check("Create link at 390 makes a cloud link too", second.made.startsWith(`${origin}/#invite=`), second.made);
const other = await (await handset()).newPage();
other.on("pageerror", (e) => errors.push(`other guest: ${e}`));
await other.goto(second.made);
check("Mira opens the 390 link through the cloud and reads the Join card", await other.waitForFunction(() => !!document.querySelector("[data-join]"), null, { timeout: 60000 }).then(() => true, () => false), (await other.evaluate(() => document.body.innerText)).slice(0, 400));
await other.locator("#guest-join").click();
check("Mira joins and lands in Chats, with no Home or dock", await other.waitForFunction(heldInChats, null, { timeout: 40000 }).then(() => true, () => false), (await other.evaluate(() => document.body.innerText)).slice(0, 400));
await shoot(other, "guest-in-second");
await other.context().close();

const feed = (page, token, script) =>
  page.evaluate(
    async ({ token, script }) => {
      const ws = new WebSocket(`${location.origin.replace("http", "ws")}/ws?token=${token}`);
      const heard = [];
      ws.onmessage = (message) => heard.push(message.data);
      await new Promise((resolve) => (ws.onopen = resolve));
      for (const command of script) ws.send(JSON.stringify(command));
      for (let tries = 0; tries < 100 && !heard.some((said) => said.includes('"chat.opened"')); tries++) await new Promise((resolve) => setTimeout(resolve, 200));
      ws.close();
      return heard.filter((said) => said.includes('"chat.opened"'));
    },
    { token, script },
  );
const opened = await feed(mac, new URL(url).searchParams.get("token"), [{ kind: "chat.say", payload: { text: asked, session: null, delivery: null, attachments: null } }]);
const conversation = (opened.join(" ").match(/"conversation":"([^"]+)"/) ?? [])[1] ?? "";
check("the owner has a chat in a project whose log holds 3000+ events", conversation !== "" && readFileSync(join(project, ".teaide", "log", "events.jsonl"), "utf8").trim().split("\n").length > seeded, opened.join(" ").slice(0, 400));
for (let tries = 0; tries < 100 && !readFileSync(join(project, ".teaide", "log", "events.jsonl"), "utf8").includes(answered); tries++) await sleep(200);
const chatLink = await mac.evaluate(
  async ({ token, chat }) => {
    const ws = new WebSocket(`${location.origin.replace("http", "ws")}/collab/feed?token=${token}`);
    const heard = [];
    ws.onmessage = (message) => heard.push(message.data);
    await new Promise((resolve) => (ws.onopen = resolve));
    ws.send(JSON.stringify({ kind: "person.invite", payload: { name: "Vera", role: "builder", hours: 1, scope: ["chat", { chat }] } }));
    for (let tries = 0; tries < 100 && !heard.some((said) => said.includes('"invite.minted"')); tries++) await new Promise((resolve) => setTimeout(resolve, 200));
    ws.close();
    return (heard.map((said) => JSON.parse(said)).find((said) => said.reply?.kind === "invite.minted")?.reply.payload.link) ?? "";
  },
  { token: new URL(url).searchParams.get("token"), chat: `thread:${conversation}` },
);
check("the owner invites Vera to this one chat, with a cloud link", chatLink.startsWith(`${origin}/#invite=`), chatLink);
const iphone = await webkit.launch({ headless: true });
for (const [engine, launched] of [["chrome", browser], ["webkit", iphone]]) {
  const held = await launched.newContext({ viewport: { width: 390, height: 844 }, isMobile: engine === "chrome" ? true : undefined, hasTouch: true, deviceScaleFactor: 2 });
  await held.addInitScript(() => {
    const Native = globalThis.WebSocket;
    globalThis.__teaideLinks = [];
    globalThis.WebSocket = class extends Native {
      constructor(...given) {
        super(...given);
        globalThis.__teaideLinks.push(this);
      }
    };
  });
  const one = await held.newPage();
  one.on("pageerror", (e) => errors.push(`one-chat guest (${engine}): ${e}`));
  const said = [];
  one.on("console", (message) => said.push(`${message.type()}: ${message.text()}`));
  const onOne = (fn, arg, timeout = 20000) => one.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
  const words = async () => (await one.evaluate(() => document.body.innerText)).slice(0, 500);
  const since = serverOut.text.length;
  await one.goto(chatLink);
  const card = await onOne(() => !!document.querySelector("[data-join]"), null, 60000);
  check(
    `${engine} 390: Vera reads the Join card for one chat`,
    card,
    `${await words()}\nthe cloud meanwhile:\n${serverOut.text.slice(since).split("\n").filter((line) => /link:|relay:|refus/.test(line)).slice(-20).join("\n")}\nthe page's console:\n${said.slice(-20).join("\n")}`,
  );
  if (!card) {
    await held.close();
    continue;
  }
  await one.locator("#guest-join").click();
  const joined = Date.now();
  check(`${engine} 390: the chat's thread loads within a few seconds, over a 3000+ event log`, await onOne((words) => (document.querySelector(".ch-thread")?.textContent ?? "").includes(words), answered, 8000), `${Date.now() - joined} ms: ${await words()}`);
  check(`${engine} 390: she sees that chat alone, with no Home, dock or app to reach`, await onOne(heldInChats, null, 5000), await words());
  await one.keyboard.press("Escape");
  check(`${engine} 390: Escape keeps her in the chat`, await onOne(heldInChats, null, 5000), await words());
  await shoot(one, `guest-one-chat-${engine}`).catch(() => null);
  await one.evaluate(() => {
    for (const socket of globalThis.__teaideLinks ?? []) socket.close();
  });
  await one.context().setOffline(true);
  check(`${engine} 390: a dropped link says the invite can’t open right now, with Try now, never sign-in`, await onOne(() => /Can’t open this invite right now\./.test(document.body.innerText) && !document.querySelector(".hs-way"), null, 20000), await words());
  await shoot(one, `guest-one-chat-dropped-${engine}`).catch(() => null);
  await one.context().setOffline(false);
  await one.getByText("Try now").click().catch(() => null);
  check(`${engine} 390: back online, Try now brings her into the chat again`, await onOne((words) => (document.querySelector(".ch-thread")?.textContent ?? "").includes(words), answered, 30000), await words());
  await one.context().close();
}
rmSync(join(project, ".teaide", "model.json"));
for (const [engine, launched] of [["chrome", browser], ["webkit", iphone]]) {
  const one = await (await launched.newContext({ viewport: { width: 390, height: 844 }, isMobile: engine === "chrome" ? true : undefined, hasTouch: true, deviceScaleFactor: 2 })).newPage();
  one.on("pageerror", (e) => errors.push(`unset guest (${engine}): ${e}`));
  const onOne = (fn, arg, timeout = 20000) => one.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
  await one.goto(chatLink);
  await one.locator("#guest-join").click();
  await onOne((words) => (document.querySelector(".ch-thread")?.textContent ?? "").includes(words), answered, 30000);
  const typed = `Before a model, from ${engine}`;
  const field = one.locator("#ch-say-phone:visible, #ch-say:visible").first();
  await field.fill(typed);
  await field.press("Enter");
  check(
    `${engine} 390, no model set up: her words land, and the calm line says the owner hasn’t set one up`,
    await onOne((typed) => (document.querySelector(".ch-thread")?.textContent ?? "").split(typed).length === 2 && /hasn’t set up a model here yet\. .+ sees your message\./.test(document.body.innerText) && !/Sending|Not started|needs you|outside this chat/.test(document.body.innerText), typed, 20000),
    (await one.evaluate(() => document.body.innerText)).slice(-400),
  );
  await one.context().close();
}
writeFileSync(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "codex", model: "gpt-6-luna", effort: "medium" }));
await feed(mac, new URL(url).searchParams.get("token"), [
  { kind: "trust.grant", payload: { runs: [] } },
  { kind: "chat.model", payload: { session: ["thread", { conversation }], choice: ["codex_model", { model: "gpt-6-luna", effort: "medium" }] } },
]).catch(() => null);
for (const [engine, launched] of [["chrome", browser], ["webkit", iphone]]) {
  const one = await (await launched.newContext({ viewport: { width: 390, height: 844 }, isMobile: engine === "chrome" ? true : undefined, hasTouch: true, deviceScaleFactor: 2 })).newPage();
  one.on("pageerror", (e) => errors.push(`plan guest (${engine}): ${e}`));
  const onOne = (fn, arg, timeout = 20000) => one.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
  const words = async () => (await one.evaluate(() => document.body.innerText)).slice(0, 600);
  await one.goto(chatLink);
  await one.locator("#guest-join").click();
  await onOne((words) => (document.querySelector(".ch-thread")?.textContent ?? "").includes(words), answered, 30000);
  const typed = `Test from ${engine}`;
  const field = one.locator("#ch-say-phone:visible, #ch-say:visible").first();
  await field.fill(typed);
  await field.press("Enter");
  check(`${engine} 390, a room on the owner's ChatGPT plan: her words land in the thread`, await onOne((typed) => [...document.querySelectorAll(".ch-thread")].some((thread) => thread.textContent.includes(typed)), typed, 20000), await words());
  check(`${engine} 390: under them a calm line says who answers and that the owner sees them, with no Not started`, await onOne(() => /Codex here answers only .+\. .+ sees your message\./.test(document.body.innerText) && !document.body.innerText.includes("Not started"), null, 10000), await words());
  check(`${engine} 390: the composer is empty and says the owner sees what she writes`, await onOne(() => / sees what you write here\./.test(document.body.innerText) && [...document.querySelectorAll("#ch-say-phone, #ch-say")].every((input) => (input.value ?? "") === ""), null, 10000), await words());
  const quiet = await onOne(() => !/needs you|outside this chat/i.test(document.body.innerText), null, 3000);
  if (!quiet) await one.getByText(/needs you/).first().click().catch(() => null);
  check(`${engine} 390: no needs-you count and no outside-this-chat notice for the guest`, quiet, await words());
  await mac.goto(macHome);
  await mac.locator('.hs-dock [data-dock="view:threads"]').click();
  await mac.locator("[data-chat]:visible", { hasText: asked }).first().click().catch(() => null);
  check(
    `${engine}: the owner's thread shows her words with her name, and no refusal`,
    await onMac((typed) => { const thread = document.querySelector(".ch-thread")?.textContent ?? ""; return thread.includes(typed) && thread.includes("Vera") && !/answers only|Not started/.test(thread); }, typed, 20000),
    (await mac.evaluate(() => document.querySelector(".ch-thread")?.textContent ?? "")).slice(-500),
  );
  await one.context().close();
}
await iphone.close();

const revoked = await mac.evaluate(
  async ({ token, invite }) => {
    const ws = new WebSocket(`${location.origin.replace("http", "ws")}/collab/feed?token=${token}`);
    const heard = [];
    ws.onmessage = (message) => heard.push(message.data);
    await new Promise((resolve) => (ws.onopen = resolve));
    ws.send(JSON.stringify({ kind: "invite.revoke", payload: { invite } }));
    await new Promise((resolve) => setTimeout(resolve, 3000));
    ws.close();
    return heard;
  },
  { token: new URL(url).searchParams.get("token"), invite },
);
check("the owner revokes the invite", revoked.some((said) => said.includes('"invite.revoked"') && said.includes(invite)), revoked.join("\n").slice(0, 2000));
check("guest-ended: her page says the invite has ended, at once", await says(guest, /This invite has ended/, 15000), (await guest.evaluate(() => document.body.innerText)).slice(0, 400));
await shoot(guest, "guest-ended");
await guest.reload();
check("reloaded, the page has forgotten the invite and offers the ways to sign in", await onGuest(() => document.querySelectorAll(".hs-way").length > 0 && sessionStorage.getItem("teaide-guest") === null, null, 30000), (await guest.evaluate(() => document.body.innerText)).slice(0, 400));

check("the cloud never saw the invite's secret", !serverOut.text.includes(secret) && !serverOut.text.includes(code), "");
const lone = join(scratch, "lone");
mkdirSync(lone);
execFileSync("git", ["init", "-q", lone]);
writeFileSync(join(lone, "README.md"), "# a build with no cloud\n");
mkdirSync(join(scratch, "bare-config"));
mkdirSync(join(scratch, "bare-home"));
const bare = start(join(build, "core/bin/main.exe"), [lone, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "pipe"],
  env: { ...process.env, TEAIDE_CONFIG: join(scratch, "bare-config"), TEAIDE_HOME: join(scratch, "bare-home"), TEAIDE_CLOUD: "" },
});
const bareUrl = await new Promise((r) => createInterface({ input: bare.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const desk = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
desk.on("pageerror", (e) => errors.push(`no cloud: ${e}`));
await desk.goto(`${bareUrl}&workspace=home`);
await shareSays(desk, `${bareUrl}&workspace=home`, "no-cloud", { wanted: ["People can’t open a link yet.", noCloudWords], once: [], unwanted: ["Sign in", "Create link"] });
bare.kill("SIGTERM");

check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
fakes.close();
app.close();
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
