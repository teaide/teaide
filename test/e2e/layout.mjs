import { chromium } from "playwright-core";
import { createInterface } from "node:readline";
import { mkdirSync, mkdtempSync, realpathSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { probe as geometry } from "./geometry-probe.mjs";

// The layout rules of docs/design.md, checked on the demo as the person runs it (demo/run.sh --step 1, or --step 2 with
// TEAIDE_LAYOUT_STEP=2), on every screen and state at four viewports: one scroll owner per axis and region, no
// horizontal page overflow, spacing on Carbon's scale, the wheel moves every scroll owner, no clipped text in tiles and
// headers, every icon drawn; and the dashboard rules: no card stretched empty beside a taller one, no card taller than
// 1.5 screens, no screen taller than 4, no table cell cut at its card's edge, table columns that line up and prose that
// is not squeezed into a narrow column (a data grid of six or more columns may scroll sideways instead); and at the
// first viewport the insets of DESIGN.md §4 on every pane in front (geometry-probe.mjs; geometry.mjs runs them on every
// widget in every host).
// Usage: node layout.mjs [shots-dir]; TEAIDE_LAYOUT_URL=<url> checks an already running demo instead;
// TEAIDE_WORKSPACE=builtin or classic-ide picks the chrome (chrome.mjs); a pack's own states (its layouts, docks,
// review tab) come first, then the same walk as the built-in screens through the pack's chrome. TEAIDE_WORKSPACE=tiled
// walks the Tiled pack's own states (its workspaces, layouts, monocle, the leader's keys, the agents' review tile);
// TEAIDE_WORKSPACE=tiles the Live tiles pack's (the start screen, a tile's menu, All apps, apps opened full screen, the
// switcher, the agent's question and review).
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const shots = process.argv[2];
if (shots) mkdirSync(shots, { recursive: true });
const viewports = [
  { width: 1440, height: 900 },
  { width: 1920, height: 1080 },
  { width: 1280, height: 800 },
  { width: 1024, height: 768 },
];
// TEAIDE_LAYOUT_MOBILE=1 walks the Mobile arrangement (layout-mobile.mjs) at phone and tablet sizes, with touch.
const mobile = process.env.TEAIDE_LAYOUT_MOBILE === "1";
if (mobile) viewports.splice(0, viewports.length, { width: 390, height: 844 }, { width: 360, height: 800 }, { width: 768, height: 1024 });
const step = process.env.TEAIDE_LAYOUT_STEP === "2" ? 2 : 1;
const demo =
  step === 2
    ? { file: "src/server/router.ml", peek: "Message.", symbol: "#param", search: ["Dream", "Web"], goal: "Add a /health route with a test", agents: 2, wait: 180000, cards: 10 }
    : { file: "app/api/posts/route.ts", peek: "db.post", symbol: "#post", search: ["posts", "articles"], goal: "Fix the posts API crash after the Prisma migration", agents: 3, wait: 20000, cards: 11 };
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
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
const page = await browser.newPage({ viewport: viewports[0], ...(mobile ? { isMobile: true, hasTouch: true } : {}) });
const errors = [];
page.on("pageerror", (error) => errors.push(String(error)));
await page.goto(`${chrome.address(url)}${mobile ? "&arrangement=mobile" : ""}`);
if (mobile) await page.waitForSelector("cds-side-nav-link", { state: "attached", timeout: 120000 });
else await chrome.drawn(page);
console.log(`workspace: ${chrome.mode}`);

const mod = process.platform === "darwin" ? "Meta" : "Control";
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const frames = () =>
  page.evaluate(async () => {
    await new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(() => requestAnimationFrame(done))));
    const scopes = [document, ...[...document.querySelectorAll("*")].flatMap((element) => (element.shadowRoot ? [element.shadowRoot] : []))];
    const moving = scopes
      .flatMap((scope) => scope.getAnimations())
      .filter((animation) => animation instanceof CSSTransition && animation.effect?.target?.checkVisibility({ contentVisibilityAuto: true }) !== false);
    await Promise.race([Promise.all(moving.map((animation) => animation.finished.catch(() => null))), new Promise((done) => setTimeout(done, 2000))]);
  });

