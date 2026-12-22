import { chromium, devices } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { start } from "./harness.mjs";

// TeaIDE installed on a phone (a PWA), on Chrome with the iPhone 15 descriptor: the manifest parses and starts on the
// new Home, a paired phone registers the service worker on the loopback address (a secure context), a start without the
// core shows the offline screen and comes back by itself, and with an iPhone 17's safe areas (62 px top, 34 px bottom)
// nothing on Home or in Chats sits under the status bar or the home indicator; in light mode Home, a chat, the page
// and the status bar stay dark, a chat's header sits right under the status bar (390 and an iPhone 17's 402x874) and
// inline code is light on a dark chip. Chrome cannot take display-mode:
// standalone, so the installed iOS layout is proven in the iOS Simulator (docs/collaboration.md, Installing TeaIDE). A tap on the
// home indicator goes Home even when it lands before the page redraws after a pick in the switcher.
// Usage: node pwa.mjs [build]
const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${!ok && detail ? " — " + detail : ""}`);
};
const until = async (probe, timeout = 20000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await Promise.resolve().then(probe).catch(() => null);
    if (value || Date.now() > deadline) return value;
    await new Promise((later) => setTimeout(later, 150));
  }
};

const project = mkdtempSync(join(tmpdir(), "teaide-pwa-"));
const repo = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" }).trim();
repo("init", "-q", "-b", "main");
repo("config", "user.name", "Tester");
repo("config", "user.email", "tester@example.com");
writeFileSync(join(project, "README.md"), "# PWA\n");
repo("add", "-A");
repo("commit", "-qm", "Start");

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"], env: process.env });
const url = await new Promise((ready) => createInterface({ input: child.stdout }).once("line", (line) => ready(line.replace(/^TeaIDE: /, ""))));
const origin = new URL(url).origin;
const token = new URL(url).searchParams.get("token");
const browser = await chromium.launch({ channel: "chrome", headless: true });

const manifest = await (await fetch(`${origin}/manifest.webmanifest`)).json().catch(() => null);
check("the manifest parses", manifest !== null);
check(
  "the manifest installs a standalone app over the whole origin, in Carbon g100",
  manifest?.display === "standalone" && manifest.scope === "/" && manifest.id === "/" && manifest.orientation === "any" && manifest.theme_color === "#161616" && manifest.background_color === "#161616",
  JSON.stringify(manifest),
);
const icons = await Promise.all((manifest?.icons ?? []).map(async (icon) => ({ ...icon, status: (await fetch(new URL(icon.src, `${origin}/`))).status })));
check(
  "the manifest's icons are served: 192, 512 and a maskable 512",
  ["192x192 any", "512x512 any", "512x512 maskable"].every((wanted) => icons.some((icon) => `${icon.sizes} ${icon.purpose}` === wanted && icon.status === 200)),
  JSON.stringify(icons),
);

const desk = await (await browser.newContext()).newPage();
await desk.goto(`${origin}/manifest.webmanifest`);
const minted = await desk.evaluate(
  (token) =>
    new Promise((done) => {
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      socket.onopen = () => socket.send(JSON.stringify({ kind: "device.pair", payload: {} }));
      socket.onmessage = (message) => {
        const frame = JSON.parse(message.data);
        if ((frame.reply ?? frame).kind === "pairing.minted") done((frame.reply ?? frame).payload.code);
      };
    }),
  token,
);

const phoneContext = await browser.newContext({ ...devices["iPhone 15"], viewport: { width: 390, height: 844 }, colorScheme: "light" });
const phone = await phoneContext.newPage();
const errors = [];
phone.on("pageerror", (error) => errors.push(String(error)));
await phone.goto(`${origin}/#pair=${minted}`);
await until(() => phone.locator("#pairing-name-input").isVisible());
await phone.locator("#pairing-submit").first().tap();
check("the phone pairs with a minted code", !!(await until(() => phone.locator(".wb-home").isVisible())));

const started = await phoneContext.newPage();
await started.goto(new URL(manifest?.start_url ?? "/", `${origin}/`).href);
check("the manifest's start_url lands a paired phone on the new Home", !!(await until(() => started.locator(".wb-home .hs-tray").isVisible())));
await started.close();

