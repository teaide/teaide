// Draws TeaIDE.app's icon, packaging/macos/AppIcon.icns, from AppIcon.svg beside it: a tea cup and a leaf in Carbon's
// gray 100, gray 10 and teal on macOS's icon grid. It renders each size of the iconset in headless Chrome (test/e2e's
// playwright-core, as shell/kit/icons.mjs does) and packs them with iconutil. Run after changing the SVG:
// node packaging/macos/icon.mjs [preview.png]
import { createRequire } from "node:module";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, copyFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const require = createRequire(join(here, "../../test/e2e/package.json"));
const { chromium } = require("playwright-core");
const svg = readFileSync(join(here, "AppIcon.svg"), "utf8");
const scratch = mkdtempSync(join(tmpdir(), "teaide-icon-"));
const iconset = join(scratch, "AppIcon.iconset");
execFileSync("mkdir", ["-p", iconset]);
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
for (const points of [16, 32, 128, 256, 512])
  for (const scale of [1, 2]) {
    const pixels = points * scale;
    await page.setViewportSize({ width: pixels, height: pixels });
    await page.setContent(`<style>html,body{margin:0;background:transparent}svg{display:block;width:${pixels}px;height:${pixels}px}</style>${svg}`);
    await page.screenshot({ path: join(iconset, `icon_${points}x${points}${scale === 2 ? "@2x" : ""}.png`), omitBackground: true });
  }
await browser.close();
execFileSync("iconutil", ["--convert", "icns", "--output", join(here, "AppIcon.icns"), iconset]);
if (process.argv[2]) copyFileSync(join(iconset, "icon_512x512@2x.png"), process.argv[2]);
rmSync(scratch, { recursive: true, force: true });
console.log(`icon written to ${join(here, "AppIcon.icns")}`);