const probe = () =>
  page.evaluate(() => {
    const scale = [0, 2, 4, 8, 12, 16, 24, 32, 40, 48, 64, 80, 96, 160];
    const onScale = (value) => scale.some((step) => Math.abs(Math.abs(value) - step) < 0.6);
    const parentOf = (element) => element.assignedSlot ?? element.parentElement ?? element.getRootNode().host ?? null;
    const rendered = (element) => {
      for (let at = element; at; at = parentOf(at)) {
        const style = getComputedStyle(at);
        if (style.display === "none" || style.visibility === "hidden" || at.hidden) return false;
      }
      return true;
    };
    const shown = (element) => {
      const box = element.getBoundingClientRect();
      return !(box.width === 0 && box.height === 0) && rendered(element);
    };
    const describe = (element) => {
      const parts = [];
      for (let at = element; at && parts.length < 4; at = parentOf(at)) {
        const id = at.id ? `#${at.id}` : "";
        const classes = typeof at.className === "string" && at.className ? "." + at.className.trim().split(/\s+/).slice(0, 2).join(".") : "";
        parts.unshift(`${at.localName}${id}${classes}`);
        if (id) break;
      }
      return parts.join(" > ");
    };
    const everything = [];
    const visit = (scope, inShadow) => {
      for (const element of scope.querySelectorAll("*")) {
        everything.push({ element, inShadow });
        if (element.shadowRoot) visit(element.shadowRoot, true);
      }
    };
    visit(document, false);
    const regions = "cds-header, cds-header-panel, #command-panel, cds-side-nav, .place, cds-modal, [slot^='node-'], .w-card-scroll, x-editor, x-terminal, x-diff, iframe, #notices, .cm-tooltip, .cm-teaide-peek, .cds--snippet, cds-code-snippet, .wb-view, .wb-document, .wb-review-files, .wb-rail, .wb-status, .wb-pane";
    const regionOf = (element) => {
      for (let at = parentOf(element); at; at = parentOf(at)) if (at.matches?.(regions)) return at;
      return null;
    };
    const scrolls = (element, axis) => {
      const style = getComputedStyle(element);
      const overflow = axis === "y" ? style.overflowY : style.overflowX;
      if (!/auto|scroll|overlay/.test(overflow)) return false;
      return axis === "y" ? element.scrollHeight > element.clientHeight + 1 : element.scrollWidth > element.clientWidth + 1;
    };
    const visible = everything.filter(({ element }) => shown(element));
    const scrollers = visible.filter(({ element }) => scrolls(element, "y") || scrolls(element, "x"));
    const nested = [];
    for (const { element } of scrollers)
      for (const axis of ["y", "x"]) {
        if (!scrolls(element, axis) || element.matches(regions)) continue;
        const region = regionOf(element);
        for (let at = parentOf(element); at && at !== region; at = parentOf(at))
          if (scrolls(at, axis)) {
            nested.push(`${axis}: ${describe(element)} inside ${describe(at)}`);
            break;
          }
      }
    const page = document.scrollingElement;
    const overflow = [page, ...document.querySelectorAll(".place, .wb, .wb-pane")]
      .filter((element) => element === page || shown(element))
      .filter((element) => element.scrollWidth > element.clientWidth + 1)
      .map((element) => `${describe(element)} is ${element.scrollWidth - element.clientWidth}px too wide`);
    const ours = [...document.styleSheets].filter((sheet) => /shell\.css|workbench\.css|mobile\.css/.test(sheet.href ?? ""));
    const rulesOf = (sheets) => sheets.flatMap((sheet) => [...sheet.cssRules].flatMap((rule) => (rule.cssRules && !rule.selectorText ? [...rule.cssRules] : [rule])));
    const ourRules = rulesOf(ours).filter((rule) => rule.selectorText);
    const setByUs = (element, property) => {
      const logical = { "margin-top": "margin-block-start", "margin-bottom": "margin-block-end", "margin-left": "margin-inline-start", "margin-right": "margin-inline-end", "padding-top": "padding-block-start", "padding-bottom": "padding-block-end", "padding-left": "padding-inline-start", "padding-right": "padding-inline-end" }[property];
      const names = [property, logical, property.split("-")[0], property.replace(/-(top|bottom)$/, "-block").replace(/-(left|right)$/, "-inline"), property === "row-gap" || property === "column-gap" ? "gap" : null].filter(Boolean);
      if (names.some((name) => element.style?.getPropertyValue(name))) return "inline style";
      const hit = ourRules.find((rule) => {
        try {
          return element.matches(rule.selectorText) && names.some((name) => rule.style.getPropertyValue(name) && !/auto/.test(rule.style.getPropertyValue(name)));
        } catch {
          return false;
        }
      });
      return hit ? hit.selectorText : null;
    };
    const internals = ".cm-editor, .xterm, svg, x-chart, .cds--chart-holder, iframe";
    const spacing = [];
    for (const { element, inShadow } of visible) {
      if (inShadow || element.closest(internals)) continue;
      const style = getComputedStyle(element);
      const properties = ["margin-top", "margin-right", "margin-bottom", "margin-left", "padding-top", "padding-right", "padding-bottom", "padding-left"];
      if (/flex|grid/.test(style.display)) properties.push("row-gap", "column-gap");
      for (const property of properties) {
        const value = parseFloat(style.getPropertyValue(property));
        if (Number.isNaN(value) || onScale(value)) continue;
        const source = setByUs(element, property);
        if (source) spacing.push(`${describe(element)} ${property} ${value}px (${source})`);
      }
    }
    const containers = visible.filter(({ element }) => element.matches(".cds--tile, cds-tile, .cds--page-header, .node, cds-header, [slot^='node-'], .ui-ide-stack > cds-contained-list, .ui-ide-tabbar, .wb-status, .wb-review-bar, .wb-review-file-header"));
    const clipped = [];
    for (const { element: container } of containers) {
      const box = container.getBoundingClientRect();
      for (const { element } of visible) {
        if (element === container || !container.contains(element) || element.closest(internals)) continue;
        let apart = false;
        for (let at = parentOf(element); at && at !== container; at = parentOf(at)) if (at.matches(regions) || getComputedStyle(at).position === "fixed") apart = true;
        if (apart) continue;
        const text = [...element.childNodes].some((node) => node.nodeType === 3 && node.textContent.trim());
        const style = getComputedStyle(element);
        const truncated = style.textOverflow === "ellipsis" && element.title && element.textContent.includes(element.title);
        if (text && !truncated && ((/hidden|clip/.test(style.overflowX) && element.scrollWidth > element.clientWidth + 1) || (/hidden|clip/.test(style.overflowY) && element.scrollHeight > element.clientHeight + 1)))
          clipped.push(`${describe(element)} clips "${element.textContent.trim().slice(0, 40)}"`);
        if (/fixed|absolute/.test(style.position)) continue;
        let between = false;
        for (let at = parentOf(element); at && at !== container; at = parentOf(at)) if (scrolls(at, "x") || /hidden|clip/.test(getComputedStyle(at).overflowX)) between = true;
        if (between) continue;
        const own = element.getBoundingClientRect();
        if (own.width > 0 && (own.right > box.right + 1 || own.left < box.left - 1)) clipped.push(`${describe(element)} spills ${Math.round(Math.max(own.right - box.right, box.left - own.left))}px out of ${describe(container)}`);
      }
    }
    const innermost = (x, y) => {
      let hit = document.elementFromPoint(x, y);
      while (hit?.shadowRoot?.elementFromPoint(x, y) && hit.shadowRoot.elementFromPoint(x, y) !== hit) hit = hit.shadowRoot.elementFromPoint(x, y);
      for (let at = hit; at; at = parentOf(at)) if (scrolls(at, "y")) return at;
      return null;
    };
    const modal = [...document.querySelectorAll("cds-modal[open]")].filter(shown).at(-1);
    const within = (element) => {
      for (let at = element; at; at = parentOf(at)) if (at === modal) return true;
      return false;
    };
    window.layoutOwners = [];
    window.layoutPoints = [];
    for (const { element } of scrollers) {
      if (!scrolls(element, "y") || (modal && !within(element))) continue;
      const box = element.getBoundingClientRect();
      const top = Math.max(box.top, 0);
      const bottom = Math.min(box.bottom, innerHeight);
      const left = Math.max(box.left, 0);
      const right = Math.min(box.right, innerWidth);
      if (bottom - top < 8 || right - left < 8) continue;
      let point = null;
      for (let row = 1; row < 8 && !point; row++)
        for (let column = 1; column < 8 && !point; column++) {
          const x = left + ((right - left) * column) / 8;
          const y = top + ((bottom - top) * row) / 8;
          if (innermost(x, y) === element) point = { x, y };
        }
      if (point) {
        window.layoutOwners.push(element);
        window.layoutPoints.push(point);
      }
    }
    const place = [...document.querySelectorAll(".place")].find((element) => shown(element) && element.scrollHeight > 0);
    const screens = place ? place.clientHeight : innerHeight;
    const content = (card) => {
      let bottom = card.getBoundingClientRect().top;
      for (const { element } of visible) {
        if (element === card || !card.contains(element)) continue;
        const leaf = element.localName.includes("-") || ["img", "svg", "canvas", "input", "textarea", "select", "button"].includes(element.localName) || [...element.childNodes].some((node) => node.nodeType === 3 && node.textContent.trim());
        if (leaf) bottom = Math.max(bottom, element.getBoundingClientRect().bottom);
      }
      return bottom - card.getBoundingClientRect().top + parseFloat(getComputedStyle(card).paddingBottom || "0");
    };
    const stretched = [];
    const tall = [];
    for (const grid of document.querySelectorAll(".ui-grid > .cds--subgrid")) {
      if (!shown(grid)) continue;
      const cells = [...grid.children].filter(shown).map((cell) => ({ cell, card: cell.firstElementChild, box: cell.firstElementChild?.getBoundingClientRect() })).filter(({ card }) => card?.matches(".cds--tile, cds-tile, cds-clickable-tile"));
      for (const { card, box } of cells) {
        if (box.height > screens * 1.5) tall.push(`${describe(card)} is ${Math.round(box.height)}px tall (${(box.height / screens).toFixed(1)} screens)`);
        const row = cells.filter((other) => Math.abs(other.box.top - box.top) < 2);
        // a card not yet revealed (its own content-visibility skips its skeleton) or inside one the browser skips has no laid-out content to measure
        if (row.length < 2 || box.height < 160 || card.matches(".w-card-unseen") || card.checkVisibility({ contentVisibilityAuto: true }) === false) continue;
        const own = content(card);
        if (own / box.height < 0.4 && row.some((other) => other.card !== card && content(other.card) >= box.height - 2))
          stretched.push(`${describe(card)} fills ${Math.round((100 * own) / box.height)}% of its ${Math.round(box.height)}px`);
      }
    }
    const pages = [];
    if (place && place.id === "screen" && !place.querySelector(".hosted") && place.scrollHeight > screens * 4)
      pages.push(`${describe(place)} is ${place.scrollHeight}px tall (${(place.scrollHeight / screens).toFixed(1)} screens)`);
    const tables = visible.filter(({ element }) => element.matches("cds-table, .cds--structured-list, table") && !element.closest(".w-patch, x-diff, x-editor, .cm-editor"));
    const cellsOf = (table) =>
      table.matches("cds-table")
        ? [...table.querySelectorAll("cds-table-header-row, cds-table-row")].filter(shown).map((row) => [...row.children].filter((cell) => cell.matches("cds-table-cell, cds-table-header-cell") && shown(cell)))
        : table.matches(".cds--structured-list")
          ? [...table.querySelectorAll(".cds--structured-list-row")].filter(shown).map((row) => [...row.children].filter(shown))
          : [...table.rows].filter(shown).map((row) => [...row.cells].filter(shown));
    const cut = [];
    const ragged = [];
    for (const { element: table } of tables) {
      const rows = cellsOf(table).filter((row) => row.length > 0);
      const grid = Math.max(0, ...rows.map((row) => row.length)) >= 6 || (document.documentElement.dataset.arrangement === "mobile" && innerWidth < 672);
      for (const row of grid ? [] : rows)
        for (const cell of row) {
          const own = cell.getBoundingClientRect();
          for (let at = parentOf(cell); at; at = parentOf(at)) {
            if (at.matches?.(".cds--tile, .place, cds-modal, [slot^='node-']")) {
              const edge = at.getBoundingClientRect();
              const room = table.getBoundingClientRect().left <= edge.left + 1 ? 0 : parseFloat(getComputedStyle(at).paddingRight || "0");
              if (own.right > edge.right - room + 1) cut.push(`${describe(cell)} "${cell.textContent.trim().slice(0, 30)}" ends ${Math.round(own.right - edge.right + room)}px past ${describe(at)}`);
              break;
            }
            if (/hidden|clip|auto|scroll/.test(getComputedStyle(at).overflowX)) {
              const edge = at.getBoundingClientRect();
              if (own.right > edge.right + 1) {
                cut.push(`${describe(cell)} "${cell.textContent.trim().slice(0, 30)}" is cut ${Math.round(own.right - edge.right)}px at the edge of ${describe(at)}`);
                break;
              }
            }
          }
        }
      const width = table.getBoundingClientRect().width;
      const columns = Math.max(0, ...rows.map((row) => row.length));
      for (let index = 0; index < columns; index++) {
        const lefts = rows.filter((row) => row.length === columns).map((row) => row[index].getBoundingClientRect().left);
        if (lefts.length > 1 && Math.max(...lefts) - Math.min(...lefts) > 1) ragged.push(`${describe(table)} column ${index + 1} starts at ${Math.round(Math.min(...lefts))}–${Math.round(Math.max(...lefts))}px`);
      }
      for (const row of grid ? [] : rows) {
        const widest = Math.max(...row.map((cell) => cell.getBoundingClientRect().width));
        for (const cell of row.filter((cell) => !cell.matches("cds-table-header-cell, .cds--structured-list-th, th"))) {
          const box = cell.getBoundingClientRect();
          let lines = 0;
          const walker = document.createTreeWalker(cell, NodeFilter.SHOW_TEXT);
          for (let node = walker.nextNode(); node; node = walker.nextNode()) {
            if (!node.textContent.trim()) continue;
            const range = document.createRange();
            range.selectNodeContents(node);
            lines = Math.max(lines, new Set([...range.getClientRects()].filter((rect) => rect.width > 0).map((rect) => Math.round(rect.top))).size);
          }
          if (lines > 3 && box.width < width / 3 && widest > box.width * 1.5)
            ragged.push(`${describe(cell)} "${cell.textContent.trim().slice(0, 30)}" wraps over ${lines} lines in ${Math.round(box.width)}px while a column beside it takes ${Math.round(widest)}px`);
        }
      }
    }
    const touch = document.documentElement.dataset.arrangement === "mobile";
    const targets = visible
      .filter(({ element, inShadow }) => touch && !inShadow)
      .filter(({ element }) => element.matches("cds-button, cds-header-global-action, cds-header-menu-button, cds-side-nav-link, cds-contained-list-item[clickable], cds-content-switcher-item, cds-dismissible-tag, cds-search, cds-overflow-menu, cds-modal-footer-button, button, a[href], input, select"))
      .filter(({ element }) => !element.closest(".w-patch, .cm-editor, cds-code-snippet") && !(element.matches("a") && element.closest("p, li")))
      .filter(({ element }) => {
        const box = element.getBoundingClientRect();
        return box.width > 1 && box.height > 1 && box.right > 0 && box.left < innerWidth && Math.min(box.width, box.height) < 43.5;
      })
      .map(({ element }) => `${describe(element)} is ${Math.round(element.getBoundingClientRect().width)}×${Math.round(element.getBoundingClientRect().height)}px`);
    const blank = everything.filter(({ element }) => element.localName === "x-icon" && !element.querySelector("svg") && rendered(element)).map(({ element }) => describe(element));
    return {
      blank,
      targets: [...new Set(targets)],
      nested: [...new Set(nested)],
      overflow,
      spacing: [...new Set(spacing)],
      clipped: [...new Set(clipped)],
      stretched: [...new Set(stretched)],
      tall: [...new Set(tall)],
      pages,
      cut: [...new Set(cut)],
      ragged: [...new Set(ragged)],
      owners: window.layoutOwners.map(describe),
    };
  });

