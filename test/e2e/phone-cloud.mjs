// A phone on another network reaches its Mac through the cloud, sealed end to end (docs/cloud.md, "The phone's
// browser through the cloud"; board L, People.dc.html, the w-* states). On loopback: fake GitHub (fake-providers.mjs),
// a cloud server that serves the app's origin, a stand-in for app.teaide.dev serving the shell packaged by
// scripts/package-app.sh and stamped an older release than the Mac's, and a Mac's core signed in with GitHub and linked. The phone (headless WebKit at 390, as an
// iPhone, so its keys must survive WebKit's IndexedDB) opens the app: it offers the fake cloud's providers and SSO by work email (a domain with no company is
// refused under the field; one with a company starts with {email, back: "app"} and comes back to Signing you in), then
// Continue with GitHub, back from GitHub, Choose your Mac, the Mac shows a code under Waiting
// for you, the code typed, and the phone lands on Home — every fetch and socket of the shell carried by sealed streams
// over the phone's /link, none to the core's own port. The cloud saw no plaintext: the code never crosses it, and
// a phone that is only signed in gets nothing. No live models. Screenshots of each state when a folder is given.
// Usage: node phone-cloud.mjs [build dir] [screenshots dir].
import { chromium, webkit } from "playwright-core";
import { execFileSync, spawnSync } from "node:child_process";
import { createServer } from "node:http";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync, existsSync, statSync } from "node:fs";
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
  console.log("FAIL  the run took more than four minutes");
  process.exit(1);
}, 240000).unref();

const scratch = mkdtempSync(join(tmpdir(), "teaide-phone-cloud-"));
const fakes = await fakeProviders(scratch);
writeFileSync(fakes.go, "");
const port = 20000 + Math.floor(Math.random() * 20000);
const cloud = `http://127.0.0.1:${port}`;

const served = [];
const app = createServer((request, response) => {
  const url = new URL(request.url, "http://127.0.0.1");
  served.push(url.pathname);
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
check("the packaged app names its cloud", readFileSync(join(packaged, "index.html"), "utf8").includes(`<meta name="teaide-cloud" content="${cloud}">`));
// The phone runs an older release than the Mac, on the same stream protocol, as app.teaide.dev did when a release
// skipped scripts/publish-app.sh: it must sign in and land on Home as a matched one does.
const release = readFileSync(join(root, "VERSION"), "utf8").trim();
const phoneScript = join(packaged, "phone.js");
const stamped = readFileSync(phoneScript, "utf8");
writeFileSync(phoneScript, stamped.replaceAll(`"${release}"`, '"0.0.1"'));
check("the packaged phone app is an older release than the Mac's", stamped.includes(`"${release}"`) && readFileSync(phoneScript, "utf8").includes('"0.0.1"'));

const serverOut = { text: "" };
const server = start(join(build, "cloud/server/main.exe"), ["--port", String(port), "--db", join(scratch, "cloud.sqlite"), "--config", fakes.config, "--app-origin", origin], { stdio: ["ignore", "pipe", "pipe"] });
server.stdout.on("data", (chunk) => (serverOut.text += chunk));
server.stderr.on("data", (chunk) => (serverOut.text += chunk));
for (let tries = 0; tries < 75 && !serverOut.text.includes(cloud); tries++) await sleep(200);
check("the cloud server starts, serving the app's origin", serverOut.text.includes(cloud), serverOut.text);

const preflight = await fetch(`${cloud}/sign-in/start`, { method: "OPTIONS", headers: { Origin: origin, "Access-Control-Request-Method": "POST" } });
check("the cloud answers the app's preflight", preflight.status === 204 && preflight.headers.get("access-control-allow-origin") === origin);
const stranger = await fetch(`${cloud}/sign-in/providers`, { headers: { Origin: "http://127.0.0.1:1" } });
check("and no other origin's", stranger.headers.get("access-control-allow-origin") === null);

const project = join(scratch, "project");
mkdirSync(project);
execFileSync("git", ["init", "-q", project]);
writeFileSync(join(project, "README.md"), "# phone through the cloud\n");
const config = join(scratch, "config");
const home = join(scratch, "home");
mkdirSync(config);
mkdirSync(home);
const core = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "pipe"],
  env: { ...process.env, TEAIDE_CONFIG: config, TEAIDE_HOME: home, TEAIDE_CLOUD: cloud, TEAIDE_BROWSER: fakes.browser, TEAIDE_FAKE_BROWSER_LOG: fakes.log, TEAIDE_APP_ORIGIN: origin },
});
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
await mac.locator("[data-account]").click();
await mac.locator('.hs-sheet-blocks [data-press="Continue with GitHub"]').first().click();
check("the Mac signs in with GitHub", await onMac(() => document.querySelector("[data-account]")?.textContent.trim() === "GGleb", null, 30000));
for (let tries = 0; tries < 100 && !/cloud: linked to/.test(coreErr.text); tries++) await sleep(200);
check("the Mac's core links to the cloud", /cloud: linked to/.test(coreErr.text), coreErr.text.slice(-400));
await mac.locator('.hs-sheet-blocks button[aria-label="Close"]').first().click();
check("the sheet closes, Home in view", await onMac(() => !document.querySelector(".hs-sheet-blocks[role=dialog]")));