const worker = await until(() => phone.evaluate(async () => ((await navigator.serviceWorker.getRegistration())?.active?.state === "activated" ? true : null)));
check("the service worker registers on the loopback address", !!worker && (await phone.evaluate(() => window.isSecureContext)));
const kept = await until(() => phone.evaluate(async () => ((await caches.match("offline.html")) && (await caches.match("home.css")) ? true : null)));
check("the service worker keeps the offline screen and the shell's files", !!kept);
check("the service worker never keeps the core's answers", await phone.evaluate(async () => !(await caches.match("/device")) && !(await caches.match("/push-key"))));

await phoneContext.setOffline(true);
const offline = await phoneContext.newPage();
await offline.goto(`${origin}/`).catch(() => null);
const said = await until(() => offline.evaluate(() => document.querySelector(".hs-offline")?.innerText.replace(/\s+/g, " ").trim() || null));
check("a start without the core shows the offline screen", said === "Can't reach your Mac. TeaIDE comes back when it can.", String(said));
await phoneContext.setOffline(false);
check("the offline screen comes back to Home by itself", !!(await until(() => offline.locator(".wb-home .hs-tray").isVisible(), 15000)));
await offline.close();

const cdp = await phoneContext.newCDPSession(phone);
const inset = { top: 62, bottom: 34 };
const emulated = await cdp
  .send("Emulation.setSafeAreaInsetsOverride", { insets: { top: inset.top, topMax: inset.top, bottom: inset.bottom, bottomMax: inset.bottom, left: 0, leftMax: 0, right: 0, rightMax: 0 } })
  .then(() => true)
  .catch((error) => String(error));
check("Chrome takes an iPhone's safe areas", emulated === true, String(emulated));
const exposed = (excluded) =>
  phone.evaluate(
    ({ inset, excluded }) => {
      const height = innerHeight;
      const width = innerWidth;
      const seen = (element) => {
        const style = getComputedStyle(element);
        return style.visibility !== "hidden" && style.display !== "none" && Number(style.opacity) > 0;
      };
      const shown = [...document.querySelectorAll(".wb-home button, .wb-home input, .wb-home textarea, .wb-home a, .wb-home h1, .wb-home h2, .wb-home p, .wb-home span, .wb-home x-icon, .wb-home svg")]
        .filter((element) => !element.closest(excluded) && seen(element))
        .filter((element) => [...element.childNodes].some((node) => node.nodeType === 3 && node.textContent.trim() !== "") || element.matches("button, input, textarea, a, x-icon, svg"));
      return shown
        .map((element) => ({ element, box: element.getBoundingClientRect() }))
        .filter(({ box }) => box.width > 1 && box.height > 1 && box.right > 0 && box.left < width && box.bottom > 0 && box.top < height)
        .filter(({ box }) => box.top < inset.top || box.bottom > height - inset.bottom)
        .map(({ element, box }) => `${element.tagName.toLowerCase()}.${[...element.classList].join(".")} "${(element.innerText ?? element.getAttribute("aria-label") ?? "").slice(0, 24)}" ${Math.round(box.top)}..${Math.round(box.bottom)}`);
    },
    { inset, excluded },
  );
await phone.reload();
await until(() => phone.locator(".wb-home .hs-tray").isVisible());
await phone.waitForTimeout(500);
const prompt = await phone.locator(".hs-ask").first().boundingBox();
check("the prompt moves down by the status bar (D's 54 px band, then 18 px)", Math.round(prompt?.y ?? 0) === inset.top + 54 + 18, JSON.stringify(prompt));
const home = await exposed(".hs-indicator, .hs-sr, .hs-pages > :not(:first-child)");
check("on Home nothing sits under the status bar or the home indicator", home.length === 0, home.join("; "));
await phone.locator(".hs-tray .hs-icon", { hasText: "Chats" }).first().tap();
await until(() => phone.locator(".ch-list, .ch-main").first().isVisible());
await phone.waitForTimeout(500);
const chats = await exposed(".hs-indicator, .hs-sr");
check("in Chats nothing sits under the status bar or the home indicator", chats.length === 0, chats.join("; "));

const dark = (rgb) => {
  const [r, g, b] = (rgb.match(/\d+(\.\d+)?/g) ?? []).map(Number);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};
const painted = () =>
  phone.evaluate(() => ({
    theme: document.documentElement.dataset.theme,
    bar: document.querySelector('meta[name="theme-color"]')?.content,
    html: getComputedStyle(document.documentElement).backgroundColor,
    body: getComputedStyle(document.body).backgroundColor,
  }));