const wheel = async () => {
  const owners = await page.evaluate(() => window.layoutOwners.length);
  const dead = [];
  for (let index = 0; index < owners; index++) {
    const where = await page.evaluate((index) => {
      const element = window.layoutOwners[index];
      const down = element.scrollTop + element.clientHeight < element.scrollHeight - 1;
      const name = element.localName + (element.id ? "#" + element.id : "") + (typeof element.className === "string" && element.className ? "." + element.className.trim().split(/\s+/)[0] : "");
      return { ...window.layoutPoints[index], before: element.scrollTop, down, name };
    }, index);
    await page.mouse.move(where.x, where.y);
    await page.mouse.wheel(0, where.down ? 160 : -160);
    const moved = await settled(({ index, before }) => window.layoutOwners[index].scrollTop !== before, { index, before: where.before }, 1500);
    if (!moved) dead.push(where.name);
    await page.evaluate(({ index, before }) => (window.layoutOwners[index].scrollTop = before), { index, before: where.before });
  }
  return dead;
};

const states = [];
const examine = async (name) => {
  for (const viewport of viewports) {
    await page.setViewportSize(viewport);
    await frames();
    const label = `${name} @${viewport.width}×${viewport.height}`;
    const found = await probe();
    check(`${label}: one scroll owner per axis and region`, found.nested.length === 0, found.nested.join("; "));
    check(`${label}: no horizontal page overflow`, found.overflow.length === 0, found.overflow.join("; "));
    check(`${label}: spacing on the Carbon scale`, found.spacing.length === 0, found.spacing.slice(0, 8).join("; "));
    check(`${label}: no clipped text in tiles and headers`, found.clipped.length === 0, found.clipped.slice(0, 8).join("; "));
    check(`${label}: every icon is drawn`, found.blank.length === 0, found.blank.slice(0, 8).join("; "));
    check(`${label}: no card stretches empty to a neighbour's height`, found.stretched.length === 0, found.stretched.slice(0, 8).join("; "));
    check(`${label}: no card is taller than 1.5 screens`, found.tall.length === 0, found.tall.slice(0, 8).join("; "));
    check(`${label}: a screen is at most 4 screens tall`, found.pages.length === 0, found.pages.join("; "));
    check(`${label}: no table cell is cut at its card's edge`, found.cut.length === 0, found.cut.slice(0, 8).join("; "));
    check(`${label}: table columns line up and prose gets the room`, found.ragged.length === 0, found.ragged.slice(0, 8).join("; "));
    if (mobile) check(`${label}: touch targets are at least 44 px`, found.targets.length === 0, found.targets.slice(0, 8).join("; "));
    if (viewport === viewports[0]) {
      const panes = mobile ? "#mobile-place" : chrome.packed ? '.wb-layer > .wb-view[data-placed="here"]:not(:has(> x-terminal, > .w-terminal)), .wb-layer .wb-document:not([hidden])' : "#screen.place";
      const measured = await page.evaluate(geometry, { pane: panes, inset: 16, top: 8 });
      check(`${label}: text keeps the pane's inset`, measured.inset.length === 0, measured.inset.slice(0, 6).join("; "));
      check(`${label}: a column's blocks share one left edge`, measured.edge.length === 0, measured.edge.slice(0, 6).join("; "));
      check(`${label}: no word breaks in a heading, header, tab or button`, measured.words.length === 0, measured.words.slice(0, 6).join("; "));
      check(`${label}: a title's gap is on the spacing scale`, measured.rhythm.length === 0, measured.rhythm.slice(0, 6).join("; "));
      check(`${label}: no text cut or covered, no hole in a column, a field's icons inside it`, [...measured.clipped, ...measured.gaps, ...measured.fields].length === 0, [...measured.clipped, ...measured.gaps, ...measured.fields].slice(0, 6).join("; "));
      check(`${label}: no pane scrolls sideways or holds more than its width`, measured.sideways.length === 0, measured.sideways.slice(0, 6).join("; "));
    }
    if (shots) await page.screenshot({ path: join(shots, `${name}-${viewport.width}x${viewport.height}.png`) });
    const dead = await wheel();
    check(`${label}: the wheel moves every scroll owner`, dead.length === 0, dead.join("; "));
  }
  await page.setViewportSize(viewports[0]);
  await frames();
  states.push(name);
};

