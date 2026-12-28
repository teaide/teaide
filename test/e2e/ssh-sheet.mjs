// Connect over SSH from Home's prompt (board O: ssh, ssh-host, ssh-wide). A scratch HOME whose ~/.ssh/config holds
// five neutral hosts, one through a ProxyJump; ssh is the fixture stand-in (fixtures/fake-ssh.mjs) whose "host" is this
// machine, saying it is Linux, and ssh -G is the real one on the scratch config; the release comes slowly from a local
// server. "connect ssh" with a project open shows the agent's line and every host, with no consent card; an address
// in the words fills the Host field; Esc closes the sheet and keeps the words; ⌘↩ opens the roomy view with the
// host's resolved facts; ⌘K offers the same sheet. Connect walks the daemon's steps with the release's real bytes;
// Cancel stops the download and leaves the host as it was. At 1280×720, 1440×900 and 390×844 no action of the sheet
// meets the dock. Screenshots go to the folder given.
// Usage: node ssh-sheet.mjs [build dir] [screenshots dir]
import "./lifetime.mjs";
import { chromium } from "playwright-core";
import { execFileSync, spawnSync } from "node:child_process";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3];
const version = readFileSync(join(root, "VERSION"), "utf8").trim();
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail ? " — " + detail : ""}`);
};
setTimeout(() => {
  console.log("FAIL  the run took more than five minutes");
  process.exit(1);
}, 300000).unref();

const scratch = realpathSync(mkdtempSync(join(tmpdir(), "teaide-ssh-sheet-")));
const home = join(scratch, "home");
const written = (path, text, mode) => {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, text);
  if (mode) chmodSync(path, mode);
};
written(
  join(home, ".ssh", "config"),
  [
    "Host devbox\n  HostName devbox.lan\n  User dev\n",
    "Host build-arm\n  HostName build-arm.lan\n  User ci\n  Port 2222\n",
    "Host work-container\n  HostName work-container\n  User root\n  ProxyJump devbox\n",
    "Host pi\n  HostName raspberrypi.local\n  User pi\n",
    "Host staging\n  HostName staging.example.com\n  User deploy\n",
    "Host *\n  IdentityFile ~/.ssh/id_ed25519\n",
  ].join("\n"),
);
written(join(home, ".ssh", "id_ed25519"), "not a key\n", 0o600);
const fakeBin = join(scratch, "bin");
written(join(fakeBin, "uname"), '#!/bin/sh\ncase "$1" in -s) echo Linux;; -m) echo x86_64;; *) exec /usr/bin/uname "$@";; esac\n', 0o755);
const ssh = join(scratch, "ssh");
written(
  ssh,
  `#!/bin/sh\nfor given in "$@"; do [ "$given" = "-G" ] && exec /usr/bin/ssh "$@"; done\nPATH="${fakeBin}:$PATH" exec "${process.execPath}" "${join(here, "fixtures/fake-ssh.mjs")}" "$@"\n`,
  0o755,
);

const whole = 31 * 1000 * 1000;
const name = `teaide-${version}-linux-amd64.tar.gz`;
const served = { aborted: 0, started: 0, published: true };
const server = createServer((request, response) => {
  const path = new URL(request.url, "http://x").pathname;
  if (!served.published) return response.writeHead(404).end("not found");
  if (path === "/SHA256SUMS") return response.writeHead(200).end(`${"ab".repeat(32)}  ${name}\n`);
  if (path !== "/" + name) return response.writeHead(404).end("not found");
  if (request.method === "HEAD") return response.writeHead(200, { "content-length": String(whole) }).end();
  served.started += 1;
  response.writeHead(200, { "content-length": String(whole) });
  const chunk = Buffer.alloc(256 * 1024, 7);
  let sent = 0;
  const timer = setInterval(() => {
    if (sent >= whole) return clearInterval(timer);
    response.write(chunk);
    sent += chunk.length;
  }, 100);
  response.on("close", () => {
    clearInterval(timer);
    if (sent < whole) served.aborted += 1;
  });
});
await new Promise((ready) => server.listen(0, "127.0.0.1", ready));
const base = `http://127.0.0.1:${server.address().port}`;

const project = join(home, "projects", "shop");
written(join(project, "README.md"), "# Shop\n");
const git = (...args) => execFileSync("git", ["-C", project, ...args], { encoding: "utf8" });
git("init", "-q", "-b", "main");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "add", ".");
git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "commit", "-q", "-m", "Fixture");
written(join(project, ".teaide", "model.json"), JSON.stringify({ provider: "replay", script: "none.json" }));

