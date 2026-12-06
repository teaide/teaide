// The IDE Store end to end (docs/store.md) on a copy of the example store, at 1440 and at 390: browse and filter by
// kind, open Snake's page (its seal, rights and versions), install it through the consent card that lists its rights,
// open it and see it run, publish Snake 1.1.0 with a network host into the store copy and update to it (the card asks
// again, listing only the new right), then remove it, which asks about its data. At 1440 the Store's browse view and
// Snake's page are probed at 320, 390, 768, 1024 and 1440 (geometry-probe.mjs). No model runs.
// Usage: node store.mjs [build dir] [shots dir]; with a shots dir, the screens are shot there at each width.
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { start, stop } from "./harness.mjs";
import * as chrome from "./chrome.mjs";
import { probe } from "./geometry-probe.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] ?? join(root, "_build/default"));
const shots = process.argv[3] ? resolve(process.argv[3]) : null;
if (shots) mkdirSync(shots, { recursive: true });
const teaide = join(build, "core/bin/main.exe");
const exampleKey = join(root, "examples/store/keys/example.key");
const publicKey = "ed25519:JyZrqD5aPk5J3uDj_6msy-yIv0B-XYOGtxCD0PL8794";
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

const browser = await chromium.launch({ channel: "chrome", headless: true });