const go = async (screen) => {
  await page.evaluate(() => document.activeElement?.blur());
  if (chrome.packed) await chrome.go(page, screen);
  else await page.locator("cds-side-nav-link", { hasText: new RegExp(`^\\s*${screen}\\s*$`) }).first().evaluate((link) => link.click());
  await frames();
};
const slug = (text) => text.toLowerCase().replace(/\W+/g, "-");
const press = (selector, label) =>
  page.evaluate(({ selector, label }) => [...document.querySelectorAll(selector)].find((button) => new RegExp(label).test(button.textContent.trim()))?.click(), { selector, label: label.source });
const palette = async (query) => {
  await page.keyboard.press("Escape");
  await page.mouse.click(10, 10);
  await page.keyboard.press(`${mod}+Shift+P`);
  await page.waitForSelector("#finder", { timeout: 5000 });
  await page.locator("#file-search input").fill(query);
  await settled(() => document.querySelectorAll("#finder [role=option], #finder .cds--list-box__menu-item").length > 0 || /No/.test(document.querySelector("#finder")?.innerText ?? ""), null, 8000);
};
const closeOverlays = async () => {
  for (let i = 0; i < 3 && (await page.evaluate(() => !!document.querySelector("#finder, #queue, #portal, #pin, cds-modal[open]"))); i++) {
    await page.keyboard.press("Escape");
    await frames();
  }
};

const switchTo = async (name) => {
  await closeOverlays();
  await page.locator("#layout-menu").click();
  await page.locator(`cds-header-menu-item[data-layout="${name}"]`).click();
  await settled((name) => document.querySelector(".wb")?.dataset.layout === name, name, 10000);
  await frames();
};

// The launcher (teaide with no folder) on a TEAIDE_HOME with no project yet: the first-ever state and the folder mode,
// at every viewport of the walk (the phone's too).
// The Classic IDE's default and its start surfaces: a project opened with no layout picked starts on Agents (a canvas:
// the start prompt before the first goal, the conversation after it), Diff is the other canvas, the code panel comes
// beside either; then the start surfaces, Chat only, Projects and Setup, and back to Code for the rest of the run (the
// pick is the person's, kept across loads).
if (chrome.workspace === "classic-ide" && !mobile) {
  const back = page.url();
  const fresh = new URL(back);
  fresh.searchParams.delete("layout");
  await page.goto(fresh.toString());
  if (await settled(() => document.querySelector(".wb")?.dataset.layout === "Agents" && !!document.querySelector('#canvas[data-view="start"] #start-prompt, #canvas[data-view="agent"]'), null, 60000)) await examine("agents-canvas");
  await chrome.command(page, "Switch to Diff");
  if (await settled(() => !!document.querySelector('#canvas[data-view="diff"] x-review, #canvas[data-view="diff"] .wb-canvas-empty'), null, 30000)) await examine("diff-canvas");
  await chrome.command(page, "Show or hide the code panel");
  if (await settled(() => document.querySelector(".wb")?.dataset.code === "shown", null, 30000)) await examine("diff-code-panel");
  await chrome.command(page, "Show or hide the code panel");
  await settled(() => document.querySelector(".wb")?.dataset.code === "hidden", null, 10000);
  await chrome.command(page, "Start: Chat only");
  if (await settled(() => !!document.querySelector(".wb-welcome #start-prompt"), null, 60000)) await examine("start-chat");
  await chrome.command(page, "Start: Projects");
  if (await settled(() => !!document.querySelector(".wb-welcome .hm-projects"), null, 30000)) await examine("start-projects");
  await chrome.command(page, "Start: Setup");
  if (await settled(() => !!document.querySelector(".wb-welcome .fr-setup"), null, 30000)) await examine("start-setup");
  await chrome.command(page, "Switch to the Code layout");
  await page.goto(back);
  await chrome.drawn(page);
}

