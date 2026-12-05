// The Classic IDE's workbench at any width (docs/design/DESIGN.md "Narrow workbench"): forced with
// arrangement=workbench at 320, 390, 768, 1024, 1440 and 1920 px. Under 770 px (its least widths) the frame shows one region at a time, the one the
// switcher above it puts in front, at the frame's whole width; the header and the status bar keep what fits. At every
// width nothing runs past the screen, and each view in front passes the geometry probe. Wide, the editor area is at least
// as wide as the widest dock before the person sizes them (core/layout/geometry/split.ml). At 320 and 390 each region is
// put in front from the switcher, a rail item brings the left dock to front, and a file opened from the Explorer brings
// the editor area.
// Usage: node narrow.mjs [build dir] [screenshots dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import { probe } from "./geometry-probe.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
if (shots) mkdirSync(shots, { recursive: true });
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-narrow-"));
const git = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
git("init", "-q", "-b", "main");
git("config", "user.name", "Tester");
git("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# Report\n\nExports the monthly report as CSV.\n");
mkdirSync(join(project, "src"));
writeFileSync(join(project, "src/report.ml"), "let rows = [ (\"January\", 12); (\"February\", 9) ]\n");
git("add", "-A");
git("commit", "-qm", "Start");
mkdirSync(join(project, ".teaide"), { recursive: true });
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/arranging.json") }));

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("uncaughtException", (error) => {
  console.error(error);
  child.kill("SIGTERM");
  process.exit(1);
});
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
const address = new URL(url);
address.searchParams.set("workspace", "classic-ide");
address.searchParams.set("layout", "Code");
address.searchParams.set("arrangement", "workbench");
const browser = await chromium.launch({ channel: "chrome", headless: true });