const env = {
  ...process.env,
  HOME: home,
  TEAIDE_HOME: join(scratch, "state"),
  TEAIDE_CONFIG: join(scratch, "config"),
  XDG_CONFIG_HOME: join(scratch, "xdg"),
  TEAIDE_SSH: ssh,
  TEAIDE_DOWNLOAD_BASE: base,
  TEAIDE_KEYCHAIN: "off",
  TEAIDE_TRUST: "yes",
};
const url = JSON.parse(execFileSync(join(build, "core/bin/main.exe"), ["open", project, "--json"], { env, encoding: "utf8", timeout: 120000 })).project.url;
const browser = await chromium.launch({ channel: "chrome", headless: true });
const errors = [];
const opened = async (width, height) => {
  const page = await (await browser.newContext({ viewport: { width, height } })).newPage();
  page.on("pageerror", (error) => errors.push(`${width}: ${error} ${error.stack ?? ""}`.slice(0, 300)));
  await page.goto(url);
  await page.waitForSelector(".wb-home #hs-ask-top", { timeout: 60000 });
  return page;
};
const shoot = async (page, named) => {
  if (shots) {
    mkdirSync(shots, { recursive: true });
    await page.screenshot({ path: join(shots, `${named}.png`) });
  }
};
const asked = async (page, words) => {
  await page.locator("#hs-ask-top").fill(words);
  await page.locator("#hs-ask-top").press("Enter");
  return page.waitForSelector(".cs-sheet", { timeout: 15000 }).then(() => true, () => false);
};
const clear = (page) =>
  page.evaluate(() => {
    const dock = document.querySelector(".hs-dock");
    if (!dock || getComputedStyle(dock).display === "none") return "clear";
    const box = dock.getBoundingClientRect();
    const met = [...document.querySelectorAll(".cs-foot button, .cs-head button")].filter((button) => {
      const own = button.getBoundingClientRect();
      return own.height > 0 && own.left < box.right && own.right > box.left && own.top < box.bottom && own.bottom > box.top;
    });
    const actions = [...document.querySelectorAll(".cs-foot button")].map((button) => button.getBoundingClientRect());
    const shown = actions.every((own) => own.height > 0 && own.bottom <= innerHeight && own.top >= 0);
    return met.length === 0 && shown ? "clear" : `${met.map((button) => button.textContent).join(", ")} ${shown ? "" : "actions out of view"}`;
  });
const rows = (page) => page.$$eval(".cs-sheet .cs-row", (found) => found.map((row) => [row.querySelector("b").textContent, row.querySelector("small").textContent, row.querySelector(".cs-row-x").textContent]));

