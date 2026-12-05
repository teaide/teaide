import { chromium } from "playwright-core";
import { createInterface } from "node:readline";
import { mkdirSync, readdirSync, writeFileSync } from "node:fs";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { probe } from "./geometry-probe.mjs";

// The insets and edges of docs/design/DESIGN.md §4, measured on every widget in the hosts a person sees it in
// (geometry-probe.mjs says what is measured): on the demo of Step 1 (every demo widget), or Step 2 with
// TEAIDE_LAYOUT_STEP=2 (the Dream widgets).
//   classic-ide (the default) the Agents, Diff and Chat only canvases; then, in the Code layout, every widget as an
//               editor tab; a sample in the left dock, the right dock and the bottom
//               panel (a person layer, Geometry.elm, places three of them in each of its layouts "Geometry 1", "2"…);
//               the pack's own views; every widget as a card of the gallery document
//   builtin     every widget as a card of the Widgets screen, every screen
//   tiled       the pack's tiles on each workspace, and a sample of widgets opened as tiles of the Screens workspace
//   tiles       the start screen's live tiles, the apps of the pack's views, and a sample of widgets opened full screen
//   mobile      (TEAIDE_LAYOUT_MOBILE=1) a sample of the Widgets page's cards and every page, at 390 px
// Usage: node geometry.mjs [shots-dir]; TEAIDE_WORKSPACE picks the chrome, GEOMETRY_THEME=g10 the light theme,
// GEOMETRY_ONLY=<host,...> a subset of hosts, GEOMETRY_WIDGETS=<n> at most n widgets as tabs (a sample, for a quick
// run); TEAIDE_LAYOUT_URL=<url> checks a demo already running, without the docks' sample.
// With a shots dir, each measured pane's top-left corner is shot at 2x (960 × 600 at most, as a review of an edge needs
// it), and again with an overlay drawn from the DOM: the inset and the top as dashed guides, each finding's box numbered.
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const shots = process.argv[2];
const mobile = process.env.TEAIDE_LAYOUT_MOBILE === "1";
const theme = process.env.GEOMETRY_THEME === "g10" ? "g10" : "g100";
const step = process.env.TEAIDE_LAYOUT_STEP === "2" ? 2 : 1;
const only = (process.env.GEOMETRY_ONLY ?? "").split(",").filter(Boolean);
const wanted = (host) => only.length === 0 || only.includes(host);
const limit = Number(process.env.GEOMETRY_WIDGETS ?? "0") || Infinity;
const mode = mobile ? "mobile" : chrome.workspace;
const folder = shots ? join(shots, `${mode}-${theme}${step === 2 ? "-dream" : ""}`) : null;
if (folder) mkdirSync(folder, { recursive: true });

const names = readdirSync(join(root, step === 2 ? "demo/widgets/dream" : "demo/widgets"))
  .filter((file) => file.endsWith(".elm"))
  .map((file) => file.replace(/^\d+-/, "").replace(/\.elm$/, ""))
  .sort();
const every = (list, count, offset) => list.filter((_, at) => at % Math.max(1, Math.floor(list.length / count)) === offset % Math.max(1, Math.floor(list.length / count))).slice(0, count);
const sample = { left: every(names, 10, 0), right: every(names, 12, 1), bottom: every(names, 12, 2), tiled: every(names, 16, 3), tiles: every(names, 16, 4) };
const id = (name) => name.toLowerCase().replace(/[^a-z0-9]+/g, "-");