const frames = (page) => page.evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))));
const settled = (page, fn, arg, timeout = 10000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const kinds = ["inset", "edge", "words", "rhythm", "clipped", "gaps", "fields", "sideways"];
const measure = async (page, label, selector) => {
  await page.mouse.move(2, 2);
  await frames(page);
  const found = await page.evaluate(probe, { pane: selector, inset: 16, top: 8 });
  const all = kinds.flatMap((kind) => found[kind].map((finding) => `${kind}: ${finding}`));
  check(`${label}: passes the geometry probe`, found.panes > 0 && all.length === 0, found.panes === 0 ? `no pane ${selector}` : all.slice(0, 6).join("; "));
};
// What runs past the screen: the page scrolled sideways, or a header item, status item, pane or view past an edge.
const held = (page) =>
  page.evaluate(() => {
    const past = [];
    if (document.documentElement.scrollWidth > innerWidth) past.push(`the page is ${document.documentElement.scrollWidth} px wide`);
    for (const element of document.querySelectorAll("cds-header > *, .wb-status-side > *, cds-content-switcher[data-fronts], main.ui-ide [data-region], .wb-pane, .wb-layer > .wb-view[data-placed='here']")) {
      if (!element.checkVisibility()) continue;
      const box = element.getBoundingClientRect();
      if (box.width > 0 && (box.left < -0.5 || box.right > innerWidth + 0.5)) past.push(`${element.localName}.${[...element.classList].join(".")}${element.dataset.pane ?? element.dataset.region ? `[${element.dataset.pane ?? element.dataset.region}]` : ""}${element.dataset.view ? `[${element.dataset.view}]` : ""} ${Math.round(box.left)}..${Math.round(box.right)}`);
    }
    return past;
  });
const front = (page) =>
  page.evaluate(() => {
    const visible = [...document.querySelectorAll('main.ui-ide [data-region], cds-resizer-grid[data-split="center"] > cds-resizer-panel > .wb-pane')].filter((pane) => pane.getBoundingClientRect().width > 0 && pane.getBoundingClientRect().height > 0 && pane.checkVisibility());
    const frame = document.querySelector(".ui-ide-grid, .ui-ide-split").getBoundingClientRect();
    return { panes: visible.map((pane) => pane.dataset.region ?? pane.dataset.pane), whole: visible.every((pane) => Math.abs(pane.getBoundingClientRect().width - frame.width) <= 1), picked: document.querySelector("cds-content-switcher[data-fronts] cds-content-switcher-item[selected]")?.dataset.front ?? null };
  });
const shown = (page) => page.evaluate(() => [...document.querySelectorAll(".wb-layer > .wb-view[data-placed='here']")].filter((view) => view.checkVisibility() && view.getBoundingClientRect().width > 40).map((view) => view.dataset.view));

for (const width of [320, 390, 768, 1024, 1440, 1920]) {
  const page = await browser.newPage({ viewport: { width, height: 844 } });
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address.toString());
  await page.waitForSelector("#rail", { state: "attached", timeout: 120000 });
  await settled(page, () => document.querySelectorAll(".wb-view[data-view='explorer'] .cds--tree-node, .wb-view[data-view='explorer'] cds-tree-node").length > 0, null, 20000);
  await frames(page);
  const narrow = width < 770;
  check(`${width}: the frame is ${narrow ? "narrow" : "wide"}`, (await page.getAttribute(".wb", "data-span")) === (narrow ? "narrow" : "wide"));
  const past = await held(page);
  check(`${width}: nothing runs past the screen`, past.length === 0, past.join("; "));
  if (shots) await page.screenshot({ path: join(shots, `narrow-${width}.png`) });
  if (!narrow) {
    const wide = await front(page);
    check(`${width}: the docks stand beside the editor area, with no switcher`, wide.panes.length >= 3 && !(await page.$("cds-content-switcher[data-fronts]")), JSON.stringify(wide));
    const widths = await page.evaluate(() => Object.fromEntries([...document.querySelectorAll("main.ui-ide [data-region]")].filter((pane) => pane.getBoundingClientRect().width > 0).map((pane) => [pane.dataset.region, Math.round(pane.getBoundingClientRect().width)])));
    const docks = Object.entries(widths).filter(([pane]) => pane !== "center").map(([, size]) => size);
    check(`${width}: the editor area is at least as wide as the widest dock`, (widths.center ?? 0) + docks.length >= Math.max(0, ...docks), JSON.stringify(widths));
    for (const view of await shown(page)) await measure(page, `${width}, ${view}`, `.wb-layer > .wb-view[data-view="${view}"][data-placed="here"]`);
  } else {
    const first = await front(page);
    check(`${width}: one region shows, the editor area, at the frame's width`, first.picked === "editors" && first.panes.join() === "center,editors" && first.whole, JSON.stringify(first));
    const regions = await page.evaluate(() => [...document.querySelectorAll("cds-content-switcher[data-fronts] cds-content-switcher-item")].map((item) => ({ front: item.dataset.front, title: item.textContent.trim() })));
    check(`${width}: the switcher offers each region shown, by its view's name`, regions.map((region) => region.front).join() === "left,editors,bottom,right" && regions.every((region) => region.title.length > 0), JSON.stringify(regions));
    for (const { front: key, title } of regions) {
      await page.locator(`cds-content-switcher[data-fronts] cds-content-switcher-item[data-front="${key}"]`).click();
      const wanted = { left: "left", editors: "center", bottom: "center", right: "right" }[key];
      const now = (await settled(page, (key) => document.querySelector("cds-content-switcher[data-fronts] cds-content-switcher-item[selected]")?.dataset.front === key, key, 5000)) && (await front(page));
      check(`${width}: ${title} comes to front alone, at the frame's width`, !!now && now.panes[0] === wanted && now.whole && (key !== "bottom" || now.panes.join() === "center,bottom"), JSON.stringify(now));
      await frames(page);
      const after = await held(page);
      check(`${width}: with ${title} in front nothing runs past the screen`, after.length === 0, after.join("; "));
      for (const view of await shown(page)) await measure(page, `${width}, ${title} in front, ${view}`, `.wb-layer > .wb-view[data-view="${view}"][data-placed="here"]`);
      if (shots) await page.screenshot({ path: join(shots, `narrow-${width}-${key}.png`) });
    }
    const rail = async (view) => {
      if (await page.locator(`#rail cds-side-nav-link[data-view="${view}"]`).isVisible()) {
        await page.locator(`#rail cds-side-nav-link[data-view="${view}"]`).click();
        await page.mouse.move(width / 2, 450);
        await settled(page, () => !document.querySelector("#rail[expanded]"), null, 2000);
        return;
      }
      await page.locator("cds-header-menu-button").click();
      await page.locator(`#rail cds-side-nav-link[data-view="${view}"]`).click();
      await settled(page, () => !!document.querySelector("#rail[expanded]"), null, 2000);
      if (await page.$("#rail[expanded]")) await page.locator("cds-header-menu-button").click();
      await page.mouse.move(width / 2, 450);
      await settled(page, () => !document.querySelector("#rail[expanded]"), null, 2000);
    };
    await rail("search");
    check(`${width}: a rail item brings the left dock to front with its view`, await settled(page, () => document.querySelector("cds-content-switcher[data-fronts] cds-content-switcher-item[selected]")?.dataset.front === "left" && !!document.querySelector(".wb-view[data-view='search'][data-placed='here']")?.checkVisibility()));
    await rail("explorer");
    await settled(page, () => !!document.querySelector(".wb-view[data-view='explorer'][data-placed='here']")?.checkVisibility());
    await page.locator(".wb-view[data-view='explorer']").getByText("README.md").first().click();
    check(`${width}: a file opened from the Explorer brings the editor area to front`, await settled(page, () => document.querySelector("cds-content-switcher[data-fronts] cds-content-switcher-item[selected]")?.dataset.front === "editors" && /monthly report/.test(document.querySelector(".wb-layer .cm-content")?.textContent ?? ""), null, 10000));
    const opened = await held(page);
    check(`${width}: with the file open nothing runs past the screen`, opened.length === 0, opened.join("; "));
    if (shots) await page.screenshot({ path: join(shots, `narrow-${width}-file.png`) });
  }
  check(`${width}: no page errors`, errors.length === 0, errors.join(" | "));
  await page.close();
}

