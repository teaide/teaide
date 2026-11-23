import { chromium } from "playwright-core";
import { readFileSync } from "node:fs";
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
await page.setContent(`<textarea id="t"></textarea><script>${readFileSync(new URL("../../shell/www/leader.js", import.meta.url), "utf8")}</script>`);
await page.evaluate(() => {
  window.got = [];
  const leader = document.createElement("x-leader");
  leader.chord = { key: ";", mod: true, shift: false, alt: false };
  leader.repeating = ["arrowleft", "arrowright", "arrowup", "arrowdown"];
  for (const name of ["leader-armed", "leader-key", "leader-done"]) leader.addEventListener(name, (event) => window.got.push(name + (event.detail ? JSON.stringify(event.detail) : "")));
  document.body.append(leader);
  document.querySelector("#t").focus();
});
await page.keyboard.press("Meta+Semicolon");
await page.keyboard.press("Alt+ArrowRight");
await page.keyboard.press("Alt+ArrowRight");
console.log(await page.evaluate(() => window.got.join("\n")), JSON.stringify(await page.evaluate(() => document.querySelector("#t").value)));
await browser.close();
