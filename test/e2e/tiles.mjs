// The Live tiles start screen's geometry at six widths, the palette dropped from the command centre, and D97: a
// definition in a library outside the project (the npx cache's TypeScript) opens read-only with no error toast, and
// no path outside the project ever reaches the palette's results. Measured from the DOM, never from a picture.
// Usage: node tiles.mjs [build dir]
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};

const home = mkdtempSync(join(tmpdir(), "teaide-tiles-home-"));
const library = join(home, ".npm/_npx/fd6c/node_modules/typescript/lib");
mkdirSync(library, { recursive: true });
writeFileSync(join(library, "lib.dom.d.ts"), "declare var document: Document;\n");
writeFileSync(join(home, "notes.txt"), "not a library\n");
const project = mkdtempSync(join(tmpdir(), "teaide-tiles-geometry-"));
const deep = join(project, "src/components/navigation/sidebar/sections");
mkdirSync(deep, { recursive: true });
writeFileSync(join(project, "a.ts"), "export const a = document;\n");
writeFileSync(join(deep, "workspace-switcher.ts"), "export const switcher = 1;\n");
writeFileSync(join(project, "README.md"), "# Geometry\n");
for (const args of [["init", "-q", "-b", "main"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "init"]]) execFileSync("git", args, { cwd: project });
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });

const config = mkdtempSync(join(tmpdir(), "teaide-config-"));
const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, HOME: home, npm_config_cache: "", TEAIDE_CONFIG: config, TEAIDE_TRUST: "yes", TEAIDE_KEYCHAIN: "off" },
});
process.on("exit", () => child.kill());
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];

const measure = (page) =>
  page.evaluate(() => {
    const box = (element) => element.getBoundingClientRect();
    const screen = document.querySelector(".st-screen");
    const padding = parseFloat(getComputedStyle(screen).paddingInlineStart);
    const grids = [...document.querySelectorAll(".st-groups .st-grid:not(.st-grid-new)")].filter((grid) => grid.querySelector(".st-tile"));
    const gap = parseFloat(getComputedStyle(document.querySelector(".st-groups")).getPropertyValue("--st-gap")) * parseFloat(getComputedStyle(document.documentElement).fontSize);
    const groups = grids.map((grid) => {
      const rect = box(grid);
      const across = Number(grid.dataset.across);
      const pitch = (rect.width + gap) / across;
      const head = grid.closest(".st-group")?.querySelector(".st-group-name");
      const text = head ? [...head.childNodes].find((node) => node.nodeType === Node.TEXT_NODE && node.textContent.trim()) ?? head.querySelector("span") ?? head : null;
      const range = document.createRange();
      if (text) range.selectNodeContents(text);
      return {
        left: rect.left,
        right: rect.right,
        top: rect.top,
        width: rect.width,
        pitch,
        titleLeft: text ? range.getBoundingClientRect().left : rect.left,
        offGrid: [...grid.querySelectorAll(":scope > .st-tile")].filter((tile) => {
          const off = (box(tile).left - rect.left) / pitch;
          return Math.abs(off - Math.round(off)) * pitch > 1;
        }).length,
      };
    });
    const lines = [...document.querySelectorAll(".st-tile .st-name, .st-tile .st-note, .st-medium .st-heading, .st-tail > span")].filter((line) => line.checkVisibility());
    const wrapped = lines.filter((line) => line.getBoundingClientRect().height > parseFloat(getComputedStyle(line).lineHeight) * 1.4 + 1).map((line) => line.textContent);
    return {
      width: innerWidth,
      scroll: document.documentElement.scrollWidth,
      padding,
      gap,
      groups,
      wrapped,
      tooltips: document.querySelectorAll(".st-tile[title]").length,
    };
  });

