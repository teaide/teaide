// Sign in to TeaIDE (board L, People.dc.html: account-out, account-sso, account-code, account) against a local cloud
// server whose providers are fakes on loopback (fake-providers.mjs). Signed out, the sheet offers exactly the
// providers the server offers, in the board's order, and Continue with SSO under At work; SSO asks for a work email
// and an unknown domain gets plain words; Continue with GitHub opens the server's sign-in page in the (pretend)
// browser and the sheet shows the same code as that page; Open the page again opens it again; once the person signs
// in there the sheet becomes Your devices, "Signed in with GitHub", by itself. Screenshots of the four states at
// 1440 and 390 when a folder is given. No page errors.
// Usage: node sign-in.mjs [build dir] [screenshots dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
import { fakeProviders } from "./fake-providers.mjs";
import { existsSync, mkdtempSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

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

const scratch = mkdtempSync(join(tmpdir(), "teaide-sign-in-"));
const fakes = await fakeProviders(scratch);
const port = 20000 + Math.floor(Math.random() * 20000);
const cloud = `http://127.0.0.1:${port}`;
const serverOut = { text: "" };
const server = start(join(build, "cloud/server/main.exe"), ["--port", String(port), "--db", join(scratch, "cloud.sqlite"), "--config", fakes.config], { stdio: ["ignore", "pipe", "pipe"] });
server.stdout.on("data", (chunk) => (serverOut.text += chunk));
server.stderr.on("data", (chunk) => (serverOut.text += chunk));
for (let tries = 0; tries < 75 && !serverOut.text.includes(cloud); tries++) await sleep(200);
check("the cloud server starts with the fake providers", serverOut.text.includes(cloud), serverOut.text);

const project = join(scratch, "project");
mkdirSync(project);
execFileSync("git", ["init", "-q", project]);
writeFileSync(join(project, "README.md"), "# sign in\n");
const config = join(scratch, "config");
const home = join(scratch, "home");
mkdirSync(config);
mkdirSync(home);
const core = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "pipe"],
  env: { ...process.env, TEAIDE_CONFIG: config, TEAIDE_HOME: home, TEAIDE_CLOUD: cloud, TEAIDE_BROWSER: fakes.browser, TEAIDE_FAKE_BROWSER_LOG: fakes.log },
});
const coreErr = { text: "" };
core.stderr.on("data", (chunk) => (coreErr.text += chunk));
const url = await new Promise((r) => createInterface({ input: core.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(`${e}`));
const settled = (fn, arg, timeout = 20000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shoot = async (name) => {
  if (!shots) return;
  mkdirSync(shots, { recursive: true });
  await page.waitForTimeout(300);
  await page.screenshot({ path: join(shots, `built-${name}-1440.png`) });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.waitForTimeout(400);
  await page.screenshot({ path: join(shots, `built-${name}-390.png`) });
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.waitForTimeout(300);
};
const sheet = () => page.locator(".hs-sheet-blocks[role=dialog]");
const press = (label) => sheet().locator(`[data-press="${label}"]`).first().click();
const heading = () => page.evaluate(() => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent);
const blocks = () => page.evaluate(() => document.querySelector(".hs-sheet-blocks")?.textContent ?? "");
const logged = () => (existsSync(fakes.log) ? readFileSync(fakes.log, "utf8").trim().split("\n").filter(Boolean) : []);

await page.goto(`${url}&workspace=home`);
check("Home's top line says Sign in", await settled(() => document.querySelector("[data-account]")?.textContent.trim() === "Sign in", null, 60000));
await page.locator("[data-account]").click();
check(
  "the sheet offers the server's providers in the board's order, then SSO under At work",
  await settled(() => {
    const ways = [...document.querySelectorAll(".hs-sheet-blocks .hs-way")].map((way) => way.textContent);
    return ways.join("|") === "Continue with GitHub|Continue with Google|Continue with Apple|Continue with Microsoft|Continue with SSO" && document.querySelectorAll(".hs-sheet-blocks .hs-way svg").length === 5;
  }),
  await page.evaluate(() => [...document.querySelectorAll(".hs-sheet-blocks .hs-way")].map((way) => way.textContent).join("|")),
);
check("with the board's lede and helper", /find each other from any network/.test(await blocks()) && /never your repositories or files/.test(await blocks()));
await shoot("account-out");

await press("Continue with SSO");
check("Continue with SSO asks for a work email", await settled(() => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent === "Sign in with SSO" && !!document.querySelector(".hs-entry-input")));
await page.locator(".hs-entry-input").fill("gleb@company.com");
await shoot("account-sso");
await page.locator(".hs-entry-input").fill("bob@nowhere.test");
await press("Continue");
check("an unknown domain gets plain words", await settled(() => /No company sign-in is set up for nowhere\.test/.test(document.querySelector(".hs-sheet-blocks .hs-obstacle")?.textContent ?? "")), await blocks());
await press("Back");
check("Back returns to the providers", await settled(() => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent === "Sign in to TeaIDE"));

await press("Continue with GitHub");
check("Continue with GitHub turns the sheet to Finish in your browser", await settled(() => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent === "Finish in your browser"), await heading());
const code = await page.evaluate(() => document.querySelector(".hs-sheet-blocks [data-code]")?.textContent ?? "");
check("the code is two groups of four in Crockford's base32", /^[0-9A-HJKMNP-TV-Z]{4}-[0-9A-HJKMNP-TV-Z]{4}$/.test(code), code);
for (let tries = 0; tries < 50 && logged().length === 0; tries++) await sleep(100);
const opened = logged()[0] ?? "";
check("the browser opens the server's sign-in page", opened.startsWith(`${cloud}/sign-in/in_`), opened);
const shown = await fetch(opened).then((answer) => answer.text(), () => "");
check("the page shows the same code as the sheet", code !== "" && shown.includes(code), shown.slice(0, 300));
await shoot("account-code");
await press("Open the page again");
for (let tries = 0; tries < 50 && logged().length < 2; tries++) await sleep(100);
check("Open the page again opens the same page again", logged().length === 2 && logged()[1] === opened, logged().join(" "));

writeFileSync(fakes.go, "");
check("once the person signs in there, the sheet becomes Your devices by itself", await settled(() => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent === "Your devices", null, 30000), await heading());
check("Home's top line shows the account's name", await settled(() => document.querySelector("[data-account]")?.textContent.trim() === "GGleb"));
check("the account row says Signed in with GitHub", await settled(() => /Signed in with GitHub · /.test(document.querySelector(".hs-sheet-blocks")?.textContent ?? "")), await blocks());
if (process.platform === "darwin") check("on this Mac", /Signed in with GitHub · this Mac/.test(await blocks()));
await shoot("account");
for (let tries = 0; tries < 50 && !/cloud: linked to/.test(coreErr.text); tries++) await sleep(200);
check("the core links to the cloud at once", /cloud: linked to/.test(coreErr.text), coreErr.text.slice(-400));
check("the server logged the sign-in with GitHub", /signed in a_[0-9a-f]+ with github/.test(serverOut.text), serverOut.text.slice(-400));
await press("Sign out");
check("Sign out brings Sign in back", await settled(() => document.querySelector("[data-account]")?.textContent.trim() === "Sign in"));
check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
fakes.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
