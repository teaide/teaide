// MCP apps from the IDE Store (docs/store.md, "MCP apps") on a scratch clone of demo/projects/taxonomy, in the Home
// workspace, with a scratch config folder and a copy of the example store. At 1440 and at 390: the Store lists the MCP
// apps with their category, icon and summary; Playwright's page sells it (board N); Install raises its consent
// card with exactly its rights (the pinned @playwright/mcp, any site, a headless browser, its own data folder); Allow
// installs it and starts its server as the playwright integration; Open shows the app full screen; a check written in
// it (open the local page, click Sign in, see Welcome back) runs against a static page this test serves on 127.0.0.1
// and passes with its screenshot and accessibility snapshot, with no card for the person's own run; a check that looks
// for missing text fails at its step. At 1440 the other MCP apps (Library docs, Web reader, World clock) install and
// open under their titles; World clock shows the times its offline server tells. At 390 the core has no uv on its
// PATH, and World clock opens on why its server did not start instead of waiting for it. Then at 1440 GitHub installs and opens on Connect with no token kept, and
// Linear's card asks to connect to mcp.linear.app and sign in there, and is not allowed. No internet: the page is local,
// @playwright/mcp comes from npx's cache, and no other server is asked anything (GitHub waits for its token).
// Usage: node store-mcp.mjs [build dir] [shots dir]; MCP_WIDTHS=1440 runs one width. Needs npx and uv's uvx on the PATH.
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createServer } from "node:http";
import { createInterface } from "node:readline";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmdirSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { start, stop } from "./harness.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3] ? resolve(process.argv[3]) : null;
if (shots) mkdirSync(shots, { recursive: true });
const teaide = join(build, "core/bin/main.exe");
const publicKey = "ed25519:JyZrqD5aPk5J3uDj_6msy-yIv0B-XYOGtxCD0PL8794";
const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}
for (const [program, why] of [["npx", "Node.js"], ["uvx", "uv: the PyPI servers (Web reader, World clock) run through uvx"]]) {
  try {
    execFileSync("sh", ["-c", `command -v ${program}`], { stdio: "ignore" });
  } catch {
    console.error(`${program} is not on the PATH: install ${why}`);
    process.exit(2);
  }
}
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "ok  " : "FAIL"}  ${name}${detail && !ok ? " — " + detail : ""}`);
};
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const until = async (probeOnce, timeout = 30000, every = 250) => {
  const end = Date.now() + timeout;
  while (Date.now() < end) {
    const value = await Promise.resolve(probeOnce()).catch(() => null);
    if (value) return value;
    await new Promise((done) => setTimeout(done, every));
  }
  return null;
};

const site = createServer((request, response) => {
  response.writeHead(200, { "content-type": "text/html; charset=utf-8" });
  response.end(`<!doctype html><html lang="en"><head><title>Taxonomy sign-in</title></head><body>
<h1>Taxonomy</h1><p>Sign in to see your posts.</p>
<button id="sign-in" onclick="document.querySelector('#welcome').hidden = false">Sign in</button>
<p id="welcome" hidden>Welcome back, Dev</p></body></html>`);
});
await new Promise((ready) => site.listen(0, "127.0.0.1", ready));
const local = `http://127.0.0.1:${site.address().port}/`;

const browser = await chromium.launch({ channel: "chrome", headless: true });

