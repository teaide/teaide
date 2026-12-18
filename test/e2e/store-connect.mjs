// Board N on a scratch clone, in the Home workspace, with a copy of the example store and fake vendors on 127.0.0.1
// (fake-vendor.mjs, behind TeaIDE's demo MCP servers): GitHub's Store page sells it (promise, verified line, its
// screens, three asks, three facts); Install opens straight on Connect with the two token steps, the link to
// github.com's fine-grained token page with its permissions filled in, and Connect disabled until a token is pasted;
// Connect keeps the token in the app's folder and the app opens connected on its own screen (GitHubKit). Sentry's
// Install opens on one "Sign in with Sentry" button; pressing it waits for the browser ("Finish signing in in your
// browser", Cancel), the fake sign-in (register, authorize with PKCE, token) brings the person back, and Sentry opens
// connected on its unresolved issues, read through its server. No env var names, no module names. At 1440 and 390.
// Usage: node store-connect.mjs [build dir] [shots dir]; CONNECT_WIDTHS=1440 runs one width.
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { start, stop } from "./harness.mjs";
import { fakeVendor } from "./fake-vendor.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3] ? resolve(process.argv[3]) : null;
if (shots) mkdirSync(shots, { recursive: true });
const teaide = join(build, "core/bin/main.exe");
const demo = join(build, "integrations/teaide_mcp.exe");
const publicKey = "ed25519:JyZrqD5aPk5J3uDj_6msy-yIv0B-XYOGtxCD0PL8794";
const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const until = async (probeOnce, timeout = 30000, every = 250) => {
  const end = Date.now() + timeout;
  while (Date.now() < end) {
    const value = await Promise.resolve(probeOnce()).catch(() => null);
    if (value) return value;
    await new Promise((done) => setTimeout(done, every));
  }
  return null;
};

const browser = await chromium.launch({ channel: "chrome", headless: true });