const rounds = Math.max(sample.left.length, sample.right.length, sample.bottom.length);
if (mode === "classic-ide" && !process.env.TEAIDE_LAYOUT_URL) {
  const views = (prefix, list) => list.map((name) => `view "${prefix}${id(name)}" "${name}" "${name}"`);
  const placed = (prefix, name) => (name ? `[ "${prefix}${id(name)}" ]` : "[]");
  const layouts = Array.from(
    { length: rounds },
    (_, round) =>
      `{ name = "Geometry ${round + 1}", frame = { rail = ${placed("gl-", sample.left[round])}, foot = [], left = Desktop.dock 320 ${placed("gl-", sample.left[round])}, right = Desktop.dock 400 ${placed("gr-", sample.right[round])}, bottom = Desktop.dock 280 ${placed("gb-", sample.bottom[round])}, center = Documents [] } }`,
  );
  mkdirSync(join(process.env.TEAIDE_CONFIG, "workspace"), { recursive: true });
  writeFileSync(
    join(process.env.TEAIDE_CONFIG, "workspace", "Geometry.elm"),
    `module Geometry exposing (layer)

import Desktop exposing (Center(..), Mark(..), Shows(..))
import Layer
import Widget


layer : Layer.Layer msg
layer =
    Layer.make "Geometry"
        (\\_ desktop ->
            let
                view viewId title name =
                    { id = viewId, title = title, icon = Widget.DashboardIcon, mark = Unmarked, shows = WidgetNamed name }
            in
            List.foldl Layer.withLayout
                { desktop | views = desktop.views ++ [ ${[...views("gl-", sample.left), ...views("gr-", sample.right), ...views("gb-", sample.bottom)].join("\n                    , ")} ] }
                [ ${layouts.join("\n                , ")}
                ]
        )
`,
  );
}

const results = [];
const findings = { inset: 0, edge: 0, words: 0, rhythm: 0, clipped: 0, gaps: 0, fields: 0, sideways: 0 };
const check = (name, ok, detail = "") => {
  results.push({ name, ok });
  if (!ok || process.env.TEAIDE_LAYOUT_VERBOSE) console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};

const url =
  process.env.TEAIDE_LAYOUT_URL ??
  (await (async () => {
    const child = start("sh", [join(root, "demo/run.sh"), "--step", String(step)], { stdio: ["ignore", "pipe", "inherit"], env: process.env });
    return new Promise((found) =>
      createInterface({ input: child.stdout }).on("line", (line) => {
        if (line.startsWith("TeaIDE: ")) found(line.slice("TeaIDE: ".length));
      }),
    );
  })());
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const browser = await chromium.launch({ channel: "chrome", headless: true });
const viewport = mobile ? { width: 390, height: 844 } : { width: 1440, height: 900 };
const page = await browser.newPage({ viewport, deviceScaleFactor: folder ? 2 : 1, colorScheme: theme === "g10" ? "light" : "dark", ...(mobile ? { isMobile: true, hasTouch: true } : {}) });
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
const address = new URL(chrome.address(url));
if (theme === "g10") address.searchParams.set("theme", "g10");
if (mobile) address.searchParams.set("arrangement", "mobile");
await page.goto(address.toString());
if (mobile) await page.waitForSelector("cds-side-nav-link", { state: "attached", timeout: 120000 });
else await chrome.drawn(page);
console.log(`geometry: ${mode}, ${theme}, step ${step}`);

const mod = process.platform === "darwin" ? "Meta" : "Control";
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const steady = async (selector) => {
  let seen = [];
  for (let tries = 0; tries < 60 && !(seen.length >= 4 && seen.slice(-4).every((count) => count === seen.at(-1) && count > 0)); tries++) {
    seen = [...seen, await page.evaluate((selector) => document.querySelectorAll(selector).length, selector)];
    await page.waitForTimeout(1000);
  }
};
const frames = () => page.evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(() => requestAnimationFrame(done)))));
const loaded = async (selector) => {
  await settled((selector) => [...document.querySelectorAll(selector)].every((pane) => !pane.querySelector(".cds--skeleton__text, .cds--skeleton, cds-loading, .w-unseen")), selector, 6000);
  await frames();
};
const slug = (text) => text.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
const measured = new Set();

