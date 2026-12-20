// Waiting for you (board M) on a taxonomy clone with the demo world's integrations and the replay agents. The tile on
// Home's first page, under the prompt, at 1440 and 390: the count, the newest rows with their Store icons, the sources; the feed: chips, New and Earlier today, Ask an
// agent primary on the newest only, a chip that filters, Later from the ⋯ menu; Ask an agent starts a chat in Chats
// with the item attached; words in the Home prompt follow Grafana and drop Stripe, and Undo takes it back. Then the
// phone at 390: three rows, the feed's actions at 44 px under the text, the item as a sheet. No page errors.
// Usage: node waiting.mjs [build dir] [screenshots dir].
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
import { mkdtempSync, mkdirSync, existsSync, readFileSync, writeFileSync, rmdirSync } from "node:fs";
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

const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}
const project = mkdtempSync(join(tmpdir(), "teaide-waiting-"));
rmdirSync(project);
execFileSync("git", ["clone", "-q", source, project]);
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\n", { flag: "a" });
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
writeFileSync(join(project, ".teaide/waiting.json"), JSON.stringify({ following: ["sentry", "github", "linear", "datadog", "stripe"], muted: [], later: [], seen: "2026-11-19T00:00:00Z" }));

const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy", TEAIDE_WAITING_NOW: "2026-11-19T06:00:00Z" },
});
process.on("exit", () => child.kill());
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(`${e}\n${e.stack ?? ""}`));
const settled = (fn, arg, timeout = 15000, on = page) => on.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shoot = async (name, target = page) => {
  if (shots) {
    mkdirSync(shots, { recursive: true });
    await target.screenshot({ path: join(shots, `${name}.png`) });
  }
};
const home = async (on) => {
  await on.goto(`${url}&workspace=home`);
  await on.waitForSelector(".hs-dot", { timeout: 30000 });
  return settled(() => {
    const first = document.querySelector("x-pages > .hs-widgets:first-child");
    const ask = first?.querySelector("#hs-ask-top")?.getBoundingClientRect();
    const tile = first?.querySelector(".hs-cell")?.querySelector(".hs-wait")?.closest(".hs-widget")?.getBoundingClientRect();
    return !!ask && ask.height > 0 && !!tile && tile.top >= ask.bottom && document.querySelectorAll(".hs-wait .hs-wait-row").length > 0 && document.querySelector(".hs-dot-current") === document.querySelectorAll(".hs-dot")[0];
  }, null, 60000, on);
};

check("the tile shows on Home's first page under the prompt, filled from the demo world's sources", await home(page));
const tile = await page.evaluate(() => {
  const face = document.querySelector(".hs-wait");
  const widget = face.closest(".hs-widget");
  return {
    count: Number(face.querySelector(".hs-wait-count").textContent),
    rows: [...face.querySelectorAll(".hs-wait-row")].map((row) => ({ title: row.querySelector(".hs-wait-t").textContent, age: row.querySelector(".hs-wait-m").textContent, icon: row.querySelector("img").getAttribute("src") })),
    names: face.querySelector(".hs-wait-names")?.textContent ?? "",
    more: face.querySelector(".hs-wait-wide")?.textContent ?? "",
    edge: getComputedStyle(widget).borderTopColor,
    pill: getComputedStyle(face.querySelector(".hs-wait-count")).backgroundColor,
  };
});
check("the count is a magenta pill and the top edge is magenta", tile.pill === "rgb(255, 126, 182)" && tile.edge === "rgb(255, 126, 182)", `${tile.pill} ${tile.edge}`);
check("the newest four rows, newest first, each with its source's Store icon", tile.rows.length === 4 && tile.rows[0].title === "Payment failed: insufficient funds" && tile.rows[0].age === "1 h" && tile.rows[0].icon === "/icons/apps/stripe.svg", JSON.stringify(tile.rows));
check("the sources line names what is followed, and how many more", tile.names === "Stripe, Linear, Sentry, GitHub, Datadog" && tile.more === `· +${tile.count - 4} more`, `${tile.names} ${tile.more}`);
check(
  "every icon loads",
  await settled(() => [...document.querySelectorAll(".hs-wait img")].every((img) => img.complete && img.naturalWidth > 0), null, 10000),
);
await shoot("waiting-home-1440");