try {
  const page = await opened(1440, 900);
  check("“connect ssh” in Home's prompt opens the Connect over SSH sheet", await asked(page, "connect ssh"));
  check(
    "the agent's line counts the hosts of ~/.ssh/config",
    await page.waitForFunction(() => document.querySelector(".cs-say")?.textContent === "Your 5 hosts from ~/.ssh/config. Pick one or type an address.", null, { timeout: 15000 }).then(() => true, () => false),
    await page.locator(".cs-say").textContent(),
  );
  const listed = await rows(page);
  check(
    "every host is listed with where ssh -G says it leads, the jump named",
    JSON.stringify(listed.map(([title, detail]) => [title, detail])) ===
      JSON.stringify([
        ["devbox", "dev@devbox.lan"],
        ["build-arm", "ci@build-arm.lan:2222"],
        ["work-container", "root@work-container · through devbox"],
        ["pi", "pi@raspberrypi.local"],
        ["staging", "deploy@staging.example.com"],
      ]),
    JSON.stringify(listed),
  );
  check("the owner's own sheet asks no consent card", (await page.getByText("Let the agent read where the hosts").count()) === 0);
  check("the sheet's actions stay in view, off the dock, at 1440×900", (await clear(page)) === "clear", await clear(page));
  await shoot(page, "ssh-1440");

  await page.locator("#ssh-host").press("Escape");
  check(
    "Esc closes the sheet and keeps the words",
    (await page.waitForSelector(".cs-sheet", { state: "detached", timeout: 5000 }).then(() => true, () => false)) && (await page.locator("#hs-ask-top").inputValue()) === "connect ssh",
  );

  check("an address among the words opens the sheet", await asked(page, "connect ssh root@10.0.0.7"));
  check("and fills the Host field with it", (await page.locator("#ssh-host").inputValue()) === "root@10.0.0.7");
  await page.locator("#ssh-host").press("Escape");

  await asked(page, "connect ssh");
  await page.locator(".cs-row", { hasText: "work-container" }).click();
  await page.locator("#ssh-host").press("Meta+Enter");
  const roomy = await page.waitForSelector(".cs-roomy", { timeout: 5000 }).then(() => true, () => false);
  const facts = await page.$$eval(".cs-roomy .cs-facts dt, .cs-roomy .cs-facts dd", (found) => found.map((one) => one.textContent));
  check(
    "⌘↩ opens the roomy view: the host's resolved facts, the jump with where it leads",
    roomy &&
      JSON.stringify(facts) ===
        JSON.stringify(["Address", "work-container", "User", "root", "Port", "22", "Through", "devbox (dev@devbox.lan)", "Key", "~/.ssh/id_ed25519"]),
    JSON.stringify(facts),
  );
  check("the roomy view groups the hosts and offers a search", (await page.locator("#ssh-find").count()) === 1 && (await page.locator(".cs-roomy h3", { hasText: "All in ~/.ssh/config" }).count()) === 1);
  await shoot(page, "ssh-wide-1440");
  await page.locator("#ssh-host").press("Meta+Enter");

  await page.locator(".cs-primary", { hasText: "Connect" }).click();
  const steps = () => page.$$eval(".cs-step", (found) => found.map((step) => step.textContent));
  check("Connect shows the connection's three steps", await page.waitForSelector(".cs-steps", { timeout: 10000 }).then(() => true, () => false), JSON.stringify(await steps()));
  const moving = await page
    .waitForFunction(() => /Installing TeaIDE [\d.]+ on work-container[1-9]\d* MB of 31 MB/.test([...document.querySelectorAll(".cs-now")].map((step) => step.textContent).join()), null, { timeout: 60000 })
    .then(() => true, () => false);
  check(`the install step counts the release's real bytes on the host, of the 31 MB the server sends`, moving, JSON.stringify(await steps()));
  check("the first step is done, signed in as the host's user", /Signed in with your SSH keysroot@work-container/.test((await steps())[0] ?? ""));
  check("Cancel says it leaves the host as it was", (await page.locator(".cs-help").textContent()) === "Cancel stops here and leaves work-container as it was.");
  check("the connecting sheet's Cancel stays off the dock", (await clear(page)) === "clear", await clear(page));
  await shoot(page, "ssh-host-1440");
  await page.locator(".cs-secondary", { hasText: "Cancel" }).click();
  const versions = join(home, ".teaide", "versions");
  const left = () => (existsSync(versions) ? readdirSync(versions) : []).concat(existsSync(join(home, ".teaide", "current")) ? ["current"] : []);
  let settled = false;
  for (let tries = 0; tries < 50 && !settled; tries += 1) {
    await page.waitForTimeout(200);
    settled = left().length === 0 && served.aborted >= 1;
  }
  check("Cancel stops the download and leaves the host as it was: no release folder, no current", settled, `left ${JSON.stringify(left())}, aborted ${served.aborted} of ${served.started}`);
  check("and the sheet is back to picking a host", await page.waitForSelector(".cs-sheet .cs-primary", { timeout: 5000 }).then(() => true, () => false));
  served.published = false;
  await page.locator(".cs-sheet .cs-primary", { hasText: "Connect" }).click();
  const why = `TeaIDE ${version}, which runs on this computer, is not published for work-container yet`;
  const told = await page.waitForFunction((why) => document.querySelector(".cs-sheet")?.textContent.includes(why), why, { timeout: 30000 }).then(() => true, () => false);
  const sheet = await page.locator(".cs-sheet").textContent();
  check("a version that is not out yet is said in plain words, with no code of ours", told && !/binary_mismatch|node\.connect/.test(sheet), sheet.slice(-400));
  await shoot(page, "ssh-unpublished-1440");
  served.published = true;
  await page.locator("#ssh-host").press("Escape");

  await page.locator("#hs-ask-top").fill("");
  await page.locator("#hs-ask-top").blur();
  await page.keyboard.press("Meta+k");
  const command = page.locator("#file-search");
  await command.fill("Connect to a server");
  await page.locator("#finder").getByText("Connect to a server over SSH").waitFor({ timeout: 10000 }).catch(() => {});
  await command.press("Enter");
  check("⌘K's Connect to a server over SSH opens the same sheet", await page.waitForSelector(".cs-sheet .cs-row", { timeout: 15000 }).then(() => true, () => false));

  const small = await opened(1280, 720);
  await asked(small, "connect ssh");
  await small.waitForSelector(".cs-row");
  check("at 1280×720 no action of the sheet meets the dock", (await clear(small)) === "clear", await clear(small));

  const phone = await opened(390, 844);
  check("on a phone “connect ssh” opens it as a bottom sheet", await asked(phone, "connect ssh"));
  await phone.waitForSelector(".cs-row");
  const targets = await phone.$$eval(".cs-sheet button", (found) => found.filter((button) => button.offsetHeight > 0).map((button) => Math.round(button.getBoundingClientRect().height)));
  check("every target on the phone is at least 44 px", targets.every((height) => height >= 44), JSON.stringify(targets));
  check("at 390×844 no action of the sheet meets the dock", (await clear(phone)) === "clear", await clear(phone));
  await shoot(phone, "ssh-390");
  await phone.locator(".cs-row", { hasText: "work-container" }).click();
  await phone.locator(".cs-primary", { hasText: "Connect" }).click();
  await phone.waitForSelector(".cs-steps", { timeout: 10000 }).catch(() => {});
  await phone.waitForTimeout(2500);
  await shoot(phone, "ssh-host-390");
  await phone.locator(".cs-secondary", { hasText: "Cancel" }).click();

  check("no page errors", errors.length === 0, errors.join(" | "));
} catch (error) {
  console.error(error);
  check("the run finished", false, String(error));
} finally {
  await browser.close();
  spawnSync(join(build, "core/bin/main.exe"), ["daemon", "stop"], { env, stdio: "ignore", timeout: 30000 });
  server.close();
  rmSync(scratch, { recursive: true, force: true, maxRetries: 20, retryDelay: 250 });
}
console.log(`\n${results.filter((result) => result.ok).length}/${results.length} passed`);
process.exit(results.every((result) => result.ok) ? 0 : 1);