// One pane: the four invariants, and with a shots dir its top-left corner at 2x.
const measure = async (host, widget, selector, { inset = 16, top = 8, absent = "fails" } = {}) => {
  await page.mouse.move(viewport.width - 2, viewport.height - 2);
  await settled((selector) => [...document.querySelectorAll(selector)].some((pane) => pane.checkVisibility() && pane.getBoundingClientRect().width > 40), selector, absent === "fails" ? 8000 : 500);
  await frames();
  const found = await page.evaluate(probe, { pane: selector, inset, top });
  const label = `${host} · ${widget}`;
  if (found.panes === 0) {
    if (absent === "fails") check(`${label}: the pane is drawn`, false, selector);
    return;
  }
  measured.add(widget);
  for (const key of Object.keys(findings)) findings[key] += found[key].length;
  check(`${label}: text keeps the inset`, found.inset.length === 0, found.inset.slice(0, 6).join("; "));
  check(`${label}: a column's blocks share one left edge`, found.edge.length === 0, found.edge.slice(0, 6).join("; "));
  check(`${label}: no word breaks, no text narrower than 8 characters a line`, found.words.length === 0, found.words.slice(0, 6).join("; "));
  check(`${label}: a title's gap is on the spacing scale`, found.rhythm.length === 0, found.rhythm.slice(0, 6).join("; "));
  check(`${label}: no text cut by its box or covered by a bar`, found.clipped.length === 0, found.clipped.slice(0, 6).join("; "));
  check(`${label}: stacked siblings are a step of the scale apart, 48 px at most`, found.gaps.length === 0, found.gaps.slice(0, 6).join("; "));
  check(`${label}: a field's icons lie inside the field`, found.fields.length === 0, found.fields.slice(0, 6).join("; "));
  check(`${label}: nothing scrolls sideways, holds more than its pane's width or runs past its box`, found.sideways.length === 0, found.sideways.slice(0, 6).join("; "));
  if (folder) {
    const box = await page.evaluate((selector) => {
      const pane = [...document.querySelectorAll(selector)].find((each) => each.checkVisibility() && each.getBoundingClientRect().width > 40);
      return pane ? pane.getBoundingClientRect().toJSON() : null;
    }, selector);
    if (box && box.width > 0 && box.height > 0) {
      const clip = { x: Math.max(0, box.x), y: Math.max(0, box.y), width: Math.min(box.width, mobile ? 390 : 480), height: Math.min(box.height, 300) };
      const name = `${slug(host)}--${slug(widget)}`;
      await page.screenshot({ path: join(folder, `${name}.png`), clip }).catch(() => null);
      await page.evaluate(
        ({ box, inset, top, marks }) => {
          const layer = document.createElement("div");
          layer.id = "geometry-overlay";
          layer.style.cssText = "position: fixed; inset: 0; z-index: 2147483647; pointer-events: none;";
          const draw = (x, y, width, height, colour, dashed) => {
            const line = document.createElement("div");
            line.style.cssText = `position: fixed; left: ${x}px; top: ${y}px; width: ${width}px; height: ${height}px; outline: 1px ${dashed ? "dashed" : "solid"} ${colour};`;
            layer.append(line);
            return line;
          };
          draw(box.x + inset, box.y, 0, box.height, "#08bdba", true);
          draw(box.x + box.width - inset, box.y, 0, box.height, "#08bdba", true);
          draw(box.x, box.y + top, box.width, 0, "#08bdba", true);
          marks.forEach((mark, at) => {
            const outline = draw(mark.x, mark.y, mark.width, mark.height, "#fa4d56", false);
            const label = document.createElement("span");
            label.textContent = `${at + 1} ${mark.kind}`;
            label.style.cssText = "position: absolute; left: 0; top: -14px; font: 10px/12px monospace; color: #fff; background: #da1e28; padding: 0 2px;";
            outline.append(label);
          });
          document.body.append(layer);
        },
        { box, inset, top: Number.isFinite(top) ? top : 0, marks: found.marks },
      );
      await page.screenshot({ path: join(folder, `${name}.overlay.png`), clip }).catch(() => null);
      const first = found.marks.find((mark) => mark.y >= 0 && mark.y + mark.height <= viewport.height && mark.x >= 0 && mark.x < viewport.width);
      if (first && !(first.x >= clip.x && first.y >= clip.y && first.x + first.width <= clip.x + clip.width && first.y + first.height <= clip.y + clip.height)) {
        const width = Math.min(viewport.width, mobile ? 390 : 480);
        const near = {
          x: Math.min(Math.max(0, first.x - 120), viewport.width - width),
          y: Math.min(Math.max(0, first.y - 120), viewport.height - 300),
          width,
          height: 300,
        };
        await page.screenshot({ path: join(folder, `${name}.finding.png`), clip: near }).catch(() => null);
      }
      await page.evaluate(() => document.getElementById("geometry-overlay")?.remove());
    }
  }
};

