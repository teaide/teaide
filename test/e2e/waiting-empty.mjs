// Waiting for you with nothing connected (board M, `empty` and `empty-feed`) on a fresh scratch repository whose
// integrations leave out every source Waiting for you reads, with a copy of the example store. At 1440: the tile on
// Home's first page says nothing waits yet, with no count, names Sentry, GitHub, Linear and Grafana, and offers
// Connect from the Store; Edit home takes it off and puts it back; opened, the page lists what each source brings,
// in order; Connect from the Store opens the Store on its integrations, the apps that feed Waiting for you, from the
// page and from the tile. At 390 and 320: the tile hugs its content, without the row of marks, its button 44 px tall, the
// next tile right under it, and no tile text is cut or ellipsised. No page errors.
// Usage: node waiting-empty.mjs [build dir] [screenshots dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
import { cpSync, mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});

const sources = ["sentry", "github", "linear", "grafana", "datadog", "stripe"];
const feeders = ["atlassian", "cloudflare", "datadog", "github", "gitlab", "grafana", "linear", "netlify", "notion", "sentry", "stripe", "supabase"];
const scratch = mkdtempSync(join(tmpdir(), "teaide-waiting-empty-"));
const project = join(scratch, "shop");
const store = join(scratch, "store");
mkdirSync(join(project, ".teaide"), { recursive: true });
const git = (...args) => execFileSync("git", ["-C", project, ...args], { stdio: "ignore" });
git("init", "-q", "-b", "main");
writeFileSync(join(project, "README.md"), "# shop\n");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "add", "README.md");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-q", "-m", "start");
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
const catalog = JSON.parse(execFileSync(join(build, "integrations/teaide_mcp.exe"), ["catalog"], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }));
catalog.integrations = catalog.integrations.filter((entry) => !sources.includes(entry.name));
writeFileSync(join(project, ".teaide/integrations.json"), JSON.stringify(catalog));
cpSync(join(root, "examples/store"), store, { recursive: true });
mkdirSync(join(process.env.TEAIDE_CONFIG, "workspace"), { recursive: true });
writeFileSync(
  join(process.env.TEAIDE_CONFIG, "workspace/settings.json"),
  JSON.stringify({ "store.sources": [{ name: "examples", at: store, key: "ed25519:JyZrqD5aPk5J3uDj_6msy-yIv0B-XYOGtxCD0PL8794" }] }),
);

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_KEY_STORE: "file" },
});
process.on("exit", () => child.kill());
const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice(8))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const opened = async (width, height, phone) => {
  const page = await (await browser.newContext({ viewport: { width, height }, isMobile: phone, hasTouch: phone, deviceScaleFactor: 2 })).newPage();
  page.on("pageerror", (e) => errors.push(`${e}\n${e.stack ?? ""}`));
  return page;
};
const settled = (on, fn, arg, timeout = 15000) => on.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shoot = async (on, name) => {
  if (shots) {
    mkdirSync(shots, { recursive: true });
    await on.screenshot({ path: join(shots, `${name}.png`) });
  }
};
const home = async (on) => {
  await on.goto(`${url}&workspace=home`, { timeout: 120000 });
  return settled(on, () => !!document.querySelector("x-pages > .hs-widgets:first-child .hs-wait-none .hs-wait-say"), null, 90000);
};

const calm = (on) =>
  settled(
    on,
    () => {
      const words = (node) => node?.innerText.replace(/\s+/g, " ").trim() ?? "";
      const tile = (key) => words(document.querySelector(`.hs-cell [data-widget="${key}"]`)?.closest(".hs-widget"));
      return /shop · main/.test(words(document.querySelector(".hs-place"))) && !!document.querySelector("[data-account]") && /No test run yet/.test(tile("view:tests")) && /main/.test(tile("view:git")) && /Working tree clean/.test(tile("view:git"));
    },
    null,
    60000,
  );