await page.locator(".hs-wait").click();
check("the tile opens the feed", await settled(() => !!document.querySelector(".hs-wait-feed .hs-wait-card"), null, 20000));
const feed = await page.evaluate(() => ({
  chips: [...document.querySelectorAll(".hs-wait-chip")].map((chip) => chip.textContent.trim()),
  days: [...document.querySelectorAll(".hs-wait-day > span")].map((day) => day.textContent),
  cards: document.querySelectorAll(".hs-wait-card").length,
  primary: [...document.querySelectorAll(".hs-wait-card")].map((card) => !!card.querySelector(".hs-wait-pri")),
  fresh: document.querySelectorAll(".hs-wait-card.hs-wait-new").length,
}));
check("the chips: All with the count, then each source with its own", feed.chips[0] === `All ${tile.count}` && feed.chips.includes("Stripe 2") && feed.chips.length === 6, feed.chips.join(" | "));
check("New · 2 over what came since last seen, then Earlier today", feed.days.join(",") === "New · 2,Earlier today" && feed.fresh === 2, feed.days.join(","));
check("Ask an agent is primary on the newest card only", feed.cards === tile.count && feed.primary[0] && feed.primary.filter(Boolean).length === 1, JSON.stringify(feed.primary));
await shoot("waiting-feed-1440");

await page.locator(".hs-wait-chip", { hasText: "Linear" }).click();
check("a chip shows its source alone", await settled(() => [...document.querySelectorAll(".hs-wait-card .hs-wait-src")].every((line) => line.textContent.startsWith("Linear")) && document.querySelectorAll(".hs-wait-card").length === 1));
await page.locator(".hs-wait-chip").first().click();
await settled(() => document.querySelectorAll(".hs-wait-card").length > 1);

const second = await page.locator(".hs-wait-card").nth(1).getAttribute("data-waiting");
await page.locator(".hs-wait-card").nth(1).locator(".hs-wait-more").click();
check("⋯ opens Later and Mute this kind", await settled(() => [...document.querySelectorAll(".hs-wait-menu button")].map((b) => b.textContent).join(",") === "Later,Mute this kind"));
await page.locator(".hs-wait-menu button", { hasText: "Later" }).click();
check("Later puts the item off: it leaves the feed", await settled((title) => ![...document.querySelectorAll(".hs-wait-card")].some((card) => card.dataset.waiting === title), second, 15000), second);

await page.locator(".hs-wait-card").first().locator(".hs-wait-pri").click();
check("Ask an agent opens Chats", await settled(() => !!document.querySelector(".ch-thread"), null, 20000));
check(
  "the chat starts with the item attached as a block with its link",
  await settled(() => {
    const block = document.querySelector(".ch-thread .ch-waited");
    return !!block && /Stripe · Payment failed: insufficient funds/.test(block.innerText) && /Open in Stripe/.test(block.innerText) && /from Waiting for you/.test(block.innerText);
  }, null, 30000),
  await page.evaluate(() => document.querySelector(".ch-thread")?.innerText.slice(0, 400) ?? "none"),
);
check("the agent answers from the item", await settled(() => /insufficient funds, and the webhook/.test(document.querySelector(".ch-thread")?.innerText ?? ""), null, 60000));
await page.waitForTimeout(1000);
await shoot("waiting-ask-1440");

