// Every surface the Classic IDE can show, opened one after another at 390, 768, 1024 and 1440 px (the workbench
// forced, as narrow.mjs does; the phone has mobile.mjs), and measured: the geometry probe (geometry-probe.mjs: insets,
// one left edge, the spacing scale between blocks, nothing cut or sideways), then the controls (docs/design/DESIGN.md
// "Controls"):
//   narrow   no field narrower than 8 rem, and no control whose own text is cut: a button's label, a select's or a
//            dropdown's value;
//   row      controls standing in one row share their top and bottom edges (a 32 px button beside a 40 px field is two
//            rows);
//   label    a field's label sits above it, on its left edge; a field in a dialog has a label;
//   overlap  no two controls overlap, and none runs past the dialog, menu or view that holds it;
//   focus    each control's focus ring, keyboard focused, stays inside that container.
// The surfaces: every view of the rail, every header menu, the palette, the notifications, the review queue with a
// consent card (an app install) on it, Invite a person, the IDE Store and an app's page, Connect to a machine, Pair a
// phone, Set up a model, and the Widgets gallery with a widget that builds, one that waits for an integration and one
// that fails to build. One page per width.
// Usage: node surfaces.mjs [build dir] [screenshots dir]; SURFACES_ONLY=<name,...> a subset of the surfaces,
// SURFACES_ALL=1 every finding rather than the first six of each surface, SURFACES_WIDTHS=<w,...> other widths.
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { cpSync, mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start, widgetSource } from "./harness.mjs";
import { probe } from "./geometry-probe.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
if (shots) mkdirSync(shots, { recursive: true });
const only = (process.env.SURFACES_ONLY ?? "").split(",").filter(Boolean);
const every = process.env.SURFACES_ALL === "1";
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};

const project = mkdtempSync(join(tmpdir(), "teaide-surfaces-"));
const git = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
git("init", "-q", "-b", "main");
git("config", "user.name", "Tester");
git("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# Report\n\nExports the monthly report as CSV.\n");
mkdirSync(join(project, "src"));
writeFileSync(join(project, "src/report.ml"), 'let rows = [ ("January", 12); ("February", 9) ]\n');
mkdirSync(join(project, "widgets"));
writeFileSync(join(project, "widgets/Sprint.elm"), widgetSource(root, "10-Sprint.elm"));
writeFileSync(join(project, "widgets/JiraBoard.elm"), widgetSource(root, "101-JiraBoard.elm"));
writeFileSync(join(project, "widgets/Broken.elm"), "module Broken exposing (widget)\n\nwidget = this is not Elm\n");
git("add", "-A");
git("commit", "-qm", "Start");
writeFileSync(join(project, "src/report.ml"), 'let rows = [ ("January", 12); ("February", 9); ("March", 14) ]\n');
mkdirSync(join(project, ".teaide"), { recursive: true });
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/arranging.json") }));
const store = join(project, ".teaide/store");
cpSync(join(root, "examples/store"), store, { recursive: true });
mkdirSync(join(process.env.TEAIDE_CONFIG, "workspace"), { recursive: true });
writeFileSync(join(process.env.TEAIDE_CONFIG, "workspace/settings.json"), JSON.stringify({ "store.sources": [{ name: "examples", at: store, key: "ed25519:JyZrqD5aPk5J3uDj_6msy-yIv0B-XYOGtxCD0PL8794" }] }));

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_NAME: "Dev", TEAIDE_KEY_STORE: "file" },
});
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