const journey = async (width) => {
  const scratch = mkdtempSync(join(tmpdir(), `teaide-store-${width}-`));
  const project = join(scratch, "project");
  const config = join(scratch, "config");
  const store = join(scratch, "store");
  mkdirSync(project);
  mkdirSync(join(config, "workspace"), { recursive: true });
  cpSync(join(root, "examples/store"), store, { recursive: true });
  writeFileSync(join(config, "workspace/settings.json"), JSON.stringify({ "store.sources": [{ name: "examples", at: store, key: publicKey }] }));
  const identity = { GIT_AUTHOR_NAME: "Dev", GIT_AUTHOR_EMAIL: "dev@example.com", GIT_COMMITTER_NAME: "Dev", GIT_COMMITTER_EMAIL: "dev@example.com" };
  const git = (...args) => execFileSync("git", ["-C", project, ...args], { env: { ...process.env, ...identity }, encoding: "utf8" }).trim();
  git("init", "-q", "-b", "main");
  writeFileSync(join(project, "README.md"), "# Arcade\n");
  git("add", "-A");
  git("commit", "-qm", "Start");
  writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
  const env = { ...process.env, TEAIDE_CONFIG: config, TEAIDE_NAME: "Dev", TEAIDE_KEY_STORE: "file" };
  const child = start(teaide, [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], { stdio: ["ignore", "pipe", "inherit"], env });
  const url = await new Promise((found) => createInterface({ input: child.stdout }).on("line", (line) => line.startsWith("TeaIDE: ") && found(line.slice("TeaIDE: ".length))));
  const events = () => {
    const log = join(project, ".teaide/log/events.jsonl");
    return existsSync(log) ? readFileSync(log, "utf8").split("\n").filter(Boolean).map((line) => JSON.parse(line)) : [];
  };
  const errors = [];
  const page = await (await browser.newContext({ viewport: { width, height: width < 600 ? 844 : 900 } })).newPage();
  page.on("pageerror", (error) => errors.push(String(error)));
  const phone = width < 600;
  await page.goto(chrome.address(url), { timeout: 120000 });
  if (phone) await page.locator("#mobile-compose").first().waitFor({ timeout: 60000 });
  else await chrome.drawn(page);
  const settled = (fn, arg, timeout = 30000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
  const shoot = async (name) => shots && (await page.screenshot({ path: join(shots, `${name}-${width}.png`) }));
  const at = `at ${width}`;
  const opened = async (asked) => {
    if (phone) {
      await page.locator("#mobile-inbox").first().click();
      await page.locator(`.mobile-row[data-key="consent:${asked?.payload?.consent}"]`).click();
      await page.locator("#mobile-allow").waitFor({ timeout: 10000 });
      return page.evaluate(() => ({
        heading: document.querySelector("#mobile-place")?.innerText ?? "",
        rights: [...document.querySelectorAll("#mobile-place .consent-rights li")].map((item) => item.innerText.trim()),
        buttons: [document.querySelector("#mobile-allow")?.innerText.trim() ?? ""],
        notice: document.querySelector("#mobile-place cds-inline-notification")?.querySelector("[slot=title]")?.textContent.trim() ?? "",
      }));
    }
    await page.locator("#queue-action").click();
    await page.waitForSelector("#queue", { timeout: 10000 });
    return page.evaluate(() => ({
      heading: document.querySelector("#queue cds-modal-heading")?.innerText ?? "",
      rights: [...document.querySelectorAll("#queue .consent-rights li")].map((item) => item.innerText.trim()),
      buttons: [...document.querySelectorAll("#queue cds-modal-footer-button")].map((button) => button.innerText.trim()),
      notice: document.querySelector("#queue cds-inline-notification")?.querySelector("[slot=title]")?.textContent.trim() ?? "",
    }));
  };
  const allowed = async (label) => {
    if (phone) await page.locator("#mobile-allow").click();
    else await page.locator("#queue cds-modal-footer-button", { hasText: new RegExp(`^\\s*${label}\\s*$`) }).click();
  };
  const back = async () => {
    if (phone) {
      await page.locator("cds-header-menu-button").first().click();
      await page.locator("#mobile-nav cds-side-nav-link", { hasText: "IDE Store" }).click();
      await page.locator("#store").waitFor({ timeout: 10000 });
      return;
    }
    if (await page.locator("#queue").count()) {
      await page.keyboard.press("Escape");
      await page.waitForSelector("#queue", { state: "detached", timeout: 10000 }).catch(() => null);
    }
  };

  if (phone) {
    await page.locator("cds-header-menu-button").first().click();
    await page.locator("#mobile-nav cds-side-nav-link", { hasText: "IDE Store" }).click();
  } else await chrome.command(page, "Open the IDE Store");
  const browsed = await settled(() => document.querySelectorAll('#store .store-row[data-app]').length === 10);
  check(`${at} the Store lists the example store's ten apps`, browsed, await page.evaluate(() => document.querySelector("#store")?.innerText.slice(0, 300) ?? "no store"));
  await shoot("browse");
  await page.locator('#store .store-kind[data-kind="game"]').click();
  const games = await settled(() => [...document.querySelectorAll("#store .store-row[data-app]")].map((row) => row.dataset.app).sort().join(",") === "catch,snake");
  check(`${at} Games shows only the games`, games, await page.evaluate(() => [...document.querySelectorAll("#store .store-row[data-app]")].map((row) => row.dataset.app).join(",")));
  await page.locator('#store .store-kind[data-kind="all"]').click();
  await page.locator("#store-search input").fill("apples");
  check(`${at} searching "apples" finds Snake by its summary`, await settled(() => [...document.querySelectorAll("#store .store-row[data-app]")].map((row) => row.dataset.app).join(",") === "snake"));

  const probed = async (label) => {
    for (const each of phone ? [320, 390] : [768, 1024, 1440]) {
      await page.setViewportSize({ width: each, height: 900 });
      await page.evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))));
      const found = await page.evaluate(probe, { pane: "#store", inset: 16, top: 8 });
      const faults = [...found.inset, ...found.edge, ...found.words, ...found.clipped, ...found.gaps, ...found.fields, ...found.sideways];
      check(`${label} at ${each}: text keeps its inset, one left edge, no broken words, nothing cut or sideways (${found.texts} texts)`, found.panes > 0 && faults.length === 0, faults.slice(0, 5).join("; "));
    }
    await page.setViewportSize({ width, height: width < 600 ? 844 : 900 });
  };
  await probed("the Store's apps");

  await page.locator('#store .store-row[data-app="snake"] .store-row-main').click();
  const paged = await settled(() => document.querySelector('#store-page[data-app="snake"] .store-rights') !== null);
  const facts = await page.evaluate(() => ({
    title: document.querySelector("#store-page h2")?.innerText ?? "",
    seal: document.querySelector("#store-page .store-facts .store-seal")?.innerText ?? "",
    rights: [...document.querySelectorAll("#store-page .store-rights li")].map((item) => item.innerText.trim()),
    versions: [...document.querySelectorAll("#store-page .store-release")].map((release) => release.innerText.split("\n")[0].trim()),
    shots: document.querySelectorAll("#store-page .store-shots img").length,
  }));
  check(
    `${at} Snake's page shows its seal verified, its rights, its version and its screenshot`,
    paged && facts.title === "Snake" && /Verified/.test(facts.seal) && facts.rights.includes("Network: none") && facts.versions.join(",") === "1.0.0" && facts.shots > 0,
    JSON.stringify(facts),
  );
  await shoot("page");
  await probed("Snake's page");

  await page.locator('#store-page [data-store="install"]').click();
  const asked = await until(() => events().find((event) => event.kind === "consent.asked" && event.payload.call.tag === "app_install"));
  check(`${at} Install proposes it on a consent card, and installs nothing yet`, !!asked && !existsSync(join(config, "apps/snake/app")), JSON.stringify(asked?.payload ?? null).slice(0, 300));
  const card = await opened(asked);
  check(
    `${at} the card asks to install Snake, signed and verified, listing its rights`,
    /Install Snake/.test(card.heading) && ["Project files: none", "Commands: none", "Network: none"].every((line) => card.rights.includes(line)) && card.buttons.includes("Install") && /verified/.test(card.notice),
    JSON.stringify(card),
  );
  await shoot("consent");
  await allowed("Install");
  const installed = await until(() => events().find((event) => event.kind === "app.installed"));
  check(`${at} allowing installs it and journals app.installed with its hash and seal`, !!installed && /^sha256:/.test(installed.payload.hash) && installed.payload.seal.tag === "verified" && existsSync(join(config, "apps/snake/app/Snake.elm")), JSON.stringify(installed?.payload ?? null));
  await back();

  const openable = await settled(() => document.querySelector('#store-page [data-store="open"]') !== null, null, 30000);
  check(`${at} its page offers Open once installed`, openable);
  if (openable) await page.locator('#store-page [data-store="open"]').click();
  const runs = await settled(
    () => {
      const canvas = [...document.querySelectorAll("x-drawing")].map((drawing) => drawing.shadowRoot?.querySelector("canvas")).find((canvas) => canvas && canvas.width > 0 && canvas.checkVisibility());
      const context = canvas?.getContext("2d");
      if (!context || !/Length 3/.test(document.body.innerText)) return false;
      const bytes = context.getImageData(0, 0, canvas.width, canvas.height).data;
      let green = 0;
      for (let at = 0; at < bytes.length; at += 4) if (bytes[at + 1] > 150 && bytes[at] < 120 && bytes[at + 3] > 200) green++;
      return green > 100;
    },
    null,
    90000,
  );
  check(`${at} Snake runs: its board draws the snake`, runs, await page.evaluate(() => JSON.stringify([...document.querySelectorAll("x-drawing")].map((d) => ({ shapes: d.held?.picture?.shapes?.length, meshes: !!d.held?.picture?.meshes, last: d.held?.picture?.shapes?.slice(-2), first: d.held?.picture?.shapes?.[0] }))).slice(0, 900)));
  await shoot("running");
  if (shots) {
    const board = await page.evaluate(() => [...document.querySelectorAll("x-drawing")].map((drawing) => drawing.shadowRoot?.querySelector("canvas")?.getBoundingClientRect().toJSON()).find((box) => box && box.width > 0));
    if (board) await page.screenshot({ path: join(shots, `snake-board-${width}.png`), clip: { x: board.x, y: board.y, width: board.width, height: board.height } });
  }

  const grown = join(scratch, "snake-1.1.0");
  cpSync(join(root, "examples/store/apps/snake"), grown, { recursive: true });
  const manifest = JSON.parse(readFileSync(join(grown, "app.json"), "utf8"));
  writeFileSync(join(grown, "app.json"), JSON.stringify({ ...manifest, version: "1.1.0", rights: { ...manifest.rights, network: { hosts: ["scores.example.com"] } } }, null, 2));
  const packed = join(scratch, "snake-1.1.0.teaapp");
  const cli = { env: { ...env, TEAIDE_CONFIG: join(scratch, "publisher") }, encoding: "utf8" };
  execFileSync(teaide, ["app", "pack", grown, "--out", packed], cli);
  execFileSync(teaide, ["app", "sign", packed, "--key", exampleKey], cli);
  execFileSync(teaide, ["app", "publish", packed, "--store", store, "--title", "TeaIDE example store", "--key", exampleKey], cli);

  if (phone) {
    await back();
    await page.locator('#store cds-content-switcher-item[value="installed"]').click();
  } else await chrome.command(page, "IDE Store: installed apps and updates");
  await page.locator('#store [data-store="refresh"]').click();
  const offered = await settled(() => document.querySelector('#store [data-store="update-snake"]') !== null);
  check(`${at} Installed shows Snake's update to 1.1.0`, offered, await page.evaluate(() => document.querySelector("#store")?.innerText.slice(0, 400) ?? ""));
  await shoot("installed");
  await page.locator('#store [data-store="update-snake"]').click();
  const again = await until(() => events().filter((event) => event.kind === "consent.asked" && event.payload.call.tag === "app_install")[1]);
  check(
    `${at} the update asks again, listing only the new right`,
    !!again && again.payload.call.step.tag === "grown" && JSON.stringify(again.payload.call.rights) === JSON.stringify(["Network: scores.example.com"]),
    JSON.stringify(again?.payload?.call ?? null),
  );
  const second = await opened(again);
  check(`${at} its card says Update Snake and lists the one new right`, /Update Snake/.test(second.heading) && second.rights.join("|") === "Network: scores.example.com", JSON.stringify(second));
  await allowed("Update");
  const updated = await until(() => events().find((event) => event.kind === "app.updated"));
  check(`${at} allowing updates it and journals app.updated with what grew`, !!updated && updated.payload.version === "1.1.0" && JSON.stringify(updated.payload.grown) === JSON.stringify(["Network: scores.example.com"]), JSON.stringify(updated?.payload ?? null));
  await back();
  const current = await settled(() => {
    const text = document.querySelector("#store")?.innerText ?? "";
    return /snake is updated from 1\.0\.0 to 1\.1\.0/.test(text) && !/to update|update is available/.test(text) && document.querySelector('#store [data-store="remove-snake"]') !== null;
  });
  check(`${at} after the update the notice says so and no update is left`, current, await page.evaluate(() => document.querySelector("#store")?.innerText.slice(0, 400) ?? ""));

  await page.locator('#store [data-store="remove-snake"]').click();
  const asksData = await settled(() => document.querySelectorAll('#store-remove cds-radio-button').length === 2);
  check(`${at} Remove asks whether to keep or delete its data`, asksData && /Remove Snake\?/.test(await page.evaluate(() => document.querySelector("#store-remove")?.innerText ?? "")));
  await shoot("remove");
  await page.locator('#store-remove cds-radio-button[value="delete"]').click();
  await page.locator('#store-remove [data-store="remove-confirm"]').click();
  const removed = await until(() => events().find((event) => event.kind === "app.removed"));
  check(`${at} removing with Delete journals app.removed and deletes its code and data`, !!removed && removed.payload.data.tag === "deleted" && !existsSync(join(config, "apps/snake")), JSON.stringify(removed?.payload ?? null));
  check(`${at} no page errors`, errors.length === 0, errors.join("; "));
  await page.context().close();
  stop(child);
};

for (const width of (process.env.STORE_WIDTHS ?? "1440,390").split(",").map(Number)) await journey(width);
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
