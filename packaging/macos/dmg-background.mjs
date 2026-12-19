// Draws the disk image window's background, packaging/macos/dmg-background.tiff, from its board
// (docs/design/mockups/DmgWindow.dc.html, ?s=background): headless Chrome (test/e2e's playwright-core, as icon.mjs
// does) renders it at 1x and 2x, and tiffutil packs both into one picture Finder picks the right size from. It needs
// the shell's fonts (cd shell && npm run kit). Run after changing the board:
// node packaging/macos/dmg-background.mjs [preview-folder]
import { createRequire } from "node:module";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync, copyFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const require = createRequire(join(here, "../../test/e2e/package.json"));
const { chromium } = require("playwright-core");
const board = pathToFileURL(join(here, "../../docs/design/mockups/DmgWindow.dc.html"));
board.search = "?s=background";
const size = { width: 680, height: 440 };
const scratch = mkdtempSync(join(tmpdir(), "teaide-dmg-background-"));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const pictures = [];
for (const scale of [1, 2]) {
  const page = await browser.newPage({ viewport: size, deviceScaleFactor: scale });
  await page.goto(board.href);
  await page
    .waitForFunction(() => [...document.fonts].some((font) => font.family.includes("IBM Plex Sans") && font.status === "loaded"), null, { timeout: 10_000 })
    .catch(() => { throw new Error("IBM Plex Sans did not load; build the shell's fonts first (cd shell && npm run kit)"); });
  await page.evaluate(() => document.fonts.ready);
  const picture = join(scratch, scale === 1 ? "background.png" : "background@2x.png");
  await page.locator(".bg").screenshot({ path: picture });
  pictures.push(picture);
  await page.close();
}
await browser.close();
const tiff = join(here, "dmg-background.tiff");
execFileSync("tiffutil", ["-cathidpicheck", ...pictures, "-out", tiff], { stdio: ["ignore", "ignore", "inherit"] });
if (process.argv[2]) for (const picture of pictures) copyFileSync(picture, join(process.argv[2], picture.split("/").pop()));
rmSync(scratch, { recursive: true, force: true });
console.log(`background written to ${tiff}`);