// The controls of a surface, measured in the page: `root` is the surface's selector; a dialog's controls stay in its
// container (in the modal's shadow root), any other surface's in the surface.
const controls = ({ root: selector, dialog }) => {
  const found = { narrow: [], row: [], label: [], overlap: [], focus: [] };
  const surface = document.querySelector(selector);
  if (!surface) return found;
  const px = (value) => Math.round(value * 10) / 10;
  const shown = (element) => element.checkVisibility({ opacityProperty: true, visibilityProperty: true }) && element.getBoundingClientRect().width > 0;
  const describe = (element) => `${element.localName}${element.id ? "#" + element.id : ""}${[...element.classList].slice(0, 2).map((name) => "." + name).join("")} "${(element.getAttribute("label-text") ?? element.getAttribute("label") ?? element.textContent ?? "").replace(/\s+/g, " ").trim().slice(0, 30)}"`;
  const modal = surface.closest("cds-modal") ?? (surface.localName === "cds-modal" ? surface : null);
  const container = modal?.shadowRoot?.querySelector(".cds--modal-container") ?? surface;
  const room = container.getBoundingClientRect();
  const fields = "cds-text-input, cds-textarea, cds-select, cds-dropdown, cds-combo-box, cds-multi-select, cds-number-input, cds-search";
  const all = [...surface.querySelectorAll(`${fields}, cds-button, cds-icon-button, cds-modal-footer-button`)].filter(shown).filter((element) => !element.parentElement?.closest("cds-button, cds-icon-button, x-editor, x-terminal, .cm-editor"));
  const inner = (element) => {
    const own = element.shadowRoot;
    if (!own) return element;
    return own.querySelector("input:not([type=hidden]), textarea, select, .cds--list-box, [role=combobox], button, a") ?? element;
  };
  for (const control of all) {
    const field = control.matches(fields);
    const box = inner(control);
    const rect = box.getBoundingClientRect();
    if (field && rect.width < 128) found.narrow.push(`${describe(control)} is ${px(rect.width)} px wide, under 8 rem`);
    if (!field && box.scrollWidth > box.clientWidth + 1) found.narrow.push(`${describe(control)} cuts its label (${box.scrollWidth} px of text in ${box.clientWidth})`);
    if (box.localName === "select" && box.selectedOptions[0]) {
      const style = getComputedStyle(box);
      const canvas = document.createElement("canvas").getContext("2d");
      canvas.font = `${style.fontWeight} ${style.fontSize} ${style.fontFamily}`;
      const text = canvas.measureText(box.selectedOptions[0].textContent.trim()).width;
      const space = box.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
      if (text > space + 1) found.narrow.push(`${describe(control)} cuts its value "${box.selectedOptions[0].textContent.trim().slice(0, 30)}" (${px(text)} px in ${px(space)})`);
    }
    const shownLabel = control.shadowRoot?.querySelector(".cds--list-box__label");
    if (shownLabel && shownLabel.scrollWidth > shownLabel.clientWidth + 1) found.narrow.push(`${describe(control)} cuts its value "${shownLabel.textContent.trim().slice(0, 30)}"`);
    if (field) {
      const named = (control.getAttribute("label-text") ?? control.getAttribute("label") ?? control.getAttribute("title-text") ?? "").trim() !== "";
      const label = [...(control.shadowRoot?.querySelectorAll("label, .cds--label") ?? [])].find((each) => each.textContent.trim() !== "" && shown(each));
      if (dialog && !named && !control.getAttribute("aria-label")) found.label.push(`${describe(control)} has no label`);
      if (named && !label && !control.hasAttribute("hide-label")) found.label.push(`${describe(control)} has a label that is not shown`);
      if (label) {
        const own = label.getBoundingClientRect();
        if (own.bottom > rect.top + 1) found.label.push(`the label of ${describe(control)} is not above its field (its foot at ${px(own.bottom)}, the field's top at ${px(rect.top)})`);
        else if (Math.abs(own.left - rect.left) > 1) found.label.push(`the label of ${describe(control)} starts ${px(own.left - rect.left)} px off its field's left edge`);
      }
    }
    if (rect.left < room.left - 1 || rect.right > room.right + 1 || rect.top < room.top - 1 || rect.bottom > room.bottom + 1)
      if (getComputedStyle(container).overflowY === "visible" || rect.right > room.right + 1 || rect.left < room.left - 1)
        found.overlap.push(`${describe(control)} runs past ${dialog ? "the dialog" : describe(container)} (${px(rect.left - room.left)} px from its left, ${px(room.right - rect.right)} px from its right)`);
  }
  const boxes = all.map((control) => ({ control, rect: inner(control).getBoundingClientRect(), host: control.getBoundingClientRect() }));
  for (let at = 0; at < boxes.length; at++)
    for (let next = at + 1; next < boxes.length; next++) {
      const [a, b] = [boxes[at], boxes[next]];
      if (a.control.contains(b.control) || b.control.contains(a.control)) continue;
      const across = Math.min(a.host.right, b.host.right) - Math.max(a.host.left, b.host.left);
      const down = Math.min(a.host.bottom, b.host.bottom) - Math.max(a.host.top, b.host.top);
      if (across > 1 && down > 1) found.overlap.push(`${describe(a.control)} and ${describe(b.control)} overlap by ${px(across)} × ${px(down)} px`);
      const shared = Math.min(a.rect.bottom, b.rect.bottom) - Math.max(a.rect.top, b.rect.top);
      const sideBySide = across <= 1 && shared > 0.5 * Math.min(a.rect.height, b.rect.height);
      if (sideBySide && a.control.parentElement === b.control.parentElement && (Math.abs(a.rect.top - b.rect.top) > 1 || Math.abs(a.rect.bottom - b.rect.bottom) > 1))
        found.row.push(`${describe(a.control)} (${px(a.rect.top)}..${px(a.rect.bottom)}) and ${describe(b.control)} (${px(b.rect.top)}..${px(b.rect.bottom)}) stand in one row with different edges`);
    }
  const deepest = () => {
    let at = document.activeElement;
    while (at?.shadowRoot?.activeElement) at = at.shadowRoot.activeElement;
    return at;
  };
  const focusable = [...surface.querySelectorAll(`${fields}, cds-button, cds-icon-button, cds-modal-footer-button, cds-modal-close-button, cds-content-switcher-item, cds-tab, cds-overflow-menu, a[href], button, input, select, textarea, [tabindex="0"]`)]
    .filter(shown)
    .filter((element) => !element.closest("x-editor, x-terminal, .cm-editor") && !element.parentElement?.closest("cds-button, cds-icon-button"))
    .slice(0, 16);
  if (modal) focusable.unshift(...[...modal.querySelectorAll("cds-modal-close-button")].filter(shown));
  const ringOf = (element) => {
    const style = getComputedStyle(element);
    const rect = element.getBoundingClientRect();
    let grow = 0;
    if (style.outlineStyle !== "none" && parseFloat(style.outlineWidth) > 0) grow = Math.max(grow, parseFloat(style.outlineWidth) + parseFloat(style.outlineOffset));
    for (const shadow of style.boxShadow === "none" ? [] : style.boxShadow.split(/,(?![^(]*\))/)) {
      if (/inset/.test(shadow)) continue;
      const lengths = shadow.replace(/rgba?\([^)]*\)|#[0-9a-f]+/gi, "").trim().split(/\s+/).map(parseFloat).filter((value) => !Number.isNaN(value));
      grow = Math.max(grow, (lengths[3] ?? 0) + Math.max(Math.abs(lengths[0] ?? 0), Math.abs(lengths[1] ?? 0)));
    }
    return { left: rect.left - grow, right: rect.right + grow, top: rect.top - grow, bottom: rect.bottom + grow, grow };
  };
  const holder = (element) => {
    for (let at = element; at; at = at.parentNode ?? at.host) {
      if (at.nodeType !== 1) continue;
      if (at === container) return room;
      const style = getComputedStyle(at);
      if (at !== element && (style.overflowX !== "visible" || style.overflowY !== "visible") && at.scrollHeight <= at.clientHeight + 1 && at.scrollWidth <= at.clientWidth + 1) return at.getBoundingClientRect();
    }
    return room;
  };
  for (const element of focusable) {
    element.focus();
    const focused = deepest();
    if (!focused || focused === document.body || !(element === focused || element.contains(focused) || element.shadowRoot?.contains(focused))) continue;
    const ring = ringOf(focused);
    const edge = holder(focused);
    const past = Math.max(edge.left - ring.left, ring.right - edge.right, edge.top - ring.top, ring.bottom - edge.bottom);
    if (ring.grow > 0 && past > 0.5) found.focus.push(`the focus ring of ${describe(element)} runs ${px(past)} px past ${edge === room && dialog ? "the dialog" : "its container"}`);
  }
  document.activeElement?.blur?.();
  for (const key of Object.keys(found)) found[key] = [...new Set(found[key])];
  return found;
};