if (!chrome.tiled && !chrome.tiles) {
  const nowhere = realpathSync(mkdtempSync(join(tmpdir(), "teaide-layout-launcher-")));
  const launcher = start(join(root, "_build/default/core/bin/main.exe"), ["--shell", join(root, "_build/default/shell/www"), "--packs", join(root, "packs")], {
    cwd: nowhere,
    env: { ...process.env, TEAIDE_HOME: nowhere },
    stdio: ["ignore", "pipe", "inherit"],
  });
  const launcherUrl = await new Promise((found) =>
    createInterface({ input: launcher.stdout }).on("line", (line) => {
      if (line.startsWith("TeaIDE: ")) found(line.slice("TeaIDE: ".length));
    }),
  );
  const back = page.url();
  await page.goto(`${launcherUrl}${mobile ? "&arrangement=mobile" : ""}`);
  if (await settled(() => !!document.querySelector("#start-prompt"), null, 60000)) await examine("launcher-start");
  await page.locator("#start-prompt").focus();
  await page.keyboard.press(`${mod}+o`);
  if (await settled(() => document.querySelectorAll(".sp-option").length > 0, null, 10000)) await examine("launcher-folder");
  await page.goto(back);
  if (mobile) await page.waitForSelector("cds-side-nav-link", { state: "attached", timeout: 120000 });
  else await chrome.drawn(page);
  launcher.kill("SIGTERM");
}

// The Tiled pack: its workspaces and layouts, reached with the leader, as the person drives it.
if (chrome.tiled && !mobile) {
  const lead = async (...keys) => {
    for (const key of keys) {
      await page.keyboard.press(`${mod}+Semicolon`);
      await page.keyboard.press(key);
      await frames();
    }
  };
  const space = (number) => settled((number) => document.querySelector(".wb-tiles")?.dataset.space === number, String(number), 10000);
  await settled(() => !!document.querySelector('.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch]'), null, 60000);
  await examine("tiled-start");
  const parts = demo.file.split("/");
  for (let at = 1; at <= parts.length; at++) {
    const branch = parts.slice(0, at).join("/");
    await page.locator(`.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch="${branch}"]`).first().click({ position: { x: 80, y: 12 } });
    await settled((branch) => !!document.querySelector(`cds-tree-node[data-branch="${branch}"] cds-tree-node`) || !!document.querySelector(`.wb-tile[data-tile="tab:${branch}"]`), branch, 8000);
  }
  await settled((file) => !!document.querySelector(`.wb-layer [data-surface="tab:${file}"] .cm-content`), demo.file, 20000);
  await examine("tiled-file");
  await lead("t");
  await settled(() => !!document.querySelector('.wb-tile[data-tile="view:terminal~2"]'), null, 10000);
  await examine("tiled-four-tiles");
  await lead("x");
  for (const [key, name] of [["Space", "columns"], ["Space", "rows"], ["Space", "monocle"], ["Space", "dwindle"], ["v", "master"]]) {
    await lead(key);
    await examine(`tiled-${name}`);
  }
  await page.keyboard.press(`${mod}+Semicolon`);
  await settled(() => !!document.querySelector(".wb-which-key"), null, 5000);
  await examine("tiled-leader-keys");
  await page.keyboard.press("Escape");
  await lead("2");
  await space(2);
  await page.locator('.wb-layer [data-surface="view:agent"] .wb-composer-field').click();
  await page.keyboard.type(demo.goal);
  await page.keyboard.press("Enter");
  if (await settled(() => !!document.querySelector('.wb-layer [data-surface="view:agent"] .w-callout .wb-ruling:not([data-ruling^="Stop"])'), null, demo.wait * 3)) await examine("tiled-agents-question");
  const ruling = page.locator('.wb-layer [data-surface="view:agent"] .w-callout .wb-ruling:not([data-ruling^="Stop"])').first();
  if (await ruling.count()) await ruling.click();
  if (await settled(() => [...document.querySelectorAll(".wb-tiles .wb-tile")].some((tile) => /^tab:doc:review:/.test(tile.dataset.tile)), null, demo.wait * 6)) {
    await settled(() => !!document.querySelector(".wb-layer .wb-review-file x-diff .cm-content"), null, 10000);
    await examine("tiled-agents-review");
  }
  await lead("3");
  await space(3);
  await page.waitForTimeout(1500);
  await examine("tiled-screens");
  await lead("4");
  await space(4);
  await page.waitForTimeout(1500);
  await examine("tiled-checks");
  await lead("1");
  await page.locator("#command-centre").click();
  await settled(() => document.activeElement?.id === "file-search", null, 5000);
  await page.keyboard.type(">Tile");
  await settled(() => document.querySelectorAll(".wb-palette .palette-keys").length > 0, null, 5000);
  await examine("tiled-palette");
  await page.keyboard.press("Escape");
  console.log(`states: ${states.length} (${states.join(", ")})`);
  check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
  const failed = results.filter((result) => !result.ok);
  console.log(`${results.length - failed.length}/${results.length} layout checks passed`);
  await browser.close();
  process.exit(failed.length === 0 ? 0 : 1);
}