// The canvas layouts at 390: the Agents and Diff canvases in front, then each other region.
for (const layout of ["Agents", "Diff"]) {
  const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  const canvas = new URL(address);
  canvas.searchParams.set("layout", layout);
  await page.goto(canvas.toString());
  await page.waitForSelector("cds-content-switcher[data-fronts]", { timeout: 120000 });
  await frames(page);
  const regions = await page.evaluate(() => [...document.querySelectorAll("cds-content-switcher[data-fronts] cds-content-switcher-item")].map((item) => ({ front: item.dataset.front, title: item.textContent.trim() })));
  check(`390, ${layout}: the canvas is in front, the other regions offered`, (await front(page)).picked === "editors" && regions.length >= 2, JSON.stringify(regions));
  for (const { front: key, title } of regions) {
    await page.locator(`cds-content-switcher[data-fronts] cds-content-switcher-item[data-front="${key}"]`).click();
    await settled(page, (key) => document.querySelector("cds-content-switcher[data-fronts] cds-content-switcher-item[selected]")?.dataset.front === key, key, 5000);
    await frames(page);
    const past = await held(page);
    check(`390, ${layout}, ${title} in front: nothing runs past the screen`, past.length === 0, past.join("; "));
    for (const view of await shown(page)) await measure(page, `390, ${layout}, ${title} in front, ${view}`, `.wb-layer > .wb-view[data-view="${view}"][data-placed="here"]`);
    if (shots) await page.screenshot({ path: join(shots, `narrow-390-${layout}-${key}.png`) });
  }
  check(`390, ${layout}: no page errors`, errors.length === 0, errors.join(" | "));
  await page.close();
}

await browser.close();
child.kill("SIGTERM");
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