const closeOverlays = async () => {
  for (let tries = 0; tries < 3 && (await page.evaluate(() => !!document.querySelector("#finder, cds-modal[open]"))); tries++) {
    await page.keyboard.press("Escape");
    await frames();
  }
};

// The Classic IDE pack: widgets as editor tabs, in the docks and the bottom panel, the pack's own views, the gallery.
if (mode === "classic-ide") {
  const showView = async (view) => {
    if (!(await page.evaluate((view) => !!document.querySelector(`.wb-view[data-view="${view}"][data-placed="here"]`), view))) {
      const rail = page.locator(`#rail cds-side-nav-link[data-view="${view}"]`);
      if (await rail.count()) await rail.first().evaluate((item) => item.click());
      else await page.locator(`.ui-ide-tabbar cds-tab[data-view="${view}"]`).first().evaluate((tab) => tab.click());
    }
    await settled((view) => !!document.querySelector(`.wb-view[data-view="${view}"][data-placed="here"]`), view, 10000);
    await loaded(`.wb-view[data-view="${view}"]`);
  };
  const switchTo = async (name) => {
    await closeOverlays();
    await page.locator("#layout-menu").click();
    await page.locator(`cds-header-menu-item[data-layout="${name}"]`).evaluate((item) => item.click());
    await settled((name) => document.querySelector(".wb")?.dataset.layout === name, name, 10000);
    await frames();
  };
  if (wanted("canvases"))
    for (const layout of ["Agents", "Diff", "Chat only"]) {
      if (!(await page.locator(`cds-header-menu-item[data-layout="${layout}"]`).count())) continue;
      await switchTo(layout);
      await page.waitForTimeout(800);
      await loaded("#canvas");
      await measure("canvas", layout, "#canvas", { absent: "skips" });
    }
  await switchTo("Code");
  await settled(() => !!document.querySelector('cds-tree-node[data-branch]'), null, 60000);
  if (wanted("views")) {
    for (const view of ["explorer", "search", "scm", "agents", "debug", "tests", "widgets", "integrations", "settings"]) {
      await showView(view);
      await page.waitForTimeout(400);
      await measure("left dock", view, `.wb-view[data-view="${view}"]`);
    }
    for (const view of ["problems", "project-problems", "test-runs", "output", "timeline", "work", "threads", "workspace"]) {
      if (!(await page.locator(`.ui-ide-tabbar cds-tab[data-view="${view}"]`).count())) continue;
      await page.locator(`.ui-ide-tabbar cds-tab[data-view="${view}"]`).first().evaluate((tab) => tab.click());
      await settled((view) => !!document.querySelector(`.wb-view[data-view="${view}"][data-placed="here"]`), view, 10000);
      await loaded(`.wb-view[data-view="${view}"]`);
      await page.waitForTimeout(400);
      await measure("bottom panel", view, `.wb-view[data-view="${view}"]`);
    }
    await measure("right dock", "agent", `.wb-view[data-view="agent"]`);
  }
  if (wanted("tabs")) {
    await showView("widgets");
    await settled(() => document.querySelectorAll('.wb-view[data-view="widgets"] .w-row').length > 10, null, 60000);
    const listed = await page.evaluate(() => [...document.querySelectorAll('.wb-view[data-view="widgets"] .w-row .w-row-title')].map((title) => title.textContent.trim()));
    for (const name of listed.slice(0, limit)) {
      await page.locator('.wb-view[data-view="widgets"] .w-row', { has: page.locator(".w-row-title", { hasText: new RegExp(`^${name}$`) }) }).first().evaluate((row) => row.click());
      const key = `doc:widget:${name}`;
      if (!(await settled((key) => document.querySelector("#code-tabs")?.getAttribute("value") === key && !!document.querySelector("#screen.wb-document-page"), key, 10000))) {
        check(`editor tab · ${name}: opens as a tab`, false);
        continue;
      }
      await loaded("#screen.wb-document-page");
      await page.waitForTimeout(300);
      await measure("editor tab", name, ".wb-layer .wb-document:not([hidden]):has(#screen.wb-document-page)");
      await page.evaluate((key) => document.querySelector(`#code-tabs cds-tab[value="${key}"]`)?.dispatchEvent(new CustomEvent("cds-tab-beingclosed", { bubbles: true, composed: true, cancelable: true })), key);
      await settled((key) => !document.querySelector(`#code-tabs cds-tab[value="${key}"]`), key, 5000);
    }
  }
  if (wanted("docks") && !process.env.TEAIDE_LAYOUT_URL) {
    const ready = await settled(() => !!document.querySelector('cds-header-menu-item[data-layout="Geometry 1"]'), null, 180000);
    if (!ready) check("the Geometry layouts of the person's layer are offered", false);
    for (let round = 0; ready && round < rounds; round++) {
      await switchTo(`Geometry ${round + 1}`);
      await page.waitForTimeout(600);
      for (const [host, prefix, name] of [["left dock", "gl-", sample.left[round]], ["right dock", "gr-", sample.right[round]], ["bottom panel", "gb-", sample.bottom[round]]]) {
        if (!name) continue;
        const selector = `.wb-view[data-view="${prefix}${id(name)}"][data-placed="here"]`;
        if (!(await settled((selector) => !!document.querySelector(selector), selector, 10000))) {
          check(`${host} · ${name}: shows in its dock`, false);
          continue;
        }
        await loaded(selector);
        await measure(host, name, selector);
      }
    }
    if (ready) await switchTo("Code");
  }
  if (wanted("gallery")) {
    await showView("widgets");
    await page.locator(".ui-ide-stack cds-icon-button", { hasText: "Every widget as a card" }).click();
    await settled(() => document.querySelectorAll(".wb-document:not([hidden]) .wb-gallery x-lazy, .wb-document:not([hidden]) .wb-gallery .hosted").length > 0, null, 10000);
    const cards = await page.evaluate(() => [...document.querySelectorAll(".wb-gallery .hosted")].map((card) => card.id));
    for (const card of cards.slice(0, limit)) {
      await page.evaluate((card) => document.getElementById(card)?.scrollIntoView({ block: "start" }), card);
      await loaded(`#${card}`);
      await page.waitForTimeout(150);
      await measure("gallery card", card.replace(/^w-/, ""), `.wb-gallery #${card}`);
    }
  }
}

