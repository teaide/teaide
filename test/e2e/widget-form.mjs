// D90 on the sandbox core: a widget's form of one text input (test/e2e/widgets/Todo.elm, as run 3's TodoMvc built it)
// submits on Enter, and the field is empty after each submit, by Enter or by the button, so the next task is not
// appended to the last one. At 1440, 390 and 320 the form fits the screen and passes the geometry probe. Every page
// shares one widget model, so each width adds to the same list.
// Usage: node widget-form.mjs [build dir]
import { chromium } from "playwright-core";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { probe } from "./geometry-probe.mjs";
import { mkdtempSync, mkdirSync, copyFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const build = resolve(process.argv[2] ?? join(here, "../../_build/default"));
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const project = mkdtempSync(join(tmpdir(), "teaide-widget-form-"));
mkdirSync(join(project, "widgets"));
copyFileSync(join(here, "widgets", "Todo.elm"), join(project, "widgets", "Todo.elm"));
const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
const url = await new Promise((found) => createInterface({ input: child.stdout }).once("line", found));
const browser = await chromium.launch({ channel: "chrome", headless: true });

for (const width of [1440, 390, 320]) {
  const page = await browser.newPage({ viewport: { width, height: 900 } });
  const screen = width >= 672 ? "#screen" : "#mobile-place";
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(chrome.address(url));
  if (width >= 672) {
    await chrome.drawn(page);
    await chrome.until(page, () => chrome.offers(page, "Todo"), 60000).catch(() => null);
    await chrome.go(page, "Todo");
  } else {
    const link = page.locator("cds-side-nav-link", { hasText: "Todo" }).first();
    for (let tries = 0; tries < 30 && !(await link.isVisible()); tries++) {
      if (await page.locator("#trust-folder[open]").count()) await page.locator("#trust-folder-grant").click();
      await page.locator("cds-header-menu-button").first().click({ timeout: 60000 });
      await page.waitForTimeout(1000);
    }
    await link.click();
  }
  const field = page.locator(`${screen} cds-text-input[data-typed] input`);
  const shown = await field.waitFor({ timeout: 30000 }).then(() => true, () => false);
  check(`${width}: the todo form shows`, shown);
  if (!shown) {
    await page.close();
    continue;
  }
  const tasks = () => page.evaluate((screen) => /tasks: (.*)/.exec(document.querySelector(screen)?.innerText ?? "")?.[1]?.trim() ?? "", screen);
  const value = () => field.inputValue();
  const settled = (fn, arg, timeout = 8000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
  const listed = (text) => settled(([screen, text]) => /tasks: (.*)/.exec(document.querySelector(screen)?.innerText ?? "")?.[1]?.trim() === text, [screen, text]);

  const before = await tasks();
  const after = (...added) => [before, ...added].filter(Boolean).join(" | ");
  await field.click();
  await page.keyboard.type("Buy milk");
  await page.keyboard.press("Enter");
  check(`${width}: Enter in the form's field submits it`, await listed(after("Buy milk")), await tasks());
  check(`${width}: the field is empty after Enter`, (await value()) === "", await value());
  await page.keyboard.type("Call mum");
  await page.locator(`${screen} cds-form cds-button`).click();
  check(`${width}: the next task is its own, not appended to the last`, await listed(after("Buy milk", "Call mum")), await tasks());
  check(`${width}: the field is empty after the button`, (await value()) === "", await value());

  const box = await page.evaluate((screen) => {
    const form = document.querySelector(`${screen} cds-form`).getBoundingClientRect();
    return { left: form.left, right: form.right, inner: innerWidth, sideways: document.scrollingElement.scrollWidth > innerWidth };
  }, screen);
  check(`${width}: the form fits the screen`, box.left >= 0 && box.right <= box.inner && !box.sideways, JSON.stringify(box));
  const found = await page.evaluate(probe, { pane: screen, inset: width < 672 ? 16 : 0, top: 0 });
  const all = ["words", "clipped", "sideways", "fields"].flatMap((kind) => found[kind].map((finding) => `${kind}: ${finding}`));
  check(`${width}: the todo screen passes the geometry probe`, found.panes > 0 && all.length === 0, all.slice(0, 4).join("; "));
  check(`${width}: no page errors`, errors.length === 0, errors.join(" | "));
  await page.close();
}

await browser.close();
process.kill(-child.pid, "SIGTERM");
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} checks passed`);
process.exit(failed.length === 0 ? 0 : 1);