// The Live tiles pack: the start screen and the apps its tiles open, as the person drives it.
if (chrome.tiles && !mobile) {
  const home = async () => {
    await page.keyboard.press(`${mod}+Escape`);
    await settled(() => document.querySelector(".wb.st")?.dataset.showing === "start", null, 5000);
    await frames();
  };
  const open = async (key) => {
    await page.locator(`.st-groups .st-tile[data-tile="${key}"]`).click();
    await settled((key) => document.querySelector(".wb.st")?.dataset.showing === key, key, 10000);
    await frames();
  };
  await settled(() => document.querySelectorAll(".st-groups .st-tile").length >= 8, null, 60000);
  await page.waitForTimeout(3000);
  await examine("tiles-start");
  await page.locator('.st-groups .st-tile[data-tile="view:git"]').click({ button: "right" });
  await page.waitForSelector("cds-menu.st-menu > cds-menu-item", { timeout: 5000 });
  await examine("tiles-menu");
  await page.keyboard.press("Escape");
  await page.locator("[data-start-all]").click();
  await settled(() => !!document.querySelector(".st-apps .st-entry"), null, 5000);
  await examine("tiles-all-apps");
  await page.locator("[data-apps-close]").click();
  await open("view:explorer");
  await settled(() => !!document.querySelector('.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch]'), null, 60000);
  await examine("tiles-explorer");
  const parts = demo.file.split("/");
  for (let at = 1; at <= parts.length; at++) {
    const branch = parts.slice(0, at).join("/");
    await page.locator(`.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch="${branch}"]`).first().click({ position: { x: 80, y: 12 } });
    await settled((branch) => !!document.querySelector(`cds-tree-node[data-branch="${branch}"] cds-tree-node`) || document.querySelector(".wb.st")?.dataset.showing === `tab:${branch}`, branch, 8000);
  }
  await settled((file) => !!document.querySelector(`.wb-layer [data-surface="tab:${file}"] .cm-content`), demo.file, 20000);
  await examine("tiles-file");
  await home();
  await open("view:terminal");
  await settled(() => !!document.querySelector('.wb-layer [data-surface="view:terminal"] .xterm'), null, 20000);
  await examine("tiles-terminal");
  await page.keyboard.down("Alt");
  await page.keyboard.press("Tab");
  await settled(() => !!document.querySelector(".st-switcher"), null, 5000);
  await examine("tiles-switcher");
  await page.keyboard.up("Alt");
  await home();
  await open("view:agent");
  await page.locator('.wb-layer [data-surface="view:agent"] .wb-composer-field').click();
  await page.keyboard.type(demo.goal);
  await page.keyboard.press("Enter");
  if (await settled(() => !!document.querySelector('.wb-layer [data-surface="view:agent"] .w-callout .wb-ruling:not([data-ruling^="Stop"])'), null, demo.wait * 3)) await examine("tiles-agents-question");
  const ruling = page.locator('.wb-layer [data-surface="view:agent"] .w-callout .wb-ruling:not([data-ruling^="Stop"])').first();
  if (await ruling.count()) await ruling.click();
  await home();
  await page.waitForTimeout(2000);
  await examine("tiles-start-agents");
  await open("view:agents");
  await page.waitForTimeout(1500);
  await examine("tiles-waiting");
  await home();
  await page.locator("#command-centre").click();
  await settled(() => document.activeElement?.id === "file-search", null, 5000);
  await page.keyboard.type(">Start");
  await settled(() => document.querySelectorAll("#finder [role=option]").length > 0, null, 5000);
  await examine("tiles-palette");
  await page.keyboard.press("Escape");
  console.log(`states: ${states.length} (${states.join(", ")})`);
  check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
  const failed = results.filter((result) => !result.ok);
  console.log(`${results.length - failed.length}/${results.length} layout checks passed`);
  await browser.close();
  process.exit(failed.length === 0 ? 0 : 1);
}

// A workspace pack: its layouts and the states the person reaches in them.
if (chrome.packed && !mobile) {
  const pick = async (branch) => {
    await page.locator(`.wb-view[data-view="explorer"] cds-tree-node[data-branch="${branch}"]`).first().click({ position: { x: 80, y: 12 } });
    await settled((branch) => !!document.querySelector(`cds-tree-node[data-branch="${branch}"] cds-tree-node`) || document.querySelector("#code-tabs")?.getAttribute("value") === branch, branch, 8000);
  };
  await settled(() => !!document.querySelector('cds-tree-node[data-branch]'), null, 60000);
  await settled(() => !!document.querySelector("[data-setup] .fr-steps"), null, 30000);
  await examine("pack-code-empty");
  const parts = demo.file.split("/");
  for (let at = 1; at <= parts.length; at++) await pick(parts.slice(0, at).join("/"));
  await settled((file) => !!document.querySelector(`.wb-layer .code-editor[data-path="${file}"]:not([hidden]) .cm-content`), demo.file, 20000);
  await examine("pack-code-file");
  for (const view of ["search", "scm", "tests", "debug", "widgets"]) {
    await page.locator(`#rail cds-side-nav-link[data-view="${view}"]`).click();
    await settled((view) => !!document.querySelector(`.wb-view[data-view="${view}"]:not([hidden])`), view, 10000);
    await page.waitForTimeout(1500);
    await examine(`pack-${view}`);
  }
  await page.locator('.ui-ide-stack cds-icon-button', { hasText: "Every widget as a card" }).click();
  await page.locator('.ui-ide-tabbar cds-tab[value="threads"]').click();
  await settled(() => !!document.querySelector(".wb-document:not([hidden]) .wb-gallery x-lazy") && !!document.querySelector('.wb-view[data-view="threads"] .threads-pane'), null, 10000);
  await page.waitForTimeout(1500);
  await examine("pack-gallery-threads");
  await page.locator('#rail cds-side-nav-link[data-view="board"]').click();
  await settled(() => !!document.querySelector(".wb-document:not([hidden]) .wb-board"), null, 10000);
  await examine("pack-board");
  await page.locator("#command-centre").click();
  await settled(() => document.activeElement?.id === "file-search", null, 5000);
  await page.keyboard.type(">");
  await settled(() => document.querySelectorAll(".wb-palette .palette-keys").length > 0, null, 5000);
  await examine("pack-palette");
  await page.keyboard.press("Escape");
  await page.locator('.ui-ide-tabbar cds-tab[value="terminal"]').click();
  await page.locator('#rail cds-side-nav-link[data-view="explorer"]').click();
  await page.locator(".wb-composer-field").click();
  await page.keyboard.type(demo.goal);
  await page.keyboard.press("Enter");
  if (await settled(() => !!document.querySelector('.wb-view[data-view="agent"] .w-callout .wb-ruling:not([data-ruling^="Stop"])'), null, demo.wait * 3)) await examine("pack-question");
  const ruling = page.locator('.wb-view[data-view="agent"] .w-callout .wb-ruling:not([data-ruling^="Stop"])').first();
  if (await ruling.count()) await ruling.click();
  const review = page.locator('.wb-view[data-view="agent"] cds-button[kind="ghost"][size="sm"]', { hasText: "Review the change" });
  if (await review.first().waitFor({ timeout: demo.wait * 6 }).then(() => true, () => false)) {
    await review.first().click();
    await settled(() => !!document.querySelector(".wb-document:not([hidden]) .wb-review-file x-diff .cm-content"), null, 10000);
    await examine("pack-review-tab");
  }
  await switchTo("Review");
  await examine("pack-review-layout");
  await switchTo("Screens");
  await settled(() => document.querySelectorAll(".wb-document:not([hidden]) .cds--skeleton__text").length === 0, null, 15000);
  await examine("pack-screens");
  await switchTo("Code");
}
// The Mobile arrangement's own walk ends here.
if (mobile) {
  await (await import("./layout-mobile.mjs")).walk({ page, examine, settled, frames, demo });
  console.log(`states: ${states.length} (${states.join(", ")})`);
  check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
  const failed = results.filter((result) => !result.ok);
  console.log(`${results.length - failed.length}/${results.length} layout checks passed`);
  await browser.close();
  process.exit(failed.length === 0 ? 0 : 1);
}

// Agents, empty.
await go("Agents");
await examine("agents-empty");