const page = await opened(1440, 900, false);
check("the empty tile is on Home's first page", await home(page));
const tile = await page.evaluate(() => {
  const face = document.querySelector(".hs-wait-none");
  return {
    say: face.querySelector(".hs-wait-say").textContent,
    why: face.querySelector(".hs-wait-why").textContent,
    count: !!face.querySelector(".hs-wait-count"),
    button: face.querySelector("[data-connect]").textContent,
    offer: [...face.querySelectorAll(".hs-wait-offer > span")].map((span) => span.textContent.trim()),
    marks: [...face.querySelectorAll(".hs-wait-offer img")].map((img) => img.getAttribute("src")),
    edge: getComputedStyle(face.closest(".hs-widget")).borderTopColor,
    edgeWidth: getComputedStyle(face.closest(".hs-widget")).borderTopWidth,
  };
});
check("it says plainly that nothing waits yet, with no count", tile.say === "Nothing waits for you yet." && !tile.count, JSON.stringify(tile));
check(
  "it names the first four sources and offers one action",
  tile.why === "Connect Sentry, GitHub, Linear or Grafana, and what needs you there lands here, newest first." && tile.button === "Connect from the Store",
  `${tile.why} | ${tile.button}`,
);
check(
  "the row of marks: Sentry, GitHub, Linear, Grafana, and more in the Store",
  tile.offer.join(",") === "Sentry,GitHub,Linear,Grafana,and more in the Store" && tile.marks.join(",") === ["sentry", "github", "linear", "grafana"].map((name) => `/icons/apps/${name}.svg`).join(","),
  tile.offer.join(","),
);
check("every mark loads", await settled(page, () => [...document.querySelectorAll(".hs-wait-none img")].every((img) => img.complete && img.naturalWidth > 0), null, 10000));
check("with nothing waiting the top edge is not magenta (no status colour at zero, board M)", tile.edgeWidth === "0px" || tile.edge !== "rgb(255, 126, 182)", tile.edge + " " + tile.edgeWidth);
check("Home settles: the place with its branch, Sign in, the tests and the branch tiles", await calm(page), await page.evaluate(() => [...document.querySelectorAll(".hs-widget")].map((tile) => tile.innerText.replace(/\s+/g, " ")).join(" | ") + " | " + (document.querySelector(".hs-place")?.innerText ?? "")));
const fit = await page.evaluate(() => {
  const face = document.querySelector(".hs-wait-none");
  const tile = face.closest(".hs-widget").getBoundingClientRect();
  const offer = face.querySelector(".hs-wait-offer").getBoundingClientRect();
  return { height: Math.round(tile.height), under: Math.round(tile.bottom - offer.bottom) };
});
check("the tile is the board's 280 px, the row of marks 18 px from its foot", fit.height === 280 && fit.under <= 20, JSON.stringify(fit));
await shoot(page, "built-empty-1440");

await page.locator("[data-edit-home]").click();
const key = await page.evaluate(() => document.querySelector(".hs-wait-none").closest(".hs-cell").querySelector("[data-widget]").dataset.widget);
check("Edit home offers to remove it", await settled(page, (key) => !!document.querySelector(`.hs-remove[data-remove="${key}"]`), key, 5000), key);
await page.locator(`.hs-remove[data-remove="${key}"]`).dispatchEvent("click");
check("removing takes it off Home and offers it to add back", await settled(page, (key) => !document.querySelector(`.hs-cell [data-widget="${key}"]`) && !!document.querySelector(`[data-add="${key}"]`), key, 10000));
await page.locator(`[data-add="${key}"]`).dispatchEvent("click");
check("adding puts it back, still empty", await settled(page, (key) => !!document.querySelector(`.hs-cell [data-widget="${key}"] .hs-wait-none`), key, 10000));
await page.locator("[data-edit-home]").click();

await page.locator(".hs-wait-none .hs-wait-say").click();
check("the tile opens the page", await settled(page, () => !!document.querySelector(".hs-wait-feed .hs-wait-brings"), null, 20000));
await settled(page, () => [...document.querySelectorAll(".hs-wait-brings img")].every((img) => img.complete && img.naturalWidth > 0), null, 10000);
const feed = await page.evaluate(() => ({
  lede: document.querySelector(".hs-wait-feed .hs-wait-lede").textContent,
  rows: [...document.querySelectorAll(".hs-wait-brings > li")].map((row) => row.innerText.replace(/\s+/g, " ").trim()),
  chips: document.querySelectorAll(".hs-wait-feed .hs-wait-chip").length,
  connect: document.querySelector(".hs-wait-feed [data-connect]").textContent,
}));
check("the page says nothing waits: no service is connected", feed.lede === "Nothing waits for you yet: no service is connected." && feed.chips === 0, feed.lede);
check(
  "it lists what each source brings, in order",
  feed.rows.join(" | ") ===
    "Sentry New issues and regressions | GitHub Review requests and failed checks | Linear Issues assigned to you | Grafana Alerts that start firing | Datadog Monitors that start alerting | Stripe Failed payments",
  feed.rows.join(" | "),
);
await shoot(page, "built-empty-feed-1440");

const integrations = async (on) =>
  settled(
    on,
    (feeders) => {
      const chip = document.querySelector('#store [data-kind="integrations"]');
      return chip?.getAttribute("aria-pressed") === "true" && document.querySelectorAll("#store .store-row").length === feeders.length;
    },
    feeders,
    60000,
  );
