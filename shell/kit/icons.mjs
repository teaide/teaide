// Draws the PWA icons in shell/www/icons from Carbon's `cafe` glyph (@carbon/icons, Apache-2.0) on Carbon g100's
// background: the app icons, a maskable one with the glyph inside the safe zone, Apple's touch icon and a monochrome
// notification badge. Run after changing them: node shell/kit/icons.mjs (it uses test/e2e's playwright-core).
import { createRequire } from "node:module";
import { mkdirSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const require = createRequire(join(here, "../../test/e2e/package.json"));
const { chromium } = require("playwright-core");
const { toString } = require(join(here, "../node_modules/@carbon/icon-helpers/lib/index.js"));
const cafe = (await import(join(here, "../node_modules/@carbon/icons/es/cafe/32.js"))).default;
const out = resolve(here, "../www/icons");
mkdirSync(out, { recursive: true });

const glyph = (fill) => toString({ ...cafe, attrs: { ...cafe.attrs, fill, width: "100%", height: "100%" } });
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage();
const draw = async (name, size, { background, fill, share }) => {
  await page.setViewportSize({ width: size, height: size });
  await page.setContent(
    `<style>html,body{margin:0;background:${background}}div{position:fixed;inset:${((1 - share) / 2) * 100}%;display:grid}svg{display:block}</style><div>__GLYPH__</div>`.replace("__GLYPH__", glyph(fill)),
  );
  await page.screenshot({ path: join(out, name), omitBackground: background === "transparent" });
};
const dark = { background: "#161616", fill: "#f4f4f4" };
await draw("icon-192.png", 192, { ...dark, share: 0.62 });
await draw("icon-512.png", 512, { ...dark, share: 0.62 });
await draw("maskable-512.png", 512, { ...dark, share: 0.46 });
await draw("apple-touch-icon.png", 180, { ...dark, share: 0.6 });
await draw("badge-96.png", 96, { background: "transparent", fill: "#ffffff", share: 0.8 });
await browser.close();
console.log(`icons written to ${out}`);