check("back on Home", await home(page));
const ask = page.locator("#hs-ask-top");
await ask.click();
await ask.fill("add Grafana alerts to Waiting for you, drop Stripe");
await ask.press("Enter");
check("the change asks for consent", await settled(() => [...document.querySelectorAll("button")].some((b) => b.textContent === "Allow once"), null, 60000));
await page.getByRole("button", { name: "Allow once" }).first().click();
check(
  "words change the tile: Grafana in, Stripe out, with Undo",
  await settled(() => {
    const face = document.querySelector(".hs-wait");
    const titles = [...(face?.querySelectorAll(".hs-wait-row img") ?? [])].map((img) => img.getAttribute("src"));
    return /Changed by your words: added Grafana, dropped Stripe/.test(face?.innerText ?? "") && titles.includes("/icons/apps/grafana.svg") && !titles.includes("/icons/apps/stripe.svg");
  }, null, 60000),
  await page.evaluate(() => document.querySelector(".hs-wait")?.innerText ?? "none"),
);
await shoot("waiting-words-1440");
await page.locator(".hs-wait-undo").click();
check(
  "Undo takes it back",
  await settled(() => {
    const face = document.querySelector(".hs-wait");
    return !!face?.querySelector(".hs-wait-names") && !face.querySelector(".hs-wait-undo") && face.querySelector(".hs-wait-row img")?.getAttribute("src") === "/icons/apps/stripe.svg";
  }, null, 30000),
);
check("the choices are kept in the project", JSON.parse(readFileSync(join(project, ".teaide/waiting.json"), "utf8")).following.join(",") === "sentry,github,linear,datadog,stripe");

const phone = await (await browser.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true })).newPage();
phone.on("pageerror", (e) => errors.push(`${e}\n${e.stack ?? ""}`));
check("390: the tile on the phone's first page under the prompt", await home(phone));
await settled(() => {
  const box = document.querySelector(".hs-wait").closest(".hs-widget").getBoundingClientRect();
  return box.left >= 0 && box.right <= window.innerWidth;
}, null, 5000, phone);
const small = await phone.evaluate(() => ({
  rows: [...document.querySelectorAll(".hs-wait .hs-wait-row")].filter((row) => row.offsetParent !== null).length,
  more: [...document.querySelectorAll(".hs-wait .hs-wait-narrow")].map((node) => node.textContent).join(""),
  inside: ((box) => box.left >= 0 && box.right <= window.innerWidth)(document.querySelector(".hs-wait").closest(".hs-widget").getBoundingClientRect()),
}));
check("390: three rows and how many more", small.rows === 3 && /^\+\d+ more$/.test(small.more) && small.inside, JSON.stringify(small));
const sized = await phone.evaluate(() => {
  const cell = document.querySelector("x-pages > .hs-widgets:first-child .hs-wait").closest(".hs-cell");
  const row = parseFloat(getComputedStyle(cell).getPropertyValue("--hs-row")) || parseFloat(getComputedStyle(cell.parentElement).gridAutoRows);
  const span = Number(getComputedStyle(cell).getPropertyValue("--h2"));
  return { height: Math.round(cell.getBoundingClientRect().height), keeps: Math.round(span * parseFloat(getComputedStyle(cell.parentElement).gridAutoRows) + (span - 1) * 16), span, row };
});
check("390: with items the tile keeps Home's sizing, its rows' full height", sized.height === sized.keeps && sized.span > 1, JSON.stringify(sized));
await shoot("waiting-home-390", phone);
await phone.locator(".hs-wait").tap();
await settled(() => !!document.querySelector(".hs-wait-card"), null, 20000, phone);
const acts = await phone.evaluate(() => {
  const card = document.querySelector(".hs-wait-card");
  const text = card.querySelector(".hs-wait-body").getBoundingClientRect();
  const buttons = [...card.querySelectorAll(".hs-wait-acts > *")].map((node) => node.getBoundingClientRect());
  return { under: buttons.every((box) => box.top >= text.bottom), tall: buttons.every((box) => Math.round(box.height) >= 44), wide: document.documentElement.scrollWidth <= window.innerWidth };
});
check("390: the actions sit under the text, 44 px tall, nothing wider than the phone", acts.under && acts.tall && acts.wide, JSON.stringify(acts));
await shoot("waiting-feed-390", phone);
await phone.locator(".hs-wait-body").first().tap();
check(
  "390: an item opens as a sheet with Ask an agent, Open and Later",
  await settled(() => [...document.querySelectorAll(".hs-wait-sheet .hs-wait-stack > *")].map((node) => node.textContent).join(",") === "Ask an agent,Open,Later", null, 10000, phone),
);
await shoot("waiting-sheet-390", phone);

check("no page errors", errors.length === 0, errors.join("\n").slice(0, 2000));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
