import { chromium } from "playwright-core";
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await (await browser.newContext()).newPage();
await page.goto(pathToFileURL(resolve("../canvas/index.html")).href);
await page.waitForSelector(".node");
await page.evaluate(() => {
  window.__log = [];
  window.__first = document.querySelector(".node");
  new MutationObserver((ms) => ms.forEach((m) => window.__log.push([Math.round(performance.now()), m.type, m.attributeName, m.target.nodeName, m.target.className || "", m.addedNodes.length, m.removedNodes.length]))).observe(document.body, { attributes: true, childList: true, subtree: true, characterData: true });
});
await page.waitForTimeout(3500);
const r = await page.evaluate(() => ({ log: window.__log.slice(0, 40), total: window.__log.length, same: window.__first === document.querySelector(".node"), firstClass: document.querySelector(".node").className, running: document.querySelectorAll(".node.running").length }));
console.log(JSON.stringify(r, null, 0));
await browser.close();
