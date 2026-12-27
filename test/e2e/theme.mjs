// The theme (docs/home.md): dark until the person chooses in Edit home, whatever the device is set to. Light, or the
// device's own setting, shows at once, stays after a reload and in a window on another port, and leaves every text on
// Home, in Chats and in the Editor readable, at 1440 and at 390.
// Usage: node theme.mjs [build dir] [screenshots dir]
import "./lifetime.mjs";
import { chromium } from "playwright-core";
import { execFileSync, spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const build = resolve(process.argv[2] ?? join(here, "../../_build/default"));
const shots = process.argv[3];
let failed = 0;
const check = (name, ok, detail = "") => {
  if (!ok) failed += 1;
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-theme-")));
const home = join(scratch, "home");
const state = join(scratch, "state");
const written = (path, text, mode) => {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, text);
  if (mode) chmodSync(path, mode);
};
written(join(home, ".ssh", "config"), "Host devbox\n  HostName devbox.lan\n  User dev\n\nHost dev-arm\n  HostName dev-arm.lan\n  User ci\n");
const ssh = join(scratch, "ssh");
written(ssh, `#!/bin/sh\nfor given in "$@"; do [ "$given" = "-G" ] && exec /usr/bin/ssh -F "${join(home, ".ssh/config")}" "$@"; done\nexit 255\n`, 0o755);
const project = join(home, "dev", "api");
for (const file of ["src/billing/refund.ml", "test/billing/refund_test.ml", "src/session/refresh.ml"]) written(join(project, file), "let () = ()\n");
execFileSync("git", ["-C", project, "init", "-q", "-b", "main"]);
execFileSync("git", ["-C", project, "add", "."]);
execFileSync("git", ["-C", project, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-q", "-m", "Fixture"]);
const drawn = {
  "Why is refund slow?": `One line rounds twice:

\`\`\`suggestion src/billing/refund.ml
-  let resolution = Some (Time.minutes 1) in
+  let resolution = Some resolution in
\`\`\`

\`\`\`chart Refund latency · ms, last hour
time, p95, p50
13:25, 300, 120
14:05, 320, 125
14:25, 690, 270
limit SLO 500
\`\`\``,
};
const replay = join(scratch, "replay.json");
written(replay, JSON.stringify({ questions: [...Object.entries(drawn).map(([question, reply]) => ({ question, turns: Array.from({ length: 3 }, () => ({ reply })) })), { question: "quarterly invoice export", turns: Array.from({ length: 4 }, () => ({ reply: "There is no invoice export yet." })) }] }));
const model = JSON.stringify({ provider: "replay", script: replay });
written(join(project, ".teaide", "model.json"), model);
written(join(state, "launcher", ".teaide", "model.json"), model);

const website = join(home, "dev", "website");
written(join(website, "index.html"), "<h1>Website</h1>\n");
const checkout = { path: website, head: "unversioned", kind: "main_folder", owner: "persons" };
const now = Date.now() / 1000;
const chat = (id, title, state, touched) => ({ session: ["thread", { conversation: "01M9P0305GD9RP34Y3C4KZGH" + id }], title, state, last_model: "replay", place: { project: website, name: "website", kind: "folder", checkout }, filing: "kept", touched });
written(
  join(state, "chats/projects/website.json"),
  JSON.stringify({
    project: { key: website, name: "website", folder: website, kind: "folder", checkouts: [checkout] },
    chats: [
      chat("S1", "Slow orders query", "done", now - 2 * 3600 - 60),
      chat("S2", "Refund rounding", ["needs_you", { decision: "d1", question: "Round half up?", options: ["Yes", "No"] }], now - 3 * 3600),
      chat("S3", "Refactor the session store", "done", now - 30 * 3600),
    ],
  }),
);
const env = { ...process.env, HOME: home, TEAIDE_HOME: state, TEAIDE_CONFIG: join(scratch, "config"), XDG_CONFIG_HOME: join(scratch, "xdg"), TEAIDE_SSH: ssh, TEAIDE_KEYCHAIN: "off", TEAIDE_TRUST: "yes" };
const core = join(build, "core/bin/main.exe");
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
try {
  const url = JSON.parse(execFileSync(core, ["open", project, "--json"], { env, encoding: "utf8", timeout: 120000 })).project.url;
  const opened = async (options) => {
    const page = await (await browser.newContext({ colorScheme: "dark", reducedMotion: "reduce", ...options })).newPage();
    page.on("pageerror", (error) => errors.push(String(error)));
    await page.goto(url);
    await page.locator("#hs-ask-top").waitFor({ timeout: 60000 });
    return page;
  };
  const page = await opened({ viewport: { width: 1440, height: 900 }, colorScheme: "light" });
  const shoot = async (on, name) => shots && (await on.screenshot({ path: join(shots, `theme-${name}.png`) }));
  const shown = (on) =>
    on.evaluate(() => ({
      theme: document.documentElement.dataset.theme,
      bar: document.querySelector('meta[name="theme-color"]').content,
      ground: getComputedStyle(document.documentElement).backgroundColor,
    }));
  const is = (seen, theme, bar) => seen.theme === theme && seen.bar === bar;
  const themed = async (on, theme) => on.waitForFunction((wanted) => document.documentElement.dataset.theme === wanted, theme, { timeout: 5000 }).then(() => true, () => false);
  const picks = async (on, name) => on.locator(".hs-looks [data-pick]").getByText(name, { exact: true }).click();
  // The texts on screen whose colour is too close to what they stand on: 4.5:1, or 3:1 from 24 px (WCAG AA).
  const faint = (on) =>
    on.evaluate(() => {
      const canvas = Object.assign(document.createElement("canvas"), { width: 1, height: 1 }).getContext("2d", { willReadFrequently: true });
      const read = (colour) => {
        canvas.clearRect(0, 0, 1, 1);
        canvas.fillStyle = colour;
        canvas.fillRect(0, 0, 1, 1);
        const [r, g, b, a] = canvas.getImageData(0, 0, 1, 1).data;
        return [r, g, b, a / 255];
      };
      const over = ([r, g, b, a], [x, y, z]) => [r * a + x * (1 - a), g * a + y * (1 - a), b * a + z * (1 - a), 1];
      const weight = ([r, g, b]) => [r, g, b].map((part) => part / 255).map((part) => (part <= 0.03928 ? part / 12.92 : ((part + 0.055) / 1.055) ** 2.4)).reduce((sum, part, at) => sum + part * [0.2126, 0.7152, 0.0722][at], 0);
      const grounded = (element) => {
        const behind = element.parentElement ?? element.getRootNode().host;
        const own = read(getComputedStyle(element).backgroundColor);
        return own[3] === 1 ? own : over(own, behind ? grounded(behind) : [255, 255, 255, 1]);
      };
      const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      const found = [];
      for (let text = walker.nextNode(); text; text = walker.nextNode()) {
        const element = text.parentElement;
        if (text.data.trim() === "" || element.closest("[disabled], [inert], svg, script, style") || !element.checkVisibility({ opacityProperty: true, visibilityProperty: true })) continue;
        const range = document.createRange();
        range.selectNodeContents(text);
        const box = range.getBoundingClientRect();
        const top = document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2);
        if (box.width < 2 || top === null || !(element.contains(top) || top.contains(element))) continue;
        const style = getComputedStyle(element);
        const ground = grounded(element);
        const [ink, under] = [weight(over(read(style.color), ground)), weight(ground)];
        const ratio = (Math.max(ink, under) + 0.05) / (Math.min(ink, under) + 0.05);
        if (ratio < (parseFloat(style.fontSize) >= 24 ? 3 : 4.5) - 0.05) found.push(`${text.data.trim().slice(0, 30)} ${ratio.toFixed(1)} ${style.color} on ${ground.map(Math.round).slice(0, 3)} .${element.className}`);
      }
      return found;
    });
  const readable = async (on, what) => {
    await on.waitForTimeout(400);
    const seen = await faint(on);
    check(`${what}: every text is readable`, seen.length === 0, seen.join(" | "));
  };

  check("dark until the person chooses, on a light computer too", is(await shown(page), "g100", "#161616"), JSON.stringify(await shown(page)));
  await readable(page, "Home, dark");
  check("and no switch stands on Home itself", (await page.locator(".hs-looks").count()) === 0);
  await page.locator("[data-edit-home]").first().click();
  await page.locator(".hs-looks [role=radio]").nth(2).waitFor({ timeout: 10000 });
  const words = await page.locator(".hs-looks [role=radio]").evaluateAll((all) => all.map((each) => [each.textContent, each.getAttribute("aria-checked")].join(" ")));
  check("Edit home offers the three, the current one marked", words.join(", ") === "Dark true, Light false, Like this computer false", words.join(", "));
  await picks(page, "Light");
  check("Light shows at once", await themed(page, "g10"));
  const light = await shown(page);
  check("the page and the window's bar with it", is(light, "g10", "#f0f0f0") && light.ground === "rgb(240, 240, 240)", JSON.stringify(light));
  await readable(page, "Edit home, light");
  await shoot(page, "edit-1440");
  await page.locator("[data-edit-home]").first().click();
  await readable(page, "Home, light");
  await shoot(page, "home-1440");
  await page.evaluate(() => localStorage.clear());
  await page.reload();
  await page.locator("#hs-ask-top").waitFor({ timeout: 60000 });
  check("a window on another port, which shares only the cookie, opens light", is(await shown(page), "g10", "#f0f0f0"));
  await page.context().clearCookies();
  await page.reload();
  await page.locator("#hs-ask-top").waitFor({ timeout: 60000 });
  check("and a browser that dropped the cookie does too", is(await shown(page), "g10", "#f0f0f0"));

  await page.locator(".hs-dock").getByText("Chats", { exact: true }).click();
  await page.locator(".ch-new").first().waitFor({ timeout: 20000 });
  await readable(page, "Chats, light");
  await shoot(page, "chats-1440");
  await page.getByRole("button", { name: "New chat in api", exact: true }).click();
  await page.locator("#ch-say").fill(Object.keys(drawn)[0]);
  await page.locator("#ch-say").press("Enter");
  const change = page.locator(".ra-lines mark").first();
  await change.waitFor({ timeout: 20000 });
  await page.locator(".ra-chart svg path.line").first().waitFor({ timeout: 20000 });
  await readable(page, "A change and a chart in an answer, light");
  const chart = () => page.locator(".ra-chart [data-carbon-theme], .ra-chart.cds--chart-holder").first().getAttribute("data-carbon-theme");
  check("the chart is drawn in the light theme", (await chart()) === "g10", String(await chart()));
  await page.evaluate(() => TeaideLook.choose("dark"));
  check("and drawn again in the dark one at once", await page.waitForFunction(() => document.querySelector(".ra-chart [data-carbon-theme]")?.dataset.carbonTheme === "g100", null, { timeout: 5000 }).then(() => true, () => false), String(await chart()));
  await page.evaluate(() => TeaideLook.choose("light"));
  await themed(page, "g10");
  await shoot(page, "answer-1440");
  await page.keyboard.press("Meta+k");
  await page.locator(".fd").waitFor({ timeout: 10000 });
  await readable(page, "Search, light");
  await shoot(page, "search-1440");
  await page.keyboard.press("Escape");
  await page.locator("[data-home], .hs-appbar .hs-app-home, .hs-bar-button").first().click();
  await page.locator(".hs-dock").getByText("Editor", { exact: true }).click();
  await page.locator(".ed").first().waitFor({ timeout: 20000 });
  await readable(page, "Editor, light");
  await shoot(page, "editor-1440");
  await page.locator("[data-home], .hs-appbar .hs-app-home, .hs-bar-button").first().click();

  await page.locator('.hs-dock [data-dock="view:terminal"]').first().click();
  await page.locator(".xterm-rows").first().waitFor({ timeout: 30000 });
  const ground = (colour) =>
    page.waitForFunction((wanted) => [...document.querySelectorAll(".xterm-scrollable-element")].some((node) => getComputedStyle(node).backgroundColor === wanted), colour, { timeout: 5000 }).then(() => true, () => false);
  const inked = () => page.locator(".xterm-rows").first().evaluate((rows) => getComputedStyle(rows).color);
  check("a terminal is light with the page", (await ground("rgb(255, 255, 255)")) && (await inked()) === "rgb(22, 22, 22)", await inked());
  await shoot(page, "terminal-1440");
  await page.evaluate(() => TeaideLook.choose("dark"));
  check("and an open one turns dark at once", (await ground("rgb(22, 22, 22)")) && (await inked()) === "rgb(244, 244, 244)", await inked());
  await page.evaluate(() => TeaideLook.choose("light"));
  await themed(page, "g10");
  await page.locator("[data-home], .hs-appbar .hs-app-home, .hs-bar-button").first().click();

  await page.locator("[data-edit-home]").first().click();
  await picks(page, "Like this computer");
  check("Like this computer is light on a light one", is(await shown(page), "g10", "#f0f0f0"));
  await page.emulateMedia({ colorScheme: "dark" });
  check("and turns dark with it, with no reload", await themed(page, "g100"));
  await picks(page, "Light");
  await themed(page, "g10");
  await picks(page, "Dark");
  check("Dark comes back at once", (await themed(page, "g100")) && is(await shown(page), "g100", "#161616"));

  const phone = await opened({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
  await phone.locator("[data-edit-home]").first().click();
  await picks(phone, "Light");
  check("a phone has the switch", await themed(phone, "g10"));
  const boxes = await phone.evaluate(() => [".hs-top [data-search]", ".hs-looks", "#hs-ask-top"].map((part) => document.querySelector(part).getBoundingClientRect()).map(({ top, bottom, left, right }) => ({ top, bottom, left, right })));
  check("on a line of its own, touching nothing", boxes[0].bottom <= boxes[1].top && boxes[1].bottom <= boxes[2].top && boxes[1].left >= 0 && boxes[1].right <= 390, JSON.stringify(boxes));
  check("and says phone", (await phone.locator(".hs-looks").innerText()).includes("Like this phone"));
  await readable(phone, "Edit home on a phone, light");
  await shoot(phone, "edit-390");
  await phone.locator("[data-edit-home]").first().click();
  await readable(phone, "Home on a phone, light");
  await shoot(phone, "home-390");
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  console.error(error);
  for (const context of browser.contexts()) for (const [at, page] of context.pages().entries()) if (shots) await page.screenshot({ path: join(shots, `theme-failed-${at}.png`) }).catch(() => {});
  check("the run finished", false, String(error));
} finally {
  await browser.close();
  spawnSync(core, ["daemon", "stop"], { env, stdio: "ignore", timeout: 30000 });
  rmSync(scratch, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 });
}
process.exit(failed ? 1 : 0);