// The command line's composer: Goal and Ask, an @-mention list, a context tag; the notification panel.
await chrome.composer(page);
await page.locator(chrome.composerSelector).fill("Explain @route");
if (await settled(() => document.querySelectorAll("#command-mentions [role=option]").length > 0, null, 10000)) await examine("command-mentions");
await page.locator(chrome.composerSelector).press("Enter");
if (await settled(() => !!document.querySelector("#command-panel cds-dismissible-tag"), null, 5000)) await examine("command-context");
await page.locator(chrome.composerSelector).fill("");
await page.evaluate(() => [...document.querySelectorAll("#command-panel cds-dismissible-tag")].forEach((tag) => tag.shadowRoot?.querySelector("button")?.click()));
await settled(() => !document.querySelector("#command-panel cds-dismissible-tag"), null, 5000);
await page.click("#notifications-action");
if (await settled(() => !!document.querySelector("#notifications-panel"), null, 5000)) await examine("notifications-empty");
await page.click("#notifications-action");

// Widgets: every card drawn (cards below the fold draw when they scroll into view); in a pack, screens and cards are
// looked at in its Screens layout, as the person does.
if (chrome.packed) await switchTo("Screens");
await go("Widgets");
await settled((cards) => document.querySelectorAll("#screen .hosted").length >= cards, demo.cards, 60000);
for (let step = 0; step < 40; step++) {
  const done = await page.evaluate(() => {
    const place = document.querySelector("#screen").closest(".wb-document") ?? document.querySelector("#screen");
    place.scrollTop += place.clientHeight;
    return place.scrollTop + place.clientHeight >= place.scrollHeight - 1;
  });
  await frames();
  if (done) break;
}
await settled(() => document.querySelectorAll("#screen .w-unseen").length === 0, null, 20000);
await settled(() => document.querySelectorAll("#screen .hosted .cds--skeleton__text").length === 0, null, 20000);
await page.evaluate(() => ((document.querySelector("#screen").closest(".wb-document") ?? document.querySelector("#screen")).scrollTop = 0));
await examine("widgets");

// Every screen in the side navigation.
const screens = await chrome.screens(page);
for (const screen of screens) {
  await go(screen);
  await settled(() => !!document.querySelector("#screen .cds--page-header, #screen .w-page"), null, 20000);
  await settled(() => document.querySelectorAll("#screen .cds--skeleton__text").length === 0, null, 10000);
  await examine(`screen-${slug(screen)}`);
}

// Search with results, and its Replace all modal.
if (screens.includes("Search")) {
  await go("Search");
  await page.locator("#find-in-files input").fill(demo.search[0]);
  await settled(() => document.querySelectorAll("#screen .w-found").length > 0, null, 20000);
  await examine("search-results");
  await page.locator("#replace-in-files input").fill(demo.search[1]);
  await settled(() => document.querySelectorAll("#screen .w-inserted").length > 0, null, 10000);
  await page.locator("#screen .cds--page-header cds-button, #screen .w-page-bar cds-button", { hasText: "Replace all" }).click();
  if (await settled(() => !!document.querySelector("#screen cds-modal[open]"), null, 5000)) await examine("search-replace-modal");
  await page.locator("#screen cds-modal[open] cds-modal-footer-button", { hasText: "Cancel" }).click();
  await settled(() => !document.querySelector("#screen cds-modal[open]"), null, 5000);
}

// The Explorer's danger modal.
await go("Widgets");
const explored = await page.evaluate(() => !!document.querySelector("#w-Explorer"));
if (explored) {
  await page.locator('#w-Explorer cds-tree-node[data-branch="README.md"]').locator("#label").first().click();
  await settled(() => !document.querySelector("#code").hidden, null, 10000);
}
await go("Widgets");
for (let attempt = 0; explored && attempt < 5 && !(await page.evaluate(() => !!document.querySelector("#w-Explorer cds-modal[open][danger]"))); attempt++) {
  await settled(() => !!document.querySelector("#w-Explorer cds-overflow-menu"), null, 10000);
  await page.evaluate(() => document.querySelector("#w-Explorer cds-overflow-menu")?.click());
  await settled(() => [...document.querySelectorAll("cds-menu-item, cds-overflow-menu-item")].some((item) => /Delete/.test(item.getAttribute("label") ?? item.textContent)), null, 3000);
  await page.evaluate(() => [...document.querySelectorAll("cds-menu-item, cds-overflow-menu-item")].find((item) => /Delete/.test(item.getAttribute("label") ?? item.textContent))?.click());
  await settled(() => !!document.querySelector("#w-Explorer cds-modal[open][danger]"), null, 5000);
}
const deleting = await page.evaluate(() => !!document.querySelector("#w-Explorer cds-modal[open][danger]"));
if (explored) check("the Explorer's Delete asks in its danger modal", deleting);
if (deleting) await examine("explorer-delete-modal");
await press("#w-Explorer cds-modal[open] cds-modal-footer-button", /^Cancel$/);
await settled(() => !document.querySelector("#w-Explorer cds-modal[open]"), null, 5000);

// Code: empty, a file with breadcrumbs, the side panes, sticky scroll, split groups, peek, the diff editor.
if (chrome.packed) await switchTo("Code");
await go("Code");
if (!chrome.packed) await examine("code-empty");
await page.evaluate((path) => document.querySelector("#code").dispatchEvent(new CustomEvent("teaide-open-file", { detail: { path, line: 1, column: 1 }, bubbles: true })), demo.file);
await settled(() => !!document.querySelector("#code .code-editor:not([hidden]) .cm-content"), null, 20000);
await settled(() => document.querySelectorAll("#code .code-crumbs cds-breadcrumb-item").length > 1, null, 20000);
await examine("code-file");
// ⌘K on a selection: the small prompt.
await page.evaluate(() => {
  const content = document.querySelector("#code .code-editor:not([hidden]) .cm-content");
  const view = content.cmTile.root.view;
  view.dispatch({ selection: { anchor: view.state.doc.line(2).from, head: view.state.doc.line(6).to } });
  view.focus();
});
await page.keyboard.press(`${mod}+k`);
if (await settled(() => !!document.querySelector("#selection-ask[open]"), null, 5000)) await examine("selection-prompt");
await closeOverlays();

