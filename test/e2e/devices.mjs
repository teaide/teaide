// Your devices (board L, People.dc.html) on the Home workspace, against a local cloud server: Home's top line says
// Sign in; the sheet signs in by name (another name is refused in plain words, the server keeps one account); then
// the name opens Your devices with this computer and the iPhone enrolled before; Add a device shows a one-time code
// with its countdown; Revoke asks in the row and the iPhone leaves the list; Sign out brings Sign in back. Screenshots
// of the sheet at 1440 and 390 when a folder is given. No page errors.
// Usage: node devices.mjs [build dir] [screenshots dir].
import { chromium } from "playwright-core";
import { execFileSync, spawnSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { hostname, tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const teaide = join(build, "core/bin/main.exe");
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

const scratch = mkdtempSync(join(tmpdir(), "teaide-devices-"));
const port = 20000 + Math.floor(Math.random() * 20000);
const cloud = `http://127.0.0.1:${port}`;
const serverOut = { text: "" };
const server = start(join(build, "cloud/server/main.exe"), ["--port", String(port), "--db", join(scratch, "cloud.sqlite")], { stdio: ["ignore", "pipe", "pipe"] });
server.stdout.on("data", (chunk) => (serverOut.text += chunk));
for (let tries = 0; tries < 75 && !serverOut.text.includes(cloud); tries++) await sleep(200);
check("the cloud server starts", serverOut.text.includes(cloud), serverOut.text);

const phone = join(scratch, "iphone");
mkdirSync(phone);
const enrolled = spawnSync(teaide, ["cloud", "login", "--name", "Gleb", "--server", cloud, "--device", "iPhone"], { env: { ...process.env, TEAIDE_CONFIG: phone }, encoding: "utf8", timeout: 30000 });
check("an iPhone signs in first and makes the one account", enrolled.status === 0, enrolled.stderr + enrolled.stdout);

const project = join(scratch, "project");
mkdirSync(project);
execFileSync("git", ["init", "-q", project]);
writeFileSync(join(project, "README.md"), "# devices\n");
const config = join(scratch, "config");
mkdirSync(config);
const child = start(teaide, [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_CONFIG: config, TEAIDE_CLOUD: cloud, TEAIDE_ORIGIN: "https://devices-test.example.ts.net" },
});
process.on("exit", () => child.kill());
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(`${e}`));
const settled = (fn, arg, timeout = 20000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shoot = async (name) => {
  if (shots) {
    mkdirSync(shots, { recursive: true });
    await page.screenshot({ path: join(shots, `${name}.png`) });
  }
};
const account = () => page.locator("[data-account]");
const sheet = () => page.locator(".hs-sheet-blocks[role=dialog]");
const press = (label) => sheet().locator(`[data-press="${label}"]`).first().click();
const computer = hostname().split(".")[0];

await page.goto(`${url}&workspace=home`);
check("Home's top line says Sign in", await settled(() => document.querySelector("[data-account]")?.textContent.trim() === "Sign in", null, 60000));
await account().click();
check("Sign in opens the sheet Sign in to TeaIDE with a name field", await settled(() => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent === "Sign in to TeaIDE" && !!document.querySelector(".hs-entry-input")));
await shoot("signin-1440");
await page.locator(".hs-entry-input").fill("Mallory");
await page.locator(".hs-entry-input").press("Enter");
check(
  "another name is refused in plain words: the cloud keeps one account",
  await settled(() => /already has its one account/.test(document.querySelector(".hs-sheet-blocks .hs-obstacle")?.textContent ?? "")),
);
await page.locator(".hs-entry-input").fill("Gleb");
await page.locator(".hs-entry-input").press("Enter");
check("signed in, the top line shows the face and the name", await settled(() => document.querySelector("[data-account]")?.textContent.trim() === "GGleb" && !!document.querySelector("[data-account] .hs-face")));
check("the sheet becomes Your devices", await settled(() => document.querySelector(".hs-sheet-blocks .hs-sheet-heading")?.textContent === "Your devices"));
check(
  "the sheet lists this computer as This device, and the iPhone",
  await settled(
    (name) => {
      const rows = [...document.querySelectorAll(".hs-sheet-blocks .hs-row")].map((row) => row.textContent);
      return rows.some((row) => row.startsWith(name) && row.includes("This device")) && rows.some((row) => row.startsWith("iPhone"));
    },
    computer,
  ),
);
check("the reach says Over Tailscale", await settled(() => /Over Tailscale/.test(document.querySelector(".hs-sheet-blocks .hs-fact")?.textContent ?? "")));
await shoot("devices-1440");
await press("Add another device");
check(
  "Add a device shows a one-time code with its countdown",
  await settled(() => /^[0-9A-Z]{4}-[0-9A-Z]{4}$/.test(document.querySelector(".hs-scan-code")?.textContent ?? "") && /Works once, for [0-9]:[0-9]{2}\./.test(document.querySelector(".hs-scan .hs-helper")?.textContent ?? "")),
);
const before = await page.locator(".hs-scan .hs-helper").textContent();
await sleep(2500);
check("the countdown runs", (await page.locator(".hs-scan .hs-helper").textContent()) !== before, before);
await shoot("code-1440");
const measured = await page.evaluate(() => {
  const sheet = document.querySelector(".hs-sheet-blocks[role=dialog]");
  const size = (node) => {
    const box = node.getBoundingClientRect();
    return [Math.round(box.width), Math.round(box.height)];
  };
  return {
    sheet: size(sheet)[0],
    gap: getComputedStyle(sheet).rowGap,
    heading: ((style) => `${style.fontSize} / ${style.lineHeight}`)(getComputedStyle(sheet.querySelector(".hs-sheet-heading"))),
    rows: [...sheet.querySelectorAll(".hs-row")].map((row) => size(row)[1]),
    qr: size(sheet.querySelector(".hs-scan-image")),
    code: getComputedStyle(sheet.querySelector(".hs-scan-code")).font,
    account: size(document.querySelector("[data-account]"))[1],
    face: getComputedStyle(document.querySelector("[data-account] .hs-face")).backgroundColor,
  };
});
check(
  "the sheet measures as board L: 560 wide, blocks 20 apart, rows of 56, a 168 QR, the code in Plex Mono 600 24/32, a 32 px account button",
  measured.sheet === 560 && measured.gap === "20px" && /20px \/ 28px/.test(measured.heading) && measured.rows.every((height) => height >= 55 && height <= 57) && measured.qr.join() === "168,168" && /600 24px \/ 32px "IBM Plex Mono"/.test(measured.code) && measured.account === 32 && measured.face === "rgb(190, 149, 255)",
  JSON.stringify(measured),
);
check("no event went astray", !(await page.evaluate(() => /did not take the event/.test(document.body.textContent))));
await page.setViewportSize({ width: 390, height: 844 });
await sleep(400);
await shoot("code-390");
const fits = await page.evaluate(() => {
  const box = document.querySelector(".hs-sheet-blocks").getBoundingClientRect();
  return box.left >= 0 && box.right <= window.innerWidth + 0.5 && [...document.querySelectorAll(".hs-sheet-blocks *")].every((node) => node.getBoundingClientRect().right <= window.innerWidth + 0.5);
});
check("at 390 the sheet is a bottom sheet inside the window", fits);
await page.setViewportSize({ width: 1440, height: 900 });
await page.locator('.hs-row[data-row="iPhone"] [data-press="Revoke"]').click();
check("Revoke asks in the row first", await settled(() => !!document.querySelector('.hs-row-confirm[data-row="Revoke iPhone?"]')));
await shoot("revoke-1440");
await page.locator('.hs-row-confirm [data-press="Revoke"]').click();
check("the revoked iPhone leaves the list", await settled(() => ![...document.querySelectorAll(".hs-sheet-blocks .hs-row")].some((row) => row.textContent.startsWith("iPhone"))));
await press("Sign out");
check("Sign out brings Sign in back", await settled(() => document.querySelector("[data-account]")?.textContent.trim() === "Sign in"));
check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