for (const width of [320, 390, 768, 1024, 1440, 1920]) {
  const phone = width <= 480;
  const page = await browser.newPage({ viewport: { width, height: 900 } });
  page.on("pageerror", (error) => errors.push(`${width}: ${error}`));
  await page.goto(`${url}&workspace=tiles${phone ? "&form=phone&arrangement=workbench" : ""}`);
  await page.waitForSelector(".st-groups .st-tile", { timeout: 30000 });
  await page.waitForTimeout(1500);
  const m = await measure(page);
  check(`${width}: nothing scrolls sideways`, m.scroll <= m.width, `${m.scroll}`);
  check(`${width}: every tile sits on its group's column lines`, m.groups.every((group) => group.offGrid === 0));
  check(`${width}: one 8 px gutter`, Math.abs(m.gap - 8) < 0.5, `${m.gap}`);
  check(`${width}: each group's title starts on the grid's edge`, m.groups.every((group) => Math.abs(group.titleLeft - group.left) <= 1), m.groups.map((group) => `${group.titleLeft.toFixed(1)}/${group.left.toFixed(1)}`).join(" "));
  const rows = [...new Set(m.groups.map((group) => Math.round(group.top)))].map((top) => m.groups.filter((group) => Math.round(group.top) === top).sort((a, b) => a.left - b.left));
  const first = rows[0];
  const spaced = rows.every((row) => row.slice(1).every((group, at) => Math.abs(group.left - row[at].right - (group.pitch + m.gap)) <= 1));
  check(`${width}: groups side by side are one empty cell apart`, spaced);
  const leftMargin = first[0].left;
  const rightMargin = m.width - first[first.length - 1].right;
  check(`${width}: the groups fill the width or sit centred, with no empty side`, Math.abs(leftMargin - rightMargin) <= 2 && Math.min(leftMargin, rightMargin) >= m.padding - 1, `${leftMargin.toFixed(1)} | ${rightMargin.toFixed(1)}`);
  if (phone) check(`${width}: a phone shows one column of groups`, rows.every((row) => row.length === 1));
  if (width === 1440) check("1440: two groups stand side by side", first.length === 2);
  check(`${width}: no tile line wraps`, m.wrapped.length === 0, m.wrapped.join(" | "));
  check(`${width}: no tile carries a native tooltip`, m.tooltips === 0);

  await page.keyboard.press("Meta+p");
  await page.waitForSelector(".wb-palette cds-search", { timeout: 10000 });
  await page.waitForTimeout(400);
  const placed = await page.evaluate(() => {
    const field = document.querySelector(".st-search").getBoundingClientRect();
    const palette = document.querySelector(".wb-palette").getBoundingClientRect();
    const hints = document.querySelector(".wb-palette .palette-hints");
    return { field: { left: field.left, top: field.top, width: field.width }, palette: { left: palette.left, top: palette.top, right: palette.right, width: palette.width }, hints: hints && hints.checkVisibility() ? hints.getBoundingClientRect().height : 0 };
  });
  if (placed.field.width > 40) check(`${width}: the palette opens on the command centre, its left edge on the field's`, Math.abs(placed.palette.left - placed.field.left) <= 1 && Math.abs(placed.palette.top - placed.field.top) <= 1, JSON.stringify(placed));
  check(`${width}: the palette stays 16 px inside the window`, placed.palette.left >= 15 && placed.palette.right <= width - 15, JSON.stringify(placed.palette));
  check(`${width}: the palette's hints are one line or none`, placed.hints <= 40, `${placed.hints}`);
  await page.close();
}

// D97: the definition of `document` lives in the npx cache's lib.dom.d.ts
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
page.on("pageerror", (error) => errors.push(`d97: ${error}`));
await page.goto(`${url}&workspace=tiles`);
await page.waitForSelector(".st-groups .st-tile", { timeout: 30000 });
await page.keyboard.press("Meta+p");
await page.waitForSelector(".wb-palette cds-search");
await page.keyboard.type("a.ts");
await page.waitForTimeout(600);
await page.keyboard.press("Enter");
await page.waitForSelector("x-editor", { timeout: 15000 });
const faults = () => page.evaluate(() => [...document.querySelectorAll('#notices cds-toast-notification[kind="error"]')].map((toast) => toast.getAttribute("subtitle")));
for (const path of [join(library, "lib.dom.d.ts"), join(home, "notes.txt")])
  await page.evaluate((path) => document.querySelector("x-editor").dispatchEvent(new CustomEvent("editor-open", { detail: { path, line: 1, column: 1 }, bubbles: true })), path);
await page.waitForTimeout(2500);
check("D97: a library's definition opens with no error toast, and an outside path is refused quietly", (await faults()).length === 0, JSON.stringify(await faults()));
check("D97: the library file is open", await page.evaluate(() => /declare var document/.test([...document.querySelectorAll("x-editor")].map((editor) => editor.textContent + (editor.shadowRoot?.textContent ?? "")).join(" "))));
await page.keyboard.press("Meta+Escape");
await page.waitForTimeout(800);
await page.keyboard.press("Meta+p");
await page.waitForSelector(".wb-palette cds-search");
await page.waitForTimeout(800);
const listed = await page.evaluate(() => [...document.querySelectorAll(".wb-palette [role=option]")].map((row) => row.textContent));
check("D97: no path outside the project reaches the palette", listed.length > 0 && listed.every((text) => !/\.npm|_npx|notes\.txt|^\s*[\/~]/.test(text)), listed.slice(0, 4).join(" | "));
const long = listed.find((text) => /workspace-switcher/.test(text)) ?? "";
check("the palette puts a file's name before its folder", /^workspace-switcher\.ts/.test(long.trim()), long);

check("no page errors", errors.length === 0, errors.join("\n"));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