for (const pane of ["Outline", "References", "Problems", "Hierarchy"]) {
  const item = page.locator("#code-side cds-content-switcher-item", { hasText: pane });
  if ((await item.count()) === 0) continue;
  await item.first().click();
  await frames();
  await examine(`code-side-${slug(pane)}`);
}
await page.evaluate(() => {
  const scroller = document.querySelector("#code .code-editor:not([hidden]) .cm-scroller");
  scroller.scrollTop = scroller.scrollHeight / 2;
});
await settled(() => !!document.querySelector("#code .code-editor:not([hidden]) .cm-teaide-sticky, #code .code-editor:not([hidden]) [class*=sticky]"), null, 5000);
await examine("code-sticky");
await palette(">Split the editor right");
await page.locator("#file-search input").press("Enter");
await settled(() => document.querySelectorAll("#code .code-group").length > 1, null, 10000);
await examine("code-groups");
await page.evaluate((needle) => {
  const group = document.querySelector(".code-group-focused")?.dataset.group;
  const content = document.querySelector(`.wb-layer [data-group="${group}"] .code-editor:not([hidden]) .cm-content`) ?? document.querySelector("#code .code-group-focused .code-editor:not([hidden]) .cm-content");
  const view = content.cmTile.root.view;
  const text = view.state.doc.toString();
  const at = text.indexOf(needle);
  view.dispatch({ selection: { anchor: at + needle.length + 1 }, scrollIntoView: true });
  view.focus();
}, demo.peek);
await page.keyboard.press("Alt+F12");
if (await settled(() => !!document.querySelector("#code .cm-teaide-peek"), null, 20000)) await examine("code-peek");
await page.keyboard.press("Escape");
await page.evaluate((path) => {
  const group = document.querySelector(".code-group-focused")?.dataset.group;
  const content = document.querySelector(`.wb-layer [data-group="${group}"] .code-editor:not([hidden]) .cm-content`) ?? document.querySelector("#code .code-group-focused .code-editor:not([hidden]) .cm-content");
  const view = content.cmTile.root.view;
  view.dispatch({ changes: { from: 0, insert: path.endsWith(".ml") ? "(* layout check *)\n" : "// layout check\n" } });
  view.focus();
}, demo.file);
await page.keyboard.press(`${mod}+s`);
await palette(">Open changes against HEAD");
await page.locator("#file-search input").press("Enter");
if (await settled(() => !!document.querySelector("#code .cm-mergeView, #code .code-diff-bar"), null, 15000)) await examine("code-diff");

// The command palette in every mode, and a tool's form.
for (const [mode, query] of [
  ["files", ""],
  ["commands", ">"],
  ["outline", "@"],
  ["symbols", demo.symbol],
  ["line", ":12"],
]) {
  await palette(query);
  await examine(`palette-${mode}`);
}
await palette(">workspace search_files");
await settled(() => /search_files/.test(document.querySelector("#finder [role=option]")?.innerText ?? ""), null, 8000);
await page.locator("#file-search input").press("Enter");
if (await settled(() => !!document.querySelector('#palette-tool cds-text-input[data-field="query"]'), null, 8000)) {
  await examine("palette-tool-form");
  await page.locator('#palette-tool cds-text-input[data-field="query"] input').fill("posts");
  await page.locator('#palette-tool cds-text-input[data-field="query"] input').press("Enter");
  if (await settled(() => !!document.querySelector("#pin .pin-result") && !document.querySelector("#pin .cds--skeleton__text"), null, 20000)) await examine("palette-tool-result");
}
await closeOverlays();

// Agents with the replay goal: tiles, then each kind of card in the review queue (a pull request from GitHub once,
// then the TeaIDE agents' filter, so the agents' cards come next whatever else waits).
await go("Agents");
await page.locator(chrome.composerSelector).fill(demo.goal);
await page.locator(chrome.composerSelector).press("Enter");
await settled((count) => document.querySelectorAll(".node.agent").length >= count, demo.agents, 60000);
await examine("agents-goal");
const seen = new Set();
const kind = () =>
  page.evaluate(() => {
    const modal = document.querySelector("#queue");
    if (!modal) return "closed";
    const heading = modal.querySelector("cds-modal-heading")?.innerText ?? "";
    if (modal.querySelector(".queue-pull")) return "pull";
    if (modal.querySelector("x-diff")) return "diff";
    if (/^Allow /.test(heading)) return "consent";
    if (/Merge conflict/.test(heading)) return "conflict";
    if (modal.querySelector("cds-modal-body cds-button")) return "question";
    return "empty";
  });
let waitedForAgents = 0;
for (let round = 0; round < 40 && seen.size < 4; round++) {
  if (!(await settled(() => Number(document.querySelector("#queue-action cds-badge-indicator")?.getAttribute("count") ?? "0") > 0, null, demo.wait))) break;
  if ((await kind()) === "closed") await page.click("#queue-action");
  await page.waitForSelector("#queue");
  await settled(() => !document.querySelector("#queue .cds--skeleton__text"), null, 5000);
  if ((await kind()) === "pull") {
    if (!states.includes("queue-pull")) await examine("queue-pull");
    const ours = page.locator('#queue cds-content-switcher-item[data-filter="teaide"]');
    if (await ours.count()) await ours.click();
    else if (waitedForAgents < 60) {
      waitedForAgents += 1;
      round -= 1;
      await closeOverlays();
      await page.waitForTimeout(1000);
      continue;
    } else break;
    await settled(() => !document.querySelector("#queue .queue-pull"), null, 5000);
  }
  const now = await kind();
  if (!seen.has(now)) {
    seen.add(now);
    await examine(`queue-${now}`);
  }
  if (now === "diff" && !states.includes("portal")) {
    await page.evaluate(() => document.activeElement?.blur());
    await page.keyboard.press(" ");
    if (await settled(() => document.querySelector("#portal x-editor .cm-content")?.textContent.length > 0, null, 5000)) await examine("portal");
    await page.keyboard.press("Escape");
    await settled(() => !document.querySelector("#portal"), null, 5000);
    if ((await kind()) === "closed") await page.click("#queue-action");
    await page.waitForSelector("#queue");
  }
  if (now === "consent") await press("#queue cds-modal-footer-button", /^Allow once$/);
  else if (now === "question") await press("#queue cds-modal-body cds-button", /./);
  else if (now === "diff") await press("#queue cds-modal-footer-button", /^Accept/);
  else if (now === "conflict") await press("#queue cds-modal-footer-button", /Take/);
  else if (now === "empty") await closeOverlays();
  else break;
  await frames();
}
await closeOverlays();
await examine("agents-progress");
await page.click("#notifications-action");
if (await settled(() => document.querySelectorAll("#notifications-panel cds-notification").length > 0, null, 10000)) await examine("notifications-panel");
await page.click("#notifications-action");

// Ask mode: the answer with its sources.
await page.locator(chrome.composerSelector).fill("Why");
await page.locator("#command-mode cds-content-switcher-item[value=ask]").click();
await page.locator(chrome.composerSelector).fill("Why does GET /api/posts fail after the migration?");
await page.locator(chrome.composerSelector).press("Enter");
if (await settled(() => document.querySelectorAll("#ask .ask-sources cds-link").length > 0, null, 30000)) await examine("ask-answer");
await closeOverlays();
await page.locator(chrome.composerSelector).fill("x");
await page.locator("#command-mode cds-content-switcher-item[value=goal]").click();
await page.locator(chrome.composerSelector).fill("");
if (await page.evaluate(() => document.querySelectorAll("#notices cds-toast-notification").length > 0)) await examine("toasts");

console.log(`states: ${states.length} (${states.join(", ")})`);
check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} layout checks passed`);
await browser.close();
process.exit(failed.length === 0 ? 0 : 1);
