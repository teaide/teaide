// A project nothing has run from yet: opening the home screen and the Editor asks nothing; opening what needs its code
// (a widget over the tests server, the terminal) asks at once on the system sheet, at every width. Not now closes the
// sheet, and a key in the terminal asks again; Allow opens the same terminal and draws the widget, with no reload.
// Usage: node trust.mjs [build dir] [screenshots dir].
import "./lifetime.mjs";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, realpathSync, writeFileSync } from "node:fs";
import { createInterface } from "node:readline";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { chromium } from "playwright-core";

process.env.TEAIDE_TRUST = "ask";
const { start } = await import("./harness.mjs");
const build = resolve(process.argv[2] ?? "../../_build/default");
const screenshots = process.argv[3];
const project = realpathSync(mkdtempSync(join(tmpdir(), "teaide-untrusted-")));
writeFileSync(join(project, "README.md"), "# Untrusted\n");
execFileSync("sh", ["-c", "git init -q -b main && git add . && git -c user.name=T -c user.email=t@example.com commit -qm Start"], { cwd: project });

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", resolve("../../packs")], { stdio: ["ignore", "pipe", "ignore"] });
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice(8))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
page.setDefaultTimeout(15000);
const shot = (name) => screenshots && page.screenshot({ path: join(screenshots, name + ".png") });
const sheet = page.getByRole("dialog", { name: /^Let TeaIDE run code from teaide-untrusted-/ });
const open = async (key) => {
  await page.goto(url);
  await page.locator(`[data-dock="${key}"]:visible, .hs-cell:has([data-widget="${key}"]):visible`).first().click();
};
const typed = () => page.locator(".xterm-rows").first().innerText();
const shows = async (what, probe) => {
  for (const end = Date.now() + 20000; ; await page.waitForTimeout(100)) {
    if (await probe()) return console.log("ok   " + what);
    assert(Date.now() < end, what);
  }
};

await page.goto(url);
await page.locator('[data-dock="view:terminal"]:visible').first().waitFor();
await page.waitForTimeout(2500);
assert.equal(await sheet.count(), 0, "the home screen asks nothing");
await page.locator('[data-dock="view:explorer"]:visible').first().click();
await page.waitForTimeout(2000);
assert.equal(await sheet.count(), 0, "the Editor asks nothing");
console.log("ok   the home screen and the Editor ask nothing");
await page.goto(url);
const tile = page.locator('.hs-cell:has([data-widget="view:tests"]):visible').first();
await shows("the tile on Home says what it waits for", async () => (await tile.innerText()).includes("Waiting for your OK"));
await shot("trust-home-1440");

await open("view:tests");
await sheet.waitFor();
await shot("trust-widget-1440");
await sheet.getByRole("button", { name: "Not now" }).click();
await sheet.waitFor({ state: "detached" });
console.log("ok   a widget that needs the project's code asks when it opens");

await open("view:terminal");
await sheet.waitFor();
await shot("trust-1440");
await page.setViewportSize({ width: 390, height: 844 });
await page.waitForTimeout(400);
assert(await sheet.getByRole("button", { name: /^Allow running code in / }).isVisible(), "Allow is on the narrow screen");
await shot("trust-390");
await page.setViewportSize({ width: 1440, height: 900 });
await page.keyboard.press("Escape");
await sheet.waitFor({ state: "detached" });
await page.locator(".xterm-helper-textarea").first().focus();
await page.keyboard.press("a");
await sheet.waitFor();
console.log("ok   the terminal asks, and a key asks again after Not now");

await sheet.getByRole("button", { name: /^Allow running code in / }).click();
await sheet.waitFor({ state: "detached" });
await shows("the same terminal opens once allowed", async () => (await page.locator("cds-tab").first().innerText()).trim() !== "Terminal");
await page.locator(".xterm-helper-textarea").first().focus();
await page.keyboard.type("echo $((40 + 2))-opened\n");
await shows("it runs a command", async () => (await typed()).includes("42-opened"));
await shot("trust-allowed");
await open("view:tests");
await shows("the widget draws", async () => !(await page.locator("body").innerText()).includes("Waiting for your OK"));
assert.equal(await sheet.count(), 0, "nothing asks twice");
await page.goto(url);
await shows("the tile on Home shows the tests once allowed", async () => /No test run yet|passed/.test(await tile.innerText()));
await shot("trust-widget-allowed");
await browser.close();
process.exit(0);