const light = await painted();
check(
  "a phone in light mode keeps Home's apps, the page and the status bar dark (g100, #161616)",
  light.theme === "g100" && light.bar === "#161616" && dark(light.html) < 40 && dark(light.body) < 40,
  JSON.stringify(light),
);
await phone.locator(".ch-new").first().tap();
await until(() => phone.locator(".ch-main .ch-thread-back").first().isVisible());
for (const [width, height] of [
  [390, 844],
  [402, 874],
]) {
  await phone.setViewportSize({ width, height });
  await phone.waitForTimeout(400);
  const thread = await phone.evaluate(() => {
    const back = document.querySelector(".ch-main .ch-thread-back").getBoundingClientRect();
    const host = document.querySelector(".ch-thread") ?? document.querySelector(".ch-main");
    const said = document.querySelector("#pwa-code") ?? Object.assign(document.createElement("div"), { id: "pwa-code", className: "ch-agent", innerHTML: 'Open <code class="w-md-code">Home/puppetx</code> now.' });
    host.appendChild(said);
    const code = getComputedStyle(said.querySelector("code"));
    return { back: Math.round(back.top), code: { background: code.backgroundColor, color: code.color } };
  });
  check(`at ${width}x${height} a chat's "All chats" sits right under the status bar, with no band for a pill that is not there`, thread.back >= inset.top && thread.back <= inset.top + 8, JSON.stringify(thread));
  check(`at ${width}x${height} inline code in a chat is light text on a dark chip`, dark(thread.code.background) < 60 && dark(thread.code.color) > 200, JSON.stringify(thread.code));
}
const inThread = await painted();
check("in a chat the page and the status bar stay dark", inThread.theme === "g100" && inThread.bar === "#161616" && dark(inThread.html) < 40, JSON.stringify(inThread));
const indicator = phone.locator(".hs-indicator");
const box = await indicator.boundingBox();
const x = Math.round(box.x + box.width / 2);
const y = Math.round(box.y + 4);
const touch = (type, touchPoints) => cdp.send("Input.dispatchTouchEvent", { type, touchPoints });
const switcher = phone.locator(".hs-switcher");
await touch("touchStart", [{ x, y }]);
await touch("touchMove", [{ x, y: y - 20 }]);
await touch("touchCancel", []);
await phone.waitForTimeout(550);
check("cancelling a short swipe leaves the chat open", !(await switcher.isVisible()) && await phone.locator(".ch-main .ch-thread-back").first().isVisible());
await touch("touchStart", [{ x, y }]);
for (const distance of [12, 28, 50, 80]) await touch("touchMove", [{ x, y: y - distance }]);
await touch("touchEnd", []);
await switcher.waitFor();
const chatsCard = switcher.locator(".hs-card", { hasText: "Chats" }).first();
check("swiping up from the indicator opens the switcher with Chats", await chatsCard.isVisible());
await chatsCard.tap();
check("a tap on the Chats card closes the switcher", await switcher.waitFor({ state: "hidden", timeout: 5000 }).then(() => true, () => false));
await phone.locator(".ch-main .ch-thread-back").first().waitFor();
await indicator.tap();
const returned = await phone.locator(".hs-tray").waitFor({ timeout: 10000 }).then(() => true, () => false);
check("a tap on the indicator still returns home", returned && !(await switcher.isVisible()), (await phone.evaluate(() => document.body.innerText)).slice(0, 300));
await touch("touchStart", [{ x, y }]);
await switcher.waitFor({ timeout: 3000 });
await touch("touchEnd", []);
await phone.waitForTimeout(250);
check("holding the indicator on Home keeps the switcher open after release", await chatsCard.isVisible());
await phone.evaluate(() => {
  [...document.querySelectorAll(".hs-switcher .hs-card")].find((card) => card.textContent.includes("Chats")).click();
  document.querySelector(".hs-indicator").click();
});
check(
  "a tap on the indicator before the page redraws after a pick still returns home",
  await phone.locator(".hs-tray").waitFor({ timeout: 5000 }).then(() => true, () => false) && !(await switcher.isVisible()),
  (await phone.evaluate(() => document.body.innerText)).slice(0, 300),
);
check("no page errors", errors.length === 0, errors.join("; "));

await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`\n${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