const kinds = ["inset", "edge", "words", "rhythm", "clipped", "gaps", "fields", "sideways"];
const tally = { findings: 0 };
const measure = async (page, width, name, surface) => {
  await page.mouse.move(2, 2);
  await frames(page);
  const shape = surface.pane ? await page.evaluate(probe, { pane: surface.pane, inset: 16, top: 8 }) : null;
  await page.keyboard.press("Shift");
  const held = await page.evaluate(controls, { root: surface.root, dialog: surface.dialog === true });
  const findings = [
    ...(shape ? kinds.flatMap((kind) => shape[kind].map((finding) => `${kind}: ${finding}`)) : []),
    ...Object.entries(held).flatMap(([kind, list]) => list.map((finding) => `${kind}: ${finding}`)),
  ];
  tally.findings += findings.length;
  check(`${width}, ${name}: passes the geometry probe and the controls' checks`, findings.length === 0, (every ? findings : findings.slice(0, 6)).join("; "));
  if (shots) await page.screenshot({ path: join(shots, `${width}-${name.replace(/[^a-z0-9]+/gi, "-").toLowerCase()}.png`) });
};
const escape = async (page) => {
  for (let tries = 0; tries < 3 && (await page.evaluate(() => !!document.querySelector("cds-modal[open], #finder, cds-header-menu[expanded], #notifications-panel, .invite-modal"))); tries++) {
    await page.keyboard.press("Escape");
    await frames(page);
  }
};
const command = async (page, name) => {
  await escape(page);
  await page.locator("#command-centre").click();
  await page.waitForSelector("#finder", { timeout: 5000 });
  await page.locator("#file-search input").fill(`>${name}`);
  const option = page.locator("#finder [role=option]").filter({ has: page.locator(".palette-name", { hasText: name }) }).first();
  await option.waitFor({ timeout: 5000 });
  await option.click();
  await page.waitForSelector("#finder", { state: "detached", timeout: 5000 });
};