const journey = async (width) => {
  const phone = width < 600;
  const at = `at ${width}`;
  const scratch = mkdtempSync(join(tmpdir(), `teaide-store-mcp-${width}-`));
  const project = join(scratch, "taxonomy");
  const config = join(scratch, "config");
  const store = join(scratch, "store");
  execFileSync("git", ["clone", "-q", source, project]);
  writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
  mkdirSync(join(config, "workspace"), { recursive: true });
  cpSync(join(root, "examples/store"), store, { recursive: true });
  writeFileSync(join(config, "workspace/settings.json"), JSON.stringify({ "store.sources": [{ name: "examples", at: store, key: publicKey }] }));
  const withoutUv = () => {
    const kept = join(scratch, "bin-without-uv");
    mkdirSync(kept);
    const dirs = (process.env.PATH ?? "").split(":").map((dir) => {
      if (!existsSync(join(dir, "uvx"))) return dir;
      for (const name of readdirSync(dir)) if (!["uv", "uvx", "uvw"].includes(name) && !existsSync(join(kept, name))) symlinkSync(join(dir, name), join(kept, name));
      return kept;
    });
    return [...new Set(dirs)].join(":");
  };
  const path = phone ? withoutUv() : process.env.PATH;
  const env = { ...process.env, PATH: path, TEAIDE_LOGIN_PATH: path, TEAIDE_CONFIG: config, TEAIDE_NAME: "Dev", TEAIDE_KEY_STORE: "file", TEAIDE_DEMO_WORLD: "taxonomy", GITHUB_PERSONAL_ACCESS_TOKEN: "" };
  const child = start(teaide, [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"], env });
  const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
  const events = () => {
    const log = join(project, ".teaide/log/events.jsonl");
    return existsSync(log) ? readFileSync(log, "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)) : [];
  };
  const errors = [];
  const page = await (await browser.newContext({ viewport: { width, height: phone ? 844 : 900 }, hasTouch: phone, isMobile: phone, deviceScaleFactor: phone ? 2 : 1 })).newPage();
  page.on("pageerror", (error) => errors.push(String(error)));
  const settled = (fn, arg, timeout = 30000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
  const shoot = async (name) => shots && (await page.screenshot({ path: join(shots, `${name}-${width}.png`) }));
  await page.goto(`${url}&workspace=home`, { timeout: 120000 });
  check(`${at} the home screen draws with the Store in the dock`, await page.locator('.wb-home [data-dock][aria-label^="Store"]:visible').first().waitFor({ timeout: 90000 }).then(() => true, () => false));

  const storeOpen = async () => {
    if (await page.locator("[data-start-home]:visible").count()) await page.locator("[data-start-home]:visible").first().click();
    else if (await page.locator(".hs-indicator:visible").count()) await page.locator(".hs-indicator:visible").first().click();
    await page.locator('[data-dock][aria-label^="Store"]:visible').first().click();
    return settled(() => !!document.querySelector("#store"), null, 15000);
  };
  const reviewInstall = async (consent) => {
    const review = page.locator(`${phone ? ".hs-island-held" : ".hs-banner"}[data-held="consent:${consent}"] [data-answer="Review"]`);
    if (phone)
      await until(async () => {
        if (await review.count()) return true;
        if (!(await page.locator(".hs-island-open").count())) await page.locator(".hs-island-line").click({ timeout: 5000 });
        return false;
      }, 30000, 1000);
    await review.click();
  };
  const confirmInstall = () => page.locator('.hs-sheet [data-press="Install"]').click();

  check(`${at} the Store opens from the dock`, await storeOpen());
  const listed = await settled(() => ["playwright", "library-docs", "web-reader", "world-clock"].every((name) => document.querySelector(`#store .store-row[data-app="${name}"]`)), null, 30000);
  const row = await page.evaluate(() => {
    const element = document.querySelector('#store .store-row[data-app="playwright"]');
    return {
      icon: element?.querySelector(".store-glyph img")?.getAttribute("src")?.slice(0, 26) ?? "",
      text: element?.innerText.replace(/\s+/g, " ") ?? "",
      install: !!element?.querySelector('[data-store^="install"]'),
    };
  });
  check(
    `${at} the Store lists the four MCP apps; Playwright's row has its icon, its category, a short description and Install`,
    listed && row.icon.startsWith("data:image/svg+xml") && /Developer tools/.test(row.text) && /headless browser/.test(row.text) && row.install,
    JSON.stringify(row),
  );
  await page.evaluate(() => document.querySelector('#store .store-row[data-app="library-docs"]')?.scrollIntoView({ block: "center" }));
  await page.waitForTimeout(700);
  await shoot("mcp-store");

  await page.locator('#store .store-row[data-app="playwright"] .store-row-main').click();
  const paged = await settled(() => document.querySelector('#store-page[data-app="playwright"] .ap-hero') !== null);
  const facts = await page.evaluate(() => ({
    asks: document.querySelectorAll("#store-page .ap-ask").length,
    text: document.querySelector("#store-page")?.innerText.replace(/\s+/g, " ") ?? "",
  }));
  check(
    `${at} Playwright's page sells it in one line, verified as Microsoft's official server, with three asks`,
    paged && /Open any page in a browser, and check it works, step by step\./.test(facts.text) && /✓ Verified · Microsoft’s official Playwright MCP server/.test(facts.text) && facts.asks === 3,
    JSON.stringify(facts).slice(0, 600),
  );
  await shoot("mcp-page");

  for (let press = 0; press < 3; press += 1) await page.locator('#store-page [data-store="install"]').click();
  const asked = await until(() => events().find((event) => event.kind === "consent.asked" && event.payload.call[0] === "app_install" && event.payload.call[1].app === "playwright"));
  const wanted = [
    "Runs @playwright/mcp 0.0.86 from npm on this machine, as you: TeaIDE does not sandbox it yet",
    "Its server's network: any site",
    "Its server drives a headless browser with a fresh profile",
    "Its server keeps files in the app's own data folder",
  ];
  check(
    `${at} Install raises the consent card with exactly Playwright's rights, and installs nothing yet`,
    !!asked && wanted.every((line) => asked.payload.call[1].rights.includes(line)) && !existsSync(join(config, "apps/playwright/app")),
    JSON.stringify(asked?.payload?.call ?? null).slice(0, 800),
  );
  await reviewInstall(asked.payload.consent);
  const card = await until(
    () =>
      page.evaluate(() => {
        const items = [...document.querySelectorAll(".consent-rights li")].map((item) => item.innerText.trim());
        return items.length ? { rights: items, text: document.querySelector(".consent-rights")?.closest("cds-modal, #mobile-place, .hs-banner, .hs-island")?.innerText.replace(/\s+/g, " ").slice(0, 400) ?? "" } : null;
      }),
    15000,
  );
  check(`${at} the card shows those rights`, !!card && wanted.every((line) => card.rights.includes(line)), JSON.stringify(card ?? (await page.evaluate(() => document.querySelector(".hs-system")?.innerText ?? ""))).slice(0, 600));
  await page.waitForTimeout(400);
  await shoot("mcp-consent");
  await confirmInstall();
  const installed = await until(() => events().find((event) => event.kind === "app.installed" && event.payload.app === "playwright"));
  check(`${at} allowing installs Playwright and journals app.installed with its rights`, !!installed && installed.payload.rights.includes(wanted[0]), JSON.stringify(installed?.payload ?? null).slice(0, 400));
  if (await page.locator(".hs-sheet").count()) await page.keyboard.press("Escape");

  if (!(await page.locator('#store-page[data-app="playwright"]').count())) {
    await page.locator('#store .store-row[data-app="playwright"] .store-row-main').click().catch(() => {});
  }
  const openable = await settled(() => document.querySelector('#store-page [data-store="open"]') !== null, null, 30000);
  check(`${at} its page offers Open once installed`, openable);
  await page.locator('#store-page [data-store="open"]').click();
  const opened = await settled(() => [...document.querySelectorAll("cds-textarea")].some((area) => /one a line/.test(area.getAttribute("placeholder") ?? "")), null, 120000);
  check(`${at} Playwright opens full screen once its server is up`, opened, await page.evaluate(() => document.body.innerText.slice(0, 500)));
  await shoot("mcp-app");

  const area = page.locator("cds-textarea").filter({ has: page.locator("textarea") }).first();
  const write = async (script) => {
    await page.evaluate(() => {
      const element = [...document.querySelectorAll("cds-textarea")].find((area) => /one a line/.test(area.getAttribute("placeholder") ?? ""));
      element.scrollIntoView({ block: "center" });
    });
    const field = page.locator("cds-textarea textarea").first();
    await field.click().catch(() => area.click());
    await field.fill(script);
    await field.press(process.platform === "darwin" ? "Meta+Enter" : "Control+Enter");
  };
  const cardsBefore = events().filter((event) => event.kind === "consent.asked").length;
  await write(`open ${local}\nclick Sign in\nsee Welcome back`);
  const passed = await settled(() => /Check passed/.test(document.body.innerText) && /Taxonomy sign-in/.test(document.body.innerText), null, 120000);
  check(
    `${at} a check against the local page (open, click Sign in, see Welcome back) passes and shows the page`,
    passed,
    await page.evaluate(() => document.body.innerText.slice(0, 900)),
  );
  const drawn = await settled(
    () => [...document.querySelectorAll("x-drawing")].some((drawing) => (drawing.held?.picture?.shapes ?? []).some((shape) => /^data:image\/jpeg;base64,/.test(shape.image?.source ?? ""))),
    null,
    15000,
  );
  check(`${at} its screenshot is drawn from the browser's JPEG`, drawn);
  check(`${at} the person's own check ran with no consent card`, events().filter((event) => event.kind === "consent.asked").length === cardsBefore, JSON.stringify(events().filter((event) => event.kind === "consent.asked").slice(cardsBefore).map((event) => event.payload.call)).slice(0, 400));
  check(
    `${at} the calls ran as the person, journaled`,
    ["browser_navigate", "browser_click"].every((tool) => events().some((event) => event.kind === "integration.called" && event.payload.call[1].tool === tool)),
    JSON.stringify(events().filter((event) => event.kind === "integration.called").map((event) => event.payload).slice(-3)).slice(0, 400),
  );
  await shoot("mcp-check");
  await page.locator('[role="tab"], cds-tab', { hasText: "Accessibility snapshot" }).first().click().catch(() => {});
  check(`${at} the accessibility snapshot shows the page's button`, await settled(() => /button "Sign in"/.test(document.body.innerText), null, 10000), await page.evaluate(() => document.body.innerText.slice(0, 600)));

  await write(`open ${local}\nsee Goodbye`);
  const failed = await settled(() => /Check failed at step 2/.test(document.body.innerText), null, 120000);
  check(`${at} a check for text the page does not hold fails at its step`, failed, await page.evaluate(() => document.body.innerText.slice(0, 600)));

  {
    const drew = (entry, words) => settled(([app, words]) => (document.querySelector(".hs-appbar")?.innerText ?? "").includes(app) && new RegExp(words).test(document.body.innerText), [entry, words], 90000);
    const told = (title, words) =>
      Promise.all([page.getByText(title, { exact: true }).first().waitFor({ timeout: 90000 }), page.getByText(words).first().waitFor({ timeout: 90000 })]).then(() => true, () => false);
    const opens = phone
      ? [
          {
            name: "world-clock",
            said: "with no uv on this machine, it opens on why its server did not start, not on a wait",
            shown: () => told("World clock did not connect", /WorldClock needs World clock, which did not connect: the program uvx is neither on the PATH nor next to TeaIDE\./),
          },
        ]
      : [
          { name: "library-docs", said: "it opens full screen and draws", shown: () => drew("Library docs", "Library docs") },
          { name: "web-reader", said: "it opens full screen and draws", shown: () => drew("Web reader", "Web reader") },
          { name: "world-clock", said: "it opens full screen and draws, the times told by its server", shown: () => drew("World clock", "Europe/London\\s+20\\d\\d-\\d\\d-\\d\\d \\d\\d:\\d\\d") },
        ];
    for (const { name, said, shown } of opens) {
      await storeOpen();
      await page.locator(`#store .store-row[data-app="${name}"] .store-row-main`).click();
      await settled((app) => !!document.querySelector(`#store-page[data-app="${app}"] [data-store="install"]`), name, 15000);
      await page.locator('#store-page [data-store="install"]').click();
      const card = await until(() => events().find((event) => event.kind === "consent.asked" && event.payload.call[0] === "app_install" && event.payload.call[1].app === name));
      check(`${at} ${name}: Install asks with its server's rights`, !!card && card.payload.call[1].rights.some((line) => /^Runs .* on this machine/.test(line)), JSON.stringify(card?.payload?.call?.[1].rights ?? null));
      await reviewInstall(card.payload.consent);
      await confirmInstall();
      const done = await until(() => events().find((event) => event.kind === "app.installed" && event.payload.app === name));
      check(`${at} ${name}: Allow installs it`, !!done);
      await settled(() => document.querySelector('#store-page [data-store="open"]') !== null, null, 30000);
      await page.locator('#store-page [data-store="open"]').click();
      const drawn = await shown();
      await page.waitForTimeout(600);
      await shoot(`mcp-${name}`);
      check(`${at} ${name}: ${said}`, drawn, await page.evaluate(() => document.body.innerText.slice(0, 300)));
    }
  }
  if (!phone) {
    const integration = async (name) => {
      await storeOpen();
      await page.locator(`#store .store-row[data-app="${name}"] .store-row-main`).click();
      await settled((app) => !!document.querySelector(`#store-page[data-app="${app}"] [data-store="install"]`), name, 15000);
      const text = await page.evaluate(() => document.querySelector("#store-page")?.innerText.replace(/\s+/g, " ") ?? "");
      await page.locator('#store-page [data-store="install"]').click();
      const card = await until(() => events().find((event) => event.kind === "consent.asked" && event.payload.call[0] === "app_install" && event.payload.call[1].app === name));
      return { text, card };
    };
    const github = await integration("github");
    const githubLines = [
      "Connects to https://api.githubcopilot.com/mcp/x/all, a server its vendor runs, as you",
      "Asks you once for GITHUB_PERSONAL_ACCESS_TOKEN, kept in the app's own folder on this machine and given only to its server",
    ];
    check(
      `${at} GitHub's page sells it, and Install asks to connect to its vendor's server with a token of yours`,
      /Pull requests, reviews, Actions and issues, without leaving TeaIDE\./.test(github.text) && !!github.card && githubLines.every((line) => github.card.payload.call[1].rights.includes(line)),
      JSON.stringify(github.card?.payload?.call?.[1].rights ?? github.text).slice(0, 600),
    );
    await reviewInstall(github.card.payload.consent);
    await confirmInstall();
    const githubIn = await until(() => events().find((event) => event.kind === "app.installed" && event.payload.app === "github"));
    const githubShown = await settled(() => /Connect GitHub/.test(document.querySelector("#ap-connect-page")?.innerText ?? "") && !/GITHUB_PERSONAL_ACCESS_TOKEN/.test(document.body.innerText), null, 60000);
    await shoot("mcp-github");
    check(`${at} GitHub installs and opens straight on Connect, in plain words; nothing is kept for it yet`, !!githubIn && githubShown && !existsSync(join(config, "apps/github/secrets")), await page.evaluate(() => document.body.innerText.slice(0, 300)));
    const linear = await integration("linear");
    check(
      `${at} Linear's Install asks to connect to its vendor's server and sign in there, and installs nothing before Allow`,
      !!linear.card &&
        linear.card.payload.call[1].rights.includes("Connects to https://mcp.linear.app/mcp, a server its vendor runs, as you") &&
        linear.card.payload.call[1].rights.includes("You sign in to mcp.linear.app in your browser; its tokens stay in the app's own folder on this machine") &&
        !existsSync(join(config, "apps/linear/app")),
      JSON.stringify(linear.card?.payload?.call?.[1].rights ?? null).slice(0, 600),
    );
  }
  check(`${at} no page errors`, errors.length === 0, errors.join("; "));
  await page.context().close();
  stop(child);
};

for (const width of (process.env.MCP_WIDTHS ?? "1440,390").split(",").map(Number)) await journey(width);
await browser.close();
site.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
