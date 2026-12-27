// One search for everything (board Q): the Search button and ⌘K open one window over Home and every app. Empty, it shows
// what waits for the person first, then where they were, then the common actions; typed words find chats, files, servers
// and projects by kind, the best match chosen, and can always go to an agent. Enter right after typing opens the best
// match, not a slower guess; arrows, Tab and Shift+Tab move, and a choice stays on its row while answers arrive; Esc
// closes it. The keys beside the actions work. On a phone the window is the whole screen and Home has the button too.
// Usage: node search.mjs [build dir] [screenshots dir]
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
const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-search-")));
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
const replay = join(scratch, "replay.json");
written(replay, JSON.stringify({ questions: [{ question: "quarterly invoice export", turns: Array.from({ length: 4 }, () => ({ reply: "There is no invoice export yet." })) }] }));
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
  const page = await opened({ viewport: { width: 1440, height: 900 } });
  const field = page.locator("#file-search");
  const groups = (on = page) => on.locator(".fd-group").evaluateAll((found) => found.map((group) => [group.querySelector("h3").textContent, ...[...group.querySelectorAll(".fd-row")].map((row) => row.querySelector("b").textContent)]));
  const chosen = () => page.locator(".fd-on b").innerText();
  const chooses = (title) => page.locator(".fd-on b").getByText(title, { exact: true }).waitFor({ timeout: 5000 }).then(() => true, () => false);
  const settled = async (what, ok, on = page) => {
    let seen;
    for (let tries = 0; tries < 100; tries += 1) {
      seen = await groups(on);
      if (ok(seen)) break;
      await page.waitForTimeout(100);
    }
    check(what, ok(seen), JSON.stringify(seen));
  };
  const group = (seen, name) => seen.find(([title]) => title === name)?.slice(1) ?? [];
  const shoot = async (on, name) => shots && (await on.screenshot({ path: join(shots, `search-${name}.png`) }));
  const closed = () => field.waitFor({ state: "detached", timeout: 10000 }).then(() => true, () => false);

  await shoot(page, "home-1440");
  await page.locator(".hs-top [data-search]").click();
  await settled("the button beside Edit home opens it: what waits for you first, then the last chats and another project", (seen) => JSON.stringify(group(seen, "Recent")) === JSON.stringify(["Refund rounding", "Slow orders query", "Refactor the session store", "website"]));
  await settled("then the common actions", (seen) => JSON.stringify(group(seen, "Actions")) === JSON.stringify(["New chat", "Open a folder", "Connect to a server over SSH", "Model settings"]));
  check("the first row is chosen and says it needs you", (await chosen()) === "Refund rounding" && (await page.locator(".fd-on .fd-need").innerText()) === "Needs you");
  check("a chat says how long ago it was", await page.locator(".fd-row", { hasText: "Slow orders query" }).getByText("2 h ago").waitFor({ timeout: 5000 }).then(() => true, () => false));
  const box = await page.locator(".fd").boundingBox();
  check("the window is 640 px wide, in the middle, 72 px down", box.width === 640 && box.x === 400 && box.y === 72, JSON.stringify(box));
  await shoot(page, "open-1440");
  await field.press("Tab");
  const onward = await chooses("New chat");
  await field.press("Shift+Tab");
  check("Tab goes to the next group and Shift+Tab back", onward && (await chooses("Refund rounding")));
  await field.press("ArrowUp");
  await field.press("ArrowDown");
  check("the way up ends at the first row", await chooses("Slow orders query"));
  await field.press("Escape");
  check("Esc closes it", await closed());

  await page.keyboard.press("Meta+k");
  await field.fill("ref");
  await settled("words find chats, files and actions by kind", (seen) => group(seen, "Chats").join() === "Refund rounding,Refactor the session store" && ["refund.ml", "refund_test.ml", "refresh.ml"].every((file) => group(seen, "Files").includes(file)) && group(seen, "Ask an agent").join() === "“ref”");
  check("chats come first and the best match is chosen", (await groups())[0][0] === "Chats" && (await chosen()) === "Refund rounding");
  await shoot(page, "typed-1440");
  await field.fill("dev");
  await settled("servers of ~/.ssh/config are found by name, with their address", (seen) => group(seen, "Servers").sort().join() === "dev-arm,devbox" && group(seen, "Projects").join() === "website");
  check("a server's row says who and where", (await page.locator(".fd-row", { hasText: "devbox" }).locator("small").innerText()) === "dev@devbox.lan");
  await shoot(page, "server-1440");
  const second = (await page.locator(".fd-row b").allInnerTexts())[1];
  await field.press("ArrowDown");
  await chooses(second);
  const moved = await chosen();
  await field.press("Enter");
  check("Enter on a server opens its connection", await page.waitForFunction((called) => document.querySelector("#ssh-host")?.value === called, moved, { timeout: 15000 }).then(() => true, () => false), moved);
  await page.locator("#ssh-host").press("Escape");

  await page.keyboard.press("Meta+k");
  await field.fill("quarterly invoice export");
  check("nothing found is one line", await page.locator(".fd-none").getByText("Nothing here has this name.").waitFor({ timeout: 10000 }).then(() => true, () => false));
  await shoot(page, "nothing-1440");
  await field.press("Enter");
  check("and the words go to an agent in a new chat", await page.locator(".ch-thread").getByText("There is no invoice export yet.").waitFor({ timeout: 60000 }).then(() => true, () => false));

  await shoot(page, "asked-1440");
  await page.locator(".hs-appbar [data-search]").click();
  await field.fill("refund_test");
  await field.press("Enter");
  check("an app's bar has the button too, and Enter right after typing opens the best match", (await closed()) && (await page.locator(".hs-appbar-title").getByText("Editor").waitFor({ timeout: 20000 }).then(() => true, () => false)));
  await page.keyboard.press("Meta+k");
  await settled("the opened file is among the recent", (seen) => group(seen, "Recent").includes("refund_test.ml"));
  await field.fill("slow");
  await settled("a chat is found from the editor", (seen) => group(seen, "Chats").join() === "Slow orders query");
  await field.press("Enter");
  check("and Enter shows it in Chats", await page.locator(".hs-appbar-title").getByText("Chats").waitFor({ timeout: 20000 }).then(() => true, () => false));

  await page.keyboard.press("Meta+n");
  check("⌘N starts a chat", await page.waitForFunction(() => document.activeElement?.id === "ch-say", null, { timeout: 10000 }).then(() => true, () => false));
  await page.keyboard.press("Meta+o");
  check("⌘O opens a folder", await page.locator("#cs-folder").waitFor({ timeout: 10000 }).then(() => true, () => false));
  await page.locator("#cs-folder").press("Escape");
  await page.keyboard.press("Meta+Shift+s");
  check("⇧⌘S connects to a server", await page.locator("#ssh-host").waitFor({ timeout: 10000 }).then(() => true, () => false));
  await page.locator("#ssh-host").press("Escape");
  await page.keyboard.press("Meta+Comma");
  check("⌘, opens the model settings", await page.getByRole("heading", { name: "Model", exact: true }).waitFor({ timeout: 10000 }).then(() => true, () => false));

  const phone = await opened({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
  await phone.locator(".hs-top [data-search]").waitFor();
  await shoot(phone, "home-390");
  const over = await phone.evaluate(() => {
    const [row, ask] = [document.querySelector(".hs-top"), document.querySelector("#hs-ask-top")].map((part) => part.getBoundingClientRect());
    return row.bottom <= ask.top && row.right <= innerWidth;
  });
  check("on a phone Home has the button over the prompt, touching nothing", over);
  await phone.locator(".hs-top [data-search]").click();
  await settled("the phone finds the same", (seen) => group(seen, "Recent")[0] === "Refund rounding", phone);
  const whole = await phone.locator(".fd").boundingBox();
  check("the window is the whole screen", whole.width === 390 && whole.height === 844, JSON.stringify(whole));
  check("every row is 48 px at least", (await phone.locator(".fd-row").evaluateAll((rows) => rows.every((row) => row.getBoundingClientRect().height >= 48))));
  await shoot(phone, "open-390");
  await phone.locator("#file-search").fill("ref");
  await settled("words find files there", (seen) => group(seen, "Files").includes("refund.ml"), phone);
  await shoot(phone, "typed-390");
  await phone.locator(".fd-cancel").click();
  check("Cancel closes it", await phone.locator(".fd").waitFor({ state: "detached", timeout: 5000 }).then(() => true, () => false));
  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  console.error(error);
  check("the run finished", false, String(error));
} finally {
  await browser.close();
  spawnSync(core, ["daemon", "stop"], { env, stdio: "ignore", timeout: 30000 });
  rmSync(scratch, { recursive: true, force: true, maxRetries: 20, retryDelay: 250 });
}
process.exit(failed ? 1 : 0);