// Each surface: how to open it, its root and the pane the probe measures (a dialog's body; a menu has no probe).
const surfaces = [
  { name: "palette", open: async (page) => (await page.locator("#command-centre").click(), page.waitForSelector("#finder", { timeout: 5000 })), root: "#finder", pane: "#finder cds-modal-body", dialog: true },
  { name: "layout menu", open: (page) => page.locator("#layout-menu").click(), root: ".wb-header", pane: null },
  {
    name: "header menus",
    open: async (page) => {
      const menu = page.locator(".wb-header-menu cds-header-menu").first();
      if (!(await menu.isVisible())) return "absent";
      await menu.click();
    },
    root: ".wb-header",
    pane: null,
  },
  { name: "notifications", open: async (page) => (await page.locator("#notifications-action").click(), page.waitForSelector("#notifications-panel, #notifications-panel-loading", { timeout: 5000 })), root: "#notifications-panel", pane: "#notifications-panel" },
  {
    name: "invite",
    open: async (page) => {
      const invite = page.locator("x-people .invite");
      if (!(await invite.count()) || !(await invite.first().isVisible())) return "absent";
      await invite.first().click();
      await page.waitForSelector(".invite-modal[open]", { timeout: 5000 });
    },
    root: ".invite-modal",
    pane: ".invite-modal cds-modal-body",
    dialog: true,
  },
  { name: "store", open: async (page) => (await command(page, "Open the IDE Store"), page.waitForSelector("#store .store-row[data-app]", { timeout: 20000 })), root: "#store", pane: "#store" },
  {
    name: "store app page",
    open: async (page) => {
      await page.locator('#store .store-row[data-app="snake"] .store-row-main').click();
      await page.waitForSelector('#store-page[data-app="snake"] .store-rights', { timeout: 10000 });
    },
    root: "#store-page",
    pane: "#store-page",
  },
  {
    name: "install consent card",
    open: async (page) => {
      if (await page.locator('#store-page [data-store="install"]').isVisible().catch(() => false)) await page.locator('#store-page [data-store="install"]').click();
      await settled(page, () => /\d/.test(document.querySelector("#queue-action")?.textContent ?? "") || !!document.querySelector("#queue-action cds-badge-indicator"), null, 10000);
      await page.locator("#queue-action").click();
      await page.waitForSelector("#queue .consent-rights", { timeout: 10000 });
    },
    root: "#queue",
    pane: "#queue cds-modal-body",
    dialog: true,
  },
  { name: "machine connect", open: async (page) => (await command(page, "Connect to a machine over SSH"), page.waitForSelector("#hosts cds-text-input, .wb-document cds-text-input", { timeout: 10000 })), root: ".wb-document-page:has(cds-text-input), #hosts", pane: ".wb-document-page:has(cds-text-input)" },
  { name: "phones", open: async (page) => (await command(page, "Pair a phone or a tablet"), page.waitForSelector("#devices, #devices-loading", { timeout: 10000 })), root: "#devices", pane: "#devices cds-modal-body", dialog: true },
  { name: "model setup", open: async (page) => (await command(page, "Set up a model"), frames(page)), root: "cds-modal[open], .wb-document-page", pane: "cds-modal[open] cds-modal-body" },
  { name: "widgets gallery", open: async (page) => (await command(page, "Show Widgets"), page.waitForSelector(".wb-document-page .w-row, .wb-document-page .cds--tile", { timeout: 20000 })), root: ".wb-document-page", pane: ".wb-document-page" },
].filter((surface) => only.length === 0 || only.includes(surface.name) || only.includes("views"));

