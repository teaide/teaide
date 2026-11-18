import { chromium } from "playwright-core";
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2 })).newPage();
await page.goto(pathToFileURL(resolve("../canvas/index.html")).href);
await page.waitForSelector(".node");
await page.evaluate(() => {
  window.__loaf = []; window.__ticks = [];
  new PerformanceObserver((l) => l.getEntries().forEach((e) => window.__loaf.push([Math.round(e.startTime), Math.round(e.duration), Math.round(e.blockingDuration)]))).observe({ type: "long-animation-frame", buffered: true });
  new MutationObserver((ms) => { const t = performance.now(); window.__ticks.push(Math.round(t)); }).observe(document.querySelector(".nodes"), { attributes: true, subtree: true, attributeFilter: ["class"] });
});
await page.waitForTimeout(8000);
const r = await page.evaluate(() => ({ loaf: window.__loaf, ticks: [...new Set(window.__ticks)] }));
console.log("long animation frames [start, dur, blocking]:", JSON.stringify(r.loaf));
console.log("tick timestamps:", JSON.stringify(r.ticks));
await browser.close();