await page.locator(".hs-wait-feed [data-connect]").click();
check("Connect from the Store opens the Store on its integrations, the apps that feed Waiting for you", await integrations(page), await page.evaluate(() => document.querySelector("#store")?.innerText.slice(0, 300) ?? "no store"));
const listed = await page.evaluate(() => [...document.querySelectorAll("#store .store-row")].map((row) => row.innerText.split("\n")[0].trim()));
check("only those apps", listed.length === feeders.length && !listed.some((title) => /Snake|Playwright|Postgres|AWS/.test(title)), listed.join(", "));
await shoot(page, "built-empty-store-1440");

check("back on Home", await home(page));
await page.locator(".hs-wait-none [data-connect]").click();
check("the tile's own Connect from the Store opens the Store on its integrations too", await integrations(page));

const phone = await opened(390, 844, true);
check("390: the empty tile on the phone's first page", await home(phone));
await phone.waitForTimeout(1000);
const small = await phone.evaluate(() => {
  const face = document.querySelector(".hs-wait-none");
  const box = face.closest(".hs-widget").getBoundingClientRect();
  return {
    inside: box.left >= 0 && box.right <= innerWidth,
    marks: getComputedStyle(face.querySelector(".hs-wait-offer")).display,
    button: Math.round(face.querySelector("[data-connect]").getBoundingClientRect().height),
    cut: [...face.querySelectorAll("p, span")].some((node) => node.scrollWidth > node.clientWidth + 1 && getComputedStyle(node).overflow === "hidden"),
    wide: document.documentElement.scrollWidth <= innerWidth,
  };
});
check("390: it fits, without the row of marks, its button 44 px tall, no text cut", small.inside && small.marks === "none" && small.button >= 44 && !small.cut && small.wide, JSON.stringify(small));
check("390: Home settles", await calm(phone));
const tiled = (on) =>
  on.evaluate(() => {
    const box = (node) => node.getBoundingClientRect();
    const tiles = [...document.querySelectorAll("x-pages > .hs-widgets:first-child .hs-widget")];
    const cut = tiles.flatMap((tile) =>
      [...tile.querySelectorAll("*")]
        .filter((node) => node.offsetParent && [...node.childNodes].some((child) => child.nodeType === 3 && child.textContent.trim()))
        .filter((node) => node.scrollWidth > node.clientWidth + 1 || getComputedStyle(node).textOverflow === "ellipsis" && node.scrollWidth > node.clientWidth || [box(node.closest(".hs-widget-face") ?? tile)].some((clip) => box(node).bottom > clip.bottom + 1 || box(node).top < clip.top - 1 || box(node).right > clip.right + 1))
        .map((node) => node.textContent.trim()),
    );
    const wait = box(document.querySelector(".hs-wait-none").closest(".hs-widget"));
    const connect = box(document.querySelector(".hs-wait-none [data-connect]"));
    const tests = box(document.querySelector('.hs-cell [data-widget="view:tests"]').closest(".hs-widget"));
    return { cut, under: Math.round(wait.bottom - connect.bottom), gap: Math.round(tests.top - wait.bottom), height: Math.round(wait.height) };
  });
const hugged = await tiled(phone);
check("390: the empty tile hugs its content, the tests tile right under it", hugged.under <= 16 && hugged.gap === 16, JSON.stringify(hugged));
check("390: no tile text is cut or ellipsised", hugged.cut.length === 0, JSON.stringify(hugged.cut));
const narrow = await opened(320, 640, true);
check("320: the empty tile on the phone's first page", await home(narrow));
check(
  "320: Home settles; on a short screen a tile shows the lines that fit whole",
  await settled(narrow, () => [...document.querySelectorAll(".hs-widget")].map((tile) => tile.innerText).join(" ").includes("No test run yet") && !!document.querySelector("[data-account]"), null, 60000),
);
const tight = await tiled(narrow);
check("320: the empty tile hugs its content, no tile text cut or ellipsised", tight.under <= 16 && tight.gap === 16 && tight.cut.length === 0, JSON.stringify(tight));
await narrow.context().close();
await shoot(phone, "built-empty-390");
await phone.locator(".hs-wait-none .hs-wait-say").tap();
check("390: the page opens", await settled(phone, () => !!document.querySelector(".hs-wait-feed .hs-wait-brings"), null, 20000));
const button = await phone.evaluate(() => {
  const box = document.querySelector(".hs-wait-feed [data-connect]").getBoundingClientRect();
  const column = document.querySelector(".hs-wait-feed").getBoundingClientRect();
  return { full: Math.abs(box.width - column.width) < 1, wide: document.documentElement.scrollWidth <= innerWidth };
});
check("390: Connect from the Store spans the page, nothing wider than the phone", button.full && button.wide, JSON.stringify(button));
await shoot(phone, "built-empty-feed-390");

check("no page errors", errors.length === 0, errors.join("\n").slice(0, 2000));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