// WebKit's document.fonts.ready never settles on this page headless, and Playwright waits on it before a screenshot.
process.env.PW_TEST_SCREENSHOT_NO_FONTS_READY = "1";
const iphone = await webkit.launch({ headless: true });
const handset = await iphone.newContext({
  viewport: { width: 390, height: 844 },
  deviceScaleFactor: 2,
  isMobile: true,
  hasTouch: true,
  userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
});
const reached = [];
handset.on("request", (request) => reached.push(request.url()));
const phone = await handset.newPage();
phone.on("pageerror", (e) => errors.push(`phone: ${e}`));
await phone.addInitScript(() => {
  window.violations = [];
  document.addEventListener("securitypolicyviolation", (event) => window.violations.push(`${event.violatedDirective} ${event.blockedURI}`));
});
const onPhone = (fn, arg, timeout = 20000) => phone.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const says = (pattern, timeout) => onPhone((source) => new RegExp(source).test(document.body.innerText), pattern.source, timeout);
const shoot = async (name) => {
  if (!shots) return;
  mkdirSync(shots, { recursive: true });
  await phone.waitForTimeout(300);
  await phone.screenshot({ path: join(shots, `built-${name}-390.png`) });
};

const ways = ["Continue with GitHub", "Continue with Google", "Continue with Apple", "Continue with Microsoft", "Continue with SSO"];
const offered = () => phone.evaluate(() => [...document.querySelectorAll(".hs-way")].map((way) => way.textContent.trim()));
const started = [];
phone.on("request", (request) => {
  if (request.url() === `${cloud}/sign-in/start` && request.method() === "POST") started.push(JSON.parse(request.postData()));
});
await phone.goto(`${origin}/`);
check("w-start: the app offers the cloud's providers in the board's order, and SSO under At work", (await onPhone((count) => document.querySelectorAll(".hs-way").length === count, ways.length, 30000)) && JSON.stringify(await offered()) === JSON.stringify(ways), JSON.stringify(await offered()));
check("and no word of more ways to come", !/come soon/.test(await phone.evaluate(() => document.body.innerText)));
await shoot("w-start");
await phone.locator('[data-press="Continue with SSO"]').click();
check("w-sso: Continue with SSO asks for the work email", (await says(/Sign in with SSO/)) && (await phone.locator("#cloud-email[type=email]").count()) === 1);
await shoot("w-sso");
await phone.locator("#cloud-email").fill("max@nowhere.test");
await phone.locator("#cloud-sso").click();
check("w-sso-none: a domain with no company sign-in is refused under the field", await says(/No company sign-in is set up for nowhere\.test\. Ask your company’s admin/));
await shoot("w-sso-none");
check("the phone asked the cloud with the email and back: app", JSON.stringify(started) === JSON.stringify([{ email: "max@nowhere.test", back: "app" }]), JSON.stringify(started));
await phone.route((address) => address.pathname.endsWith("/continue"), (route) => route.fulfill({ status: 200, contentType: "text/html", body: `<script>location.replace("${origin}/#signed")</script>` }));
await phone.locator("#cloud-email").fill("max@acme.test");
await phone.locator("#cloud-sso").click();
check("w-signing-sso: a company's sign-in starts, and the page names it when back", await says(/Back from your company’s sign-in\./, 30000), (await phone.evaluate(() => document.body.innerText)).slice(0, 400));
await shoot("w-signing-sso");
check("it started with the email and back: app", JSON.stringify(started[1]) === JSON.stringify({ email: "max@acme.test", back: "app" }), JSON.stringify(started));
await phone.unrouteAll();
await phone.evaluate(() => sessionStorage.clear());
await phone.goto(`${origin}/`);
check("without that sign-in, the page offers the ways again", await onPhone((count) => document.querySelectorAll(".hs-way").length === count, ways.length, 30000));
if (shots) {
  const desk = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
  await desk.goto(`${origin}/`);
  await desk.waitForFunction((count) => document.querySelectorAll(".hs-way").length === count, ways.length, { timeout: 30000 });
  await desk.waitForTimeout(300);
  await desk.screenshot({ path: join(shots, "built-w-start-1440.png") });
  await desk.locator('[data-press="Continue with SSO"]').click();
  await desk.waitForTimeout(300);
  await desk.screenshot({ path: join(shots, "built-w-sso-1440.png") });
  await desk.context().close();
}
await phone.locator('[data-press="Continue with GitHub"]').click();
check("w-macs: back from GitHub, the phone enrols and lists the Mac", await says(/Choose your Mac/, 40000), (await phone.evaluate(() => document.body.innerText)).slice(0, 400));
check("the phone came back to the app's origin", phone.url().startsWith(origin), phone.url());
await shoot("w-macs");
check("the Mac's row names it, online", (await phone.locator("button.hs-row-go[data-machine]").count()) === 1 && /Online/.test(await phone.locator("button.hs-row-go[data-machine]").innerText()));
await phone.locator("button.hs-row-go[data-machine]").click();
check("w-ask: the pair form asks for the code the Mac shows", await says(/Pair with /));
await shoot("w-ask");

