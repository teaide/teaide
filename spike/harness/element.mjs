import { chromium } from "playwright-core";
import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { resolve, extname } from "node:path";

const root = resolve(process.argv[2] ?? "../element");
const types = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".css": "text/css", ".woff2": "font/woff2" };
const server = createServer(async (req, res) => {
  try {
    const path = resolve(root, "." + new URL(req.url, "http://x").pathname);
    if (!path.startsWith(root)) throw new Error("outside");
    const body = await readFile(path);
    res.writeHead(200, { "content-type": types[extname(path)] ?? "application/octet-stream" });
    res.end(body);
  } catch {
    res.writeHead(404);
    res.end();
  }
});
await new Promise((r) => server.listen(0, "127.0.0.1", r));
const base = `http://127.0.0.1:${server.address().port}/index.html`;

const browser = await chromium.launch({ channel: "chrome", headless: true });

const run = async (mode) => {
  const page = await browser.newPage({ viewport: { width: 1200, height: 900 } });
  const errors = [];
  page.on("pageerror", (e) => errors.push(String(e)));
  page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
  await page.goto(base + (mode === "late" ? "?late" : ""));
  await page.waitForFunction(() => window.ready && customElements.get("x-diff") && document.querySelector("x-diff .cm-merge-b"));
  await page.waitForTimeout(200);
  const checks = {};
  const probe = () =>
    page.evaluate(() => {
      const diff = document.querySelector("x-diff");
      return {
        same: diff.__mark === 1,
        sets: window.__sets,
        b: diff.querySelector(".cm-merge-b .cm-content")?.textContent ?? "",
        scroll: diff.scrollTop,
        tick: document.querySelector("#tick").textContent,
      };
    });
  await page.evaluate(() => {
    const diff = document.querySelector("x-diff");
    diff.__mark = 1;
    document.querySelector("wa-button").__mark = 1;
    document.querySelector("wa-dialog").__mark = 1;
    window.__sets = 0;
    const proto = Object.getPrototypeOf(diff);
    const d = Object.getOwnPropertyDescriptor(proto, "doc");
    Object.defineProperty(diff, "doc", { configurable: true, get: d.get, set(v) { window.__sets += 1; d.set.call(this, v); } });
    diff.scrollTop = 120;
  });
  const start = await probe();
  checks["content shown (prop set before/after upgrade)"] = start.b.includes("compute 34");
  await page.waitForTimeout(1500);
  const afterTicks = await probe();
  checks["x-diff not recreated over 15 sibling ticks"] = afterTicks.same && afterTicks.tick !== start.tick;
  checks["doc property not re-set while unchanged"] = afterTicks.sets === 0;
  checks["scroll kept across ticks"] = afterTicks.scroll === start.scroll && start.scroll > 0;
  await page.click("#next");
  await page.waitForTimeout(100);
  const afterNext = await probe();
  checks["new doc via property, same element"] = afterNext.same && afterNext.sets === 1 && afterNext.b.includes("compute 51");
  checks["scroll kept across doc update"] = afterNext.scroll > 0;
  await page.locator(".x-diff-accept").first().dispatchEvent("mousedown");
  await page.waitForTimeout(100);
  checks["hunk-accept event reaches update"] = (await page.textContent("#accepted")).includes("0");
  checks["accept did not revert the doc"] = (await probe()).b.includes("compute 51");
  await page.click("wa-button#open");
  await page.waitForTimeout(400);
  const opened = await page.evaluate(() => {
    const dialog = document.querySelector("wa-dialog");
    return { open: dialog.open, native: dialog.shadowRoot?.querySelector("dialog")?.open, mark: dialog.__mark, button: document.querySelector("wa-button").__mark, text: dialog.textContent };
  });
  checks["wa-button click reaches update, element kept"] = opened.button === 1 && (await page.textContent("wa-button")).includes("1");
  checks["wa-dialog opens via property"] = opened.open === true && opened.native === true && opened.mark === 1;
  await page.waitForTimeout(500);
  const ticking = await page.evaluate(() => document.querySelector("wa-dialog").textContent);
  checks["dialog content keeps updating while open"] = ticking !== opened.text;
  await page.keyboard.press("Escape");
  await page.waitForTimeout(600);
  const closed = await page.evaluate(() => ({ open: document.querySelector("wa-dialog").open }));
  checks["Escape → wa-after-hide → model Hidden → open=false"] = closed.open === false;
  await page.click("wa-button#open");
  await page.waitForTimeout(400);
  checks["dialog re-opens after user close"] = await page.evaluate(() => document.querySelector("wa-dialog").open === true);
  await page.close();
  return { mode, checks, errors };
};

for (const mode of ["normal", "late"]) {
  const { checks, errors } = await run(mode);
  console.log(`\n== ${mode}: elements ${mode === "late" ? "defined 300 ms after app init" : "defined before app init"}`);
  for (const [k, v] of Object.entries(checks)) console.log(`${v ? "PASS" : "FAIL"}  ${k}`);
  if (errors.length) console.log("errors:", errors);
}
await browser.close();
server.close();