const journey = async (width) => {
  const phone = width < 600;
  const at = `at ${width}`;
  const vendor = await fakeVendor({ demo, authorizeDelay: 2500 });
  const scratch = mkdtempSync(join(tmpdir(), `teaide-store-connect-${width}-`));
  const project = join(scratch, "taxonomy");
  const config = join(scratch, "config");
  const store = join(scratch, "store");
  execFileSync("git", ["clone", "-q", source, project]);
  writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
  mkdirSync(join(config, "workspace"), { recursive: true });
  cpSync(join(root, "examples/store"), store, { recursive: true });
  writeFileSync(join(config, "workspace/settings.json"), JSON.stringify({ "store.sources": [{ name: "examples", at: store, key: publicKey }] }));
  const env = {
    ...process.env,
    TEAIDE_CONFIG: config,
    TEAIDE_NAME: "Dev",
    TEAIDE_KEY_STORE: "file",
    GITHUB_PERSONAL_ACCESS_TOKEN: "",
    TEAIDE_REMOTE_GITHUB: vendor.token("github"),
    TEAIDE_REMOTE_SENTRY: vendor.oauth("sentry"),
  };
  const child = start(teaide, [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"], env });
  const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
  const events = () => {
    const log = join(project, ".teaide/log/events.jsonl");
    return existsSync(log) ? readFileSync(log, "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)) : [];
  };
  const errors = [];
  const context = await browser.newContext({ viewport: { width, height: phone ? 844 : 900 }, hasTouch: phone, isMobile: phone, deviceScaleFactor: phone ? 2 : 1 });
  const page = await context.newPage();
  page.on("pageerror", (error) => errors.push(String(error)));
  const settled = (fn, arg, timeout = 30000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
  const shoot = async (name) => shots && (await page.screenshot({ path: join(shots, `${name}-${width}.png`) }));
  const text = () => page.evaluate(() => document.body.innerText.replace(/\s+/g, " "));
  await page.goto(`${url}&workspace=home`, { timeout: 120000 });
  check(`${at} the home screen draws`, await page.locator('.wb-home [data-dock][aria-label^="Store"]:visible').first().waitFor({ timeout: 90000 }).then(() => true, () => false));

  const storeOpen = async () => {
    if (await page.locator("[data-start-home]:visible").count()) await page.locator("[data-start-home]:visible").first().click();
    else if (await page.locator(".hs-indicator:visible").count()) await page.locator(".hs-indicator:visible").first().click();
    await page.locator('[data-dock][aria-label^="Store"]:visible').first().click();
    return settled(() => !!document.querySelector("#store .store-row"), null, 30000);
  };
  const install = async (name) => {
    await page.locator('#store-page [data-store="install"]').click();
    const asked = await until(() => events().find((event) => event.kind === "consent.asked" && event.payload.call[0] === "app_install" && event.payload.call[1].app === name));
    const key = `consent:${asked.payload.consent}`;
    const review = page.locator(`${phone ? ".hs-island-held" : ".hs-banner"}[data-held="${key}"] [data-answer="Review"]`);
    for (let tries = 0; phone && tries < 4 && !(await review.count()); tries++) {
      await page.locator(".hs-island-line").click().catch(() => {});
      await page.waitForTimeout(800);
    }
    if (!(await review.count())) await shoot(`stuck-${name}`);
    await review.click();
    await page.locator('.hs-sheet [data-press="Install"]').click();
    return until(() => events().find((event) => event.kind === "app.installed" && event.payload.app === name));
  };
  const wall = /GITHUB_PERSONAL_ACCESS_TOKEN|SENTRY_|GitHubApp|SentryApp|Integrations/;

  check(`${at} the Store opens`, await storeOpen());
  await page.locator('#store .store-row[data-app="github"] .store-row-main').click();
  const sold = await settled(() => /Pull requests, reviews, Actions and issues/.test(document.querySelector("#store-page")?.innerText ?? ""));
  const github = await page.evaluate(() => ({
    text: document.querySelector("#store-page")?.innerText.replace(/\s+/g, " ") ?? "",
    asks: [...document.querySelectorAll("#store-page .ap-ask")].map((ask) => ask.innerText.replace(/\s+/g, " ")),
    facts: document.querySelectorAll("#store-page .ap-fact").length,
    shots: document.querySelectorAll("#store-page .ap-shot").length,
  }));
  check(
    `${at} GitHub's page sells it: its promise, verified by GitHub's official MCP server, its screens, three asks with what they reach, three facts`,
    sold &&
      /✓ Verified · GitHub’s official MCP server/.test(github.text) &&
      github.shots === 2 &&
      github.asks.length === 3 &&
      /Reads$/.test(github.asks[0]) &&
      /Asks you before it writes$/.test(github.asks[2]) &&
      github.facts === 3 &&
      !wall.test(github.text),
    JSON.stringify(github).slice(0, 700),
  );
  await shoot("page");

  const githubIn = await install("github");
  check(`${at} Allow installs GitHub`, !!githubIn);
  const onConnect = await settled(() => /Connect GitHub/.test(document.querySelector("#ap-connect-page")?.innerText ?? ""), null, 30000);
  const connect = await page.evaluate(() => ({
    title: document.querySelector(".hs-appbar")?.innerText ?? "",
    text: document.querySelector("#ap-connect-page")?.innerText.replace(/\s+/g, " ") ?? "",
    link: document.querySelector("#ap-open-site")?.getAttribute("href") ?? "",
    disabled: document.querySelector("#ap-connect")?.hasAttribute("disabled") ?? false,
  }));
  check(
    `${at} Install opens GitHub straight on Connect: two steps, github.com's token page with its permissions, what it will be able to do, Connect disabled`,
    onConnect &&
      /GitHub/.test(connect.title) &&
      !/GitHubApp/.test(connect.title) &&
      /Create a token on github\.com\. The permissions are already filled in\./.test(connect.text) &&
      /Open github\.com ↗/.test(connect.text) &&
      /Paste it here\./.test(connect.text) &&
      /GitHub will be able to/.test(connect.text) &&
      connect.link.startsWith("https://github.com/settings/personal-access-tokens/new?") &&
      /pull_requests=write/.test(connect.link) &&
      connect.disabled &&
      !wall.test(connect.text),
    JSON.stringify(connect).slice(0, 700),
  );
  await shoot("connect-token");
  await page.locator("#ap-token").fill("good-token");
  check(`${at} pasting a token enables Connect`, await settled(() => !document.querySelector("#ap-connect")?.hasAttribute("disabled"), null, 5000));
  await shoot("connect-token-filled");
  await page.locator("#ap-connect").click();
  const githubConnected = await settled(() => /GitHub is connected\./.test(document.querySelector("#ap-connected")?.innerText ?? ""), null, 60000);
  const kept = existsSync(join(config, "apps/github/secrets")) && readdirSync(join(config, "apps/github/secrets")).length > 0;
  check(
    `${at} Connect keeps the token in GitHub's folder, and GitHub opens connected, feeding Waiting for you, on its own screen`,
    githubConnected && kept && /Review requests and failed checks now arrive in Waiting for you\./.test(await text()) && (await page.locator('#ap-connected x-slot[surface="tab:doc:widget:GitHubApp"]').count()) === 1,
    (await text()).slice(0, 500),
  );
  const surface = '.wb-surface[data-surface="tab:doc:widget:GitHubApp"]';
  const drawn = await settled((at) => /pull requests/i.test(document.querySelector(at)?.innerText ?? "") && /#9\d/.test(document.querySelector(at)?.innerText ?? ""), surface, 90000);
  check(`${at} GitHub's own screen (GitHubKit) draws its pull requests beside the asks`, drawn, await page.evaluate((at) => document.querySelector(at)?.innerText.slice(0, 400) ?? "no surface", surface));
  await page.waitForTimeout(800);
  await shoot("connected");

  check(`${at} the Store opens again`, await storeOpen());
  await page.locator('#store .store-row[data-app="sentry"] .store-row-main').click();
  await settled(() => /Errors as they happen/.test(document.querySelector("#store-page")?.innerText ?? ""));
  const sentryIn = await install("sentry");
  check(`${at} Allow installs Sentry`, !!sentryIn);
  const oauth = await settled(() => (document.querySelector("#ap-connect")?.getAttribute("href") ?? "").includes("/authorize?"), null, 60000);
  const signIn = await page.evaluate(() => ({ text: document.querySelector("#ap-connect-page")?.innerText.replace(/\s+/g, " ") ?? "", href: document.querySelector("#ap-connect")?.getAttribute("href") ?? "" }));
  check(
    `${at} Install opens Sentry on one button, Sign in with Sentry, with what it will be able to do`,
    oauth && /Connect Sentry/.test(signIn.text) && /Sign in with Sentry/.test(signIn.text) && /Sentry will be able to/.test(signIn.text) && /Sentry opens in your browser\. The token it gives stays on this Mac\./.test(signIn.text) && !wall.test(signIn.text),
    JSON.stringify(signIn).slice(0, 600),
  );
  await shoot("connect-oauth");
  const popup = context.waitForEvent("page");
  await page.locator("#ap-connect").click();
  const waiting = await settled(() => /Finish signing in in your browser/.test(document.querySelector("#ap-connect-page")?.innerText ?? "") && !!document.querySelector("#ap-cancel"), null, 5000);
  check(`${at} pressing it waits for the browser, with Cancel`, waiting, (await text()).slice(0, 400));
  await shoot("connecting");
  const opened = await popup;
  await opened.waitForLoadState("load", { timeout: 30000 }).catch(() => {});
  const sentryConnected = await settled(() => /Sentry is connected\./.test(document.querySelector("#ap-connected")?.innerText ?? ""), null, 60000);
  const issues = await settled(() => document.querySelectorAll("#ap-first .ap-row").length > 0, null, 60000);
  const first = await page.evaluate(() => document.querySelector("#ap-first")?.innerText.replace(/\s+/g, " ") ?? "");
  check(
    `${at} the sign-in (PKCE) brings Sentry back connected, on its unresolved issues read through its server`,
    sentryConnected && issues && /Unresolved issues/.test(first) && vendor.signIns.some((asked) => asked.code_challenge_method === "S256"),
    first.slice(0, 400) || (await text()).slice(0, 400),
  );
  await page.waitForTimeout(500);
  await shoot("connected-sentry");
  await opened.close().catch(() => {});

  check(`${at} no page errors`, errors.length === 0, errors.join("; "));
  await context.close();
  stop(child);
  vendor.close();
};

for (const width of (process.env.CONNECT_WIDTHS ?? "1440,390").split(",").map(Number)) await journey(width);
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