for (const width of (process.env.SURFACES_WIDTHS ?? "390,768,1024,1440").split(",").map(Number)) {
  const page = await browser.newPage({ viewport: { width, height: 900 } });
  const errors = [];
  page.on("pageerror", (error) => errors.push(String(error)));
  await page.goto(address.toString());
  if (!(await page.waitForSelector(".wb-rail", { timeout: 120000 }).then(() => true, () => false))) {
    check(`${width}: the workbench draws`, false, (await page.evaluate(() => document.body.innerText)).replace(/\s+/g, " ").slice(0, 300));
    await page.close();
    continue;
  }
  await settled(page, () => document.querySelectorAll(".wb-view[data-view='explorer'] cds-tree-node, .wb-view[data-view='explorer'] .cds--tree-node").length > 0, null, 20000);
  await frames(page);
  if (only.length === 0 || only.includes("views")) {
    const views = await page.evaluate(() => [...document.querySelectorAll(".wb-rail-item[data-view]")].map((item) => item.dataset.view));
    for (const view of views) {
      await page.locator(`.wb-rail-item[data-view="${view}"]`).click();
      if (!(await settled(page, (view) => !!document.querySelector(`.wb-view[data-view="${view}"][data-placed="here"]`)?.checkVisibility(), view, 5000))) continue;
      await settled(page, (view) => !document.querySelector(`.wb-view[data-view="${view}"] .cds--skeleton, .wb-view[data-view="${view}"] cds-skeleton-text`), view, 5000);
      const selector = `.wb-layer > .wb-view[data-view="${view}"][data-placed="here"]`;
      await measure(page, width, `the ${view} view`, { root: selector, pane: selector });
    }
  }
  for (const surface of surfaces) {
    const opened = await surface.open(page).then((said) => said ?? "open", (error) => `failed: ${String(error).split("\n")[0]}`);
    if (opened === "absent") continue;
    if (opened !== "open") {
      check(`${width}, ${surface.name}: opens`, false, opened);
      await escape(page);
      continue;
    }
    await frames(page);
    await measure(page, width, surface.name, surface);
    if (!surface.name.startsWith("store")) await escape(page);
  }
  check(`${width}: no page errors`, errors.length === 0, errors.join(" | "));
  await page.close();
}

await browser.close();
child.kill("SIGTERM");
const failed = results.filter((result) => !result.ok);
console.log(`${tally.findings} findings; ${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length > 0 ? 1 : 0);