// The built-in screens: every widget as a card of the Widgets screen, then every screen.
if (mode === "builtin") {
  const go = async (screen) => {
    await page.locator("cds-side-nav-link", { hasText: new RegExp(`^\\s*${screen}\\s*$`) }).first().evaluate((link) => link.click());
    await frames();
  };
  if (wanted("cards")) {
    await go("Widgets");
    await settled(() => document.querySelectorAll("#screen .hosted").length > 5, null, 60000);
    const cards = await page.evaluate(() => [...document.querySelectorAll("#screen .hosted")].map((card) => card.id));
    for (const card of cards.slice(0, limit)) {
      await page.evaluate((card) => document.getElementById(card)?.scrollIntoView({ block: "start" }), card);
      await loaded(`#${card}`);
      await page.waitForTimeout(150);
      await measure("card", card.replace(/^w-/, ""), `#screen #${card}`);
    }
  }
  if (wanted("screens")) {
    await steady("cds-side-nav-link");
    for (const screen of await chrome.screens(page)) {
      await go(screen);
      await settled(() => !!document.querySelector("#screen .cds--page-header, #screen .w-page"), null, 20000);
      await loaded("#screen");
      await measure("screen", screen, "#screen");
    }
  }
}

// The Tiled pack: every tile of each workspace, then widgets opened from the widget list as tiles.
if (mode === "tiled") {
  const lead = async (...keys) => {
    for (const key of keys) {
      await page.keyboard.press(`${mod}+Semicolon`);
      await page.keyboard.press(key);
      await frames();
    }
  };
  const space = (number) => settled((number) => document.querySelector(".wb-tiles")?.dataset.space === number, String(number), 10000);
  await settled(() => !!document.querySelector('.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch]'), null, 60000);
  const tilesNow = () => page.evaluate(() => [...document.querySelectorAll(".wb-tiles .wb-tile")].map((tile) => tile.dataset.tile));
  if (wanted("views")) {
    for (const number of [1, 2, 3, 4]) {
      await lead(String(number));
      await space(number);
      await page.waitForTimeout(1500);
      for (const key of await tilesNow()) {
        if (/terminal|^tab:(?!doc:widget:)/.test(key)) continue;
        await loaded(`.wb-layer [data-surface="${key}"]`);
        await measure(`tile ${number}`, key.replace(/^(view|tab):/, ""), `.wb-layer [data-surface="${key}"]`);
      }
    }
  }
  if (wanted("widgets")) {
    await lead("3");
    await space(3);
    await settled(() => document.querySelectorAll('.wb-layer [data-surface="view:widgets"] .w-row').length > 5, null, 30000);
    for (const name of sample.tiled) {
      const before = await tilesNow();
      await page.locator('.wb-layer [data-surface="view:widgets"] .w-row', { has: page.locator(".w-row-title", { hasText: new RegExp(`^${name}$`) }) }).first().evaluate((row) => row.click());
      const key = `tab:doc:widget:${name}`;
      if (!(await settled((key) => !!document.querySelector(`.wb-tiles .wb-tile[data-tile="${key}"]`), key, 10000))) {
        check(`tile · ${name}: opens as a tile`, false, (await tilesNow()).join(", "));
        continue;
      }
      await page.waitForTimeout(400);
      await loaded(`.wb-layer [data-surface="${key}"]`);
      await measure("tile", name, `.wb-layer [data-surface="${key}"]`);
      if (!before.includes(key)) {
        await page.locator(`.wb-tiles .wb-tile[data-tile="${key}"] .wb-tile-bar`).click({ position: { x: 40, y: 10 } });
        await lead("x");
        await settled((key) => !document.querySelector(`.wb-tiles .wb-tile[data-tile="${key}"]`), key, 5000);
      }
    }
  }
}

