// A guest invited through the cloud opens the link on any network, sealed end to end (docs/cloud.md, "Guests through the
// cloud"; board People.dc.html, the link-relay and guest-* states). On loopback: fake GitHub (fake-providers.mjs), a
// cloud server that serves the app's origin, a stand-in for app.teaide.dev serving the shell packaged by
// scripts/package-app.sh, and a Mac's core signed in with GitHub and linked. The owner invites Asya: the link is the
// app's, its secret in the fragment. Asya (headless Chrome at 390, a browser that never signed in) opens it, joins, and
// lands on Home — every fetch and socket carried by sealed streams through the invite's door, none to the core's own
// port. A key that fits no door opens nothing. The owner revokes the invite: her page says it has ended at once. The
// cloud never saw the secret. No live models. Screenshots of each state when a folder is given.
// Usage: node guest-cloud.mjs [build dir] [screenshots dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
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

const command = (kind, payload, answer) =>
  mac.evaluate(
    async ({ token, kind, payload, answer }) => {
      const ws = new WebSocket(`${location.origin.replace("http", "ws")}/collab/feed?token=${token}`);
      const replied = new Promise((resolve) => {
        ws.onmessage = (message) => {
          const reply = JSON.parse(message.data).reply;
          if (reply?.kind === answer || reply?.kind === "problem") resolve(reply);
        };
        setTimeout(() => resolve(null), 10000);
      });
      await new Promise((resolve) => (ws.onopen = resolve));
      ws.send(JSON.stringify({ kind, payload }));
      const found = await replied;
      ws.close();
      return found;
    },
    { token: new URL(url).searchParams.get("token"), kind, payload, answer },
  );
const minted = await command("person.invite", { name: "Asya", role: "builder", hours: 1 }, "invite.minted");
const link = minted?.payload?.link ?? "";
check("signed in, the owner's invite is a link to the app, its code in the fragment", link.startsWith(`${origin}/#invite=`), JSON.stringify(minted));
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
check("the guest's page drops the fragment from its address", await onGuest(() => location.hash === "", null, 10000), guest.url());
check("guest-join: through the cloud Asya reads the Join card", await onGuest(() => !!document.querySelector("[data-join]"), null, 60000), (await guest.evaluate(() => document.body.innerText)).slice(0, 400));
await shoot(guest, "guest-join");
await guest.locator("#guest-join").click();
check("she joins and lands on Home, with no account button", await onGuest(() => !document.querySelector("[data-join]") && !!document.querySelector(".wb-home") && !document.querySelector("[data-account]"), null, 40000), (await guest.evaluate(() => document.body.innerText)).slice(0, 400));
await shoot(guest, "guest-in");
check("her page never reached the core's own port", !reached.some((address) => address.includes(`:${corePort}`)), reached.filter((address) => address.includes(`:${corePort}`)).join(" "));
check("nor the cloud with anything but its link", reached.filter((address) => address.startsWith(cloud)).every((address) => new URL(address).pathname === "/link"), reached.filter((address) => address.startsWith(cloud)).join(" "));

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
check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
fakes.close();
app.close();
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