const card = () =>
  mac.evaluate(() => {
    const section = document.querySelector("section.hs-code-card[data-pairing]");
    return section && /“iPhone” asks to reach this Mac/.test(section.textContent) ? (section.querySelector(".hs-scan-code[data-code]")?.dataset.code ?? "") : "";
  });
let code = "";
for (let tries = 0; tries < 100 && code === ""; tries++) {
  code = await card();
  if (code === "") await sleep(200);
}
check("the Mac shows “iPhone” asks to reach this Mac with a code under Waiting for you", /^[0-9A-Z]{4}-[0-9A-Z]{4}$/.test(code), code);
if (shots) await mac.screenshot({ path: join(shots, "built-w-card-1440.png") });
check("the code never crossed the cloud", !serverOut.text.includes(code.replace("-", "")) && !serverOut.text.includes(code));
const logged = spawnSync("grep", ["-rlF", "-D", "skip", "-e", code, "-e", code.replace("-", ""), project], { encoding: "utf8" });
check("nor is it in the core's event log, which widgets may read", logged.status === 1, `${logged.status} ${logged.stdout}${logged.stderr}`);

const wrong = code.startsWith("0") ? "1111-1111" : "0000-0000";
await phone.locator("#cloud-code").fill(wrong);
await phone.locator("#cloud-pair").click();
check("w-wrong: a wrong code is refused", await says(/That isn’t the code your Mac shows/));
await shoot("w-wrong");
await phone.locator("#cloud-code").fill(code.toLowerCase());
await shoot("w-code");
await phone.locator("#cloud-pair").click();
check("connected: the phone lands on Home through the cloud", await onPhone(() => !!document.querySelector(".wb-home"), null, 40000), (await phone.evaluate(() => document.body.innerText)).slice(0, 400));
await shoot("w-home");
check("the Mac's card left once the phone paired", await onMac(() => !document.querySelector("section.hs-code-card[data-pairing]")));
check("the phone never reached the core's own port", !reached.some((address) => address.includes(`:${corePort}`)), reached.filter((address) => address.includes(`:${corePort}`)).join(" "));

await phone.reload();
check("reloaded, the phone goes straight back to Home with its credential", await onPhone(() => !!document.querySelector(".wb-home"), null, 40000), (await phone.evaluate(() => document.body.innerText)).slice(0, 400));

const violations = await phone.evaluate(() => window.violations);
check("the app's content security policy holds: nothing it ran was refused", violations.length === 0, violations.join("\n"));
check("no page errors", errors.length === 0, errors.join("\n"));
await iphone.close();
await browser.close();
fakes.close();
app.close();
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