// The Live tiles pack: the start screen's tiles, the views' apps, and widgets opened full screen from the widget list.
if (mode === "tiles") {
  const home = async () => {
    await page.keyboard.press(`${mod}+Escape`);
    await settled(() => document.querySelector(".wb.st")?.dataset.showing === "start", null, 5000);
    await frames();
  };
  const open = async (key) => {
    await page.locator(`.st-groups .st-tile[data-tile="${key}"]`).click();
    await settled(() => !["start", undefined].includes(document.querySelector(".wb.st")?.dataset.showing), null, 10000);
    await frames();
    return page.evaluate(() => document.querySelector(".wb.st")?.dataset.showing ?? "");
  };
  await settled(() => document.querySelectorAll(".st-groups .st-tile").length >= 8, null, 60000);
  await page.waitForTimeout(3000);
  const tiles = await page.evaluate(() => [...document.querySelectorAll(".st-groups .st-tile")].map((tile) => tile.dataset.tile));
  if (wanted("faces")) {
    await page.emulateMedia({ reducedMotion: "reduce" });
    for (const key of tiles) await measure("live tile", key, `.st-groups .st-tile[data-tile="${key}"] .st-face:not(.st-flips-0)`, { inset: 0, top: -Infinity, absent: "skips" });
    await page.emulateMedia({ reducedMotion: null });
  }
  if (wanted("apps"))
    for (const key of tiles.filter((key) => key.startsWith("view:") && !/terminal/.test(key))) {
      const surface = `.wb-layer [data-surface="${await open(key)}"]`;
      await page.waitForTimeout(800);
      await loaded(surface);
      await measure("app", key.replace(/^view:/, ""), surface);
      await home();
    }
  if (wanted("widgets"))
    for (const name of sample.tiles) {
      await open("view:widgets");
      await settled(() => document.querySelectorAll('.wb-layer [data-surface="view:widgets"] .w-row').length > 5, null, 30000);
      await page.locator('.wb-layer [data-surface="view:widgets"] .w-row', { has: page.locator(".w-row-title", { hasText: new RegExp(`^${name}$`) }) }).first().evaluate((row) => row.click());
      const key = `tab:doc:widget:${name}`;
      if (!(await settled((key) => document.querySelector(".wb.st")?.dataset.showing === key, key, 10000))) {
        check(`app · ${name}: opens full screen`, false, await page.evaluate(() => document.querySelector(".wb.st")?.dataset.showing ?? ""));
        await home();
        continue;
      }
      await page.waitForTimeout(400);
      await loaded(`.wb-layer [data-surface="${key}"]`);
      await measure("app", name, `.wb-layer [data-surface="${key}"]`);
      await home();
    }
}

// The Mobile arrangement at phone width: a sample of the Widgets page's cards, then every page in its navigation.
if (mode === "mobile") {
  const go = async (path) => {
    await page.evaluate((path) => (location.hash = path), path);
    await settled((path) => document.querySelector("#mobile-place")?.dataset.screen === path, path, 5000);
  };
  if (wanted("cards")) {
    await go("#/widgets");
    await settled(() => document.querySelectorAll("#mobile-place .hosted").length > 5, null, 60000);
    const cards = await page.evaluate(() => [...document.querySelectorAll("#mobile-place .hosted")].map((card) => card.id));
    for (const card of every(cards, 16, 1)) {
      const name = card.replace(/^w-/, "");
      await page.evaluate((card) => document.getElementById(card)?.scrollIntoView({ block: "start" }), card);
      await loaded(`#${card}`);
      await page.waitForTimeout(200);
      await measure("phone card", name, `#mobile-place #${card}`);
    }
  }
  if (wanted("pages")) {
    await steady('#mobile-nav cds-side-nav-link[href^="#/screen/"]');
    const pages = await page.evaluate(() => [...document.querySelectorAll("#mobile-nav cds-side-nav-link")].map((link) => link.getAttribute("href")).filter((href) => href?.startsWith("#/screen/")));
    for (const path of pages) {
      await go(path);
      await loaded("#mobile-place");
      await page.waitForTimeout(300);
      await measure("phone page", path.slice("#/screen/".length), "#mobile-place");
    }
  }
}

check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
const failed = results.filter((result) => !result.ok);
console.log(`measured ${measured.size} widgets and views; findings: ${Object.entries(findings).map(([key, count]) => `${count} ${key}`).join(", ")}`);
console.log(`${results.length - failed.length}/${results.length} geometry checks passed`);
await browser.close();
process.exit(failed.length === 0 ? 0 : 1);
