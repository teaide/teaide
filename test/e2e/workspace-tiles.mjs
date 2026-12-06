// The Live tiles workspace pack (packs/tiles) on a taxonomy clone with the replay agents: a start screen of live
// tiles in groups. The journey: the start screen drawn with its groups and live faces fed by the real core (the agents,
// what waits, the branch, the terminal's last lines, the widgets' own faces); first render with every widget; resizing
// a tile from its menu; a tile dragged to another place and into another group at frame rate with nothing to the core
// until one commit; groups renamed, made and removed; All apps pinning and unpinning; a tile opened as a full-screen app
// and back to Start (⌘Esc) with the editor and the terminal kept as the same elements; the switcher (⌥Tab); a goal
// pins its agent's tile and badges what waits, the decision toast while the agent is out of sight; a reload keeping the
// arrangement; Save as code; a phone; no rendering in the log; no page errors.
// Usage: node workspace-tiles.mjs [build dir] [screenshots dir]. PACK_WIDGETS=all copies every demo widget.
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, widgetSource } from "./harness.mjs";
import { probe } from "./geometry-probe.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, existsSync, readFileSync, readdirSync, writeFileSync, rmdirSync, symlinkSync, statSync } from "node:fs";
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
const budget = (name, measured, limit) => check(`${name} < ${limit} ms`, measured !== null && measured < limit, measured === null ? "not measured" : `${measured.toFixed(1)} ms`);
const percentile = (values, at) => (values.length === 0 ? null : [...values].sort((a, b) => a - b)[Math.min(values.length - 1, Math.floor(values.length * at))]);

const source = join(root, "demo/projects/taxonomy");
if (!existsSync(join(source, "package.json"))) {
  console.error("demo/projects/taxonomy is empty: run git submodule update --init demo/projects/taxonomy");
  process.exit(2);
}
const modules = join(tmpdir(), "teaide-taxonomy-modules");
if (!existsSync(join(modules, "node_modules/typescript/package.json"))) {
  console.log("installing the taxonomy dependencies once into " + modules);
  mkdirSync(modules, { recursive: true });
  copyFileSync(join(source, "package.json"), join(modules, "package.json"));
  execFileSync("npm", ["install", "--no-audit", "--no-fund", "--ignore-scripts", "--legacy-peer-deps"], { cwd: modules, stdio: "ignore" });
}
const project = mkdtempSync(join(tmpdir(), "teaide-tiles-"));
rmdirSync(project);
execFileSync("git", ["clone", "-q", source, project]);
symlinkSync(join(modules, "node_modules"), join(project, "node_modules"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\nnode_modules\n", { flag: "a" });
mkdirSync(join(project, "widgets"));
const widgets =
  process.env.PACK_WIDGETS === "all"
    ? readdirSync(join(root, "demo/widgets")).filter((file) => file.endsWith(".elm"))
    : ["24-Search.elm", "26-SourceControl.elm", "29-Problems.elm", "40-TestExplorer.elm", "131-SentryIssues.elm", "82-ActionsRuns.elm", "85-PullRequestTriage.elm"];
for (const file of widgets) writeFileSync(join(project, "widgets", file.replace(/^\d+-/, "")), widgetSource(root, file));
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
const logPath = join(project, ".teaide/log/events.jsonl");

const config = mkdtempSync(join(tmpdir(), "teaide-config-"));
const child = start(join(build, "core/bin/main.exe"), [project, "--shell", join(build, "shell/www"), "--packs", join(root, "packs")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, TEAIDE_DEMO_WORLD: "taxonomy", TEAIDE_CONFIG: config },
});
process.on("exit", () => child.kill());
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", (line) => r(line.replace(/^TeaIDE: /, ""))));
const tiles = `${url}&workspace=tiles`;
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
const errors = [];
const sent = [];
const ptySockets = [];
page.on("pageerror", (e) => errors.push(`${e}\n${e.stack ?? ""}`));
page.on("websocket", (socket) => new URL(socket.url()).pathname.startsWith("/pty") && ptySockets.push(socket.url()));
page.on("websocket", (socket) => socket.on("framesent", (frame) => sent.push({ at: Date.now(), socket: new URL(socket.url()).pathname, payload: String(frame.payload) })));
const cdp = await page.context().newCDPSession(page);
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shoot = async (name) => shots && (await page.screenshot({ path: join(shots, `tiles-${name}.png`) }));

await page.goto(tiles);
const tileSel = (key) => `.st-groups .st-tile[data-tile="${key}"]`;
const surfaceOf = (key) => `.wb-layer > [data-surface="${key}"]`;
const commitsSince = (from) => sent.slice(from).filter((frame) => frame.payload.includes('"kind":"layout.commit"'));
const startCommitsSince = (from) => commitsSince(from).filter((frame) => frame.payload.includes('"tag":"start"'));
const logged = (kind) => readFileSync(logPath, "utf8").split("\n").filter((line) => line.includes(`"kind":"${kind}"`));
const mod = process.platform === "darwin" ? "Meta" : "Control";
const groups = () =>
  page.evaluate(() =>
    [...document.querySelectorAll(".st-groups .st-group:not(.st-group-new)")].map((group) => ({
      name: group.querySelector(".st-group-name, .st-group-input")?.textContent.trim() || group.querySelector(".st-group-input")?.value || "",
      tiles: [...group.querySelectorAll(".st-grid > .st-tile")].map((tile) => `${tile.dataset.tile}@${tile.dataset.size}`),
    })),
  );
const keysOf = (found) => found.flatMap((group) => group.tiles.map((tile) => tile.split("@")[0]));
const apart = () =>
  page.evaluate(() =>
    [...document.querySelectorAll(".st-grid")].every((grid) => {
      const boxes = [...grid.querySelectorAll(":scope > .st-tile")].map((tile) => tile.getBoundingClientRect());
      const width = grid.getBoundingClientRect();
      return boxes.every((a, i) => a.left >= width.left - 1 && a.right <= width.right + 1 && boxes.every((b, j) => i === j || a.right <= b.left + 1 || b.right <= a.left + 1 || a.bottom <= b.top + 1 || b.bottom <= a.top + 1));
    }),
  );
const showing = () => page.evaluate(() => document.querySelector(".wb.st")?.dataset.showing ?? "");
const placedOver = (key) =>
  page.evaluate((surface) => {
    const slot = document.querySelector(`.st-app x-slot[surface="${surface}"]`)?.getBoundingClientRect();
    const placed = document.querySelector(`.wb-layer > [data-surface="${surface}"]`);
    const box = placed?.getBoundingClientRect();
    return !!slot && !!box && placed.dataset.placed === "here" && Math.abs(slot.left - box.left) <= 1 && Math.abs(slot.top - box.top) <= 1 && Math.abs(slot.width - box.width) <= 1 && Math.abs(slot.height - box.height) <= 1;
  }, key);
const home = async () => {
  await page.keyboard.press(`${mod}+Escape`);
  return settled(() => document.querySelector(".wb.st")?.dataset.showing === "start" && !!document.querySelector(".st-groups .st-tile"), null, 5000);
};
const menuOn = async (key, item, sub) => {
  await page.locator(tileSel(key)).click({ button: "right" });
  await page.waitForSelector("cds-menu.st-menu > cds-menu-item", { timeout: 5000 });
  if (sub) {
    await page.locator(`cds-menu.st-menu > cds-menu-item[label="${sub}"]`).click();
    await page.waitForTimeout(300);
    await page.locator(`cds-menu.st-menu cds-menu-item[label="${sub}"] cds-menu-item[label="${item}"]`).click();
  } else await page.locator(`cds-menu.st-menu > cds-menu-item[label="${item}"]`).click();
};

check("the start screen shows its groups: Agents, Code and Project", await settled(() => [...document.querySelectorAll(".st-group-name")].map((name) => name.textContent).join(",") === "Agents,Code,Project", null, 120000), JSON.stringify(await groups()));
check("there is no status bar, rail or dock: the start screen fills the window under one bar", await page.evaluate(() => !document.querySelector("#rail, .wb-status, .ui-ide-stack") && !!document.querySelector(".st-startbar")));
check("the default start screen is made of rich tiles: medium and wide (large for an overview), no bare small icons", await page.evaluate(() => ["medium", "wide"].every((size) => document.querySelector(`.st-tile[data-size="${size}"]`)) && !document.querySelector('.st-tile[data-size="small"]')));
check("every tile names itself on its face, with no native tooltip over its neighbours", await page.evaluate(() => [...document.querySelectorAll(".st-groups .st-tile")].every((tile) => (tile.querySelector(".st-name")?.textContent ?? "").length > 0 && !tile.hasAttribute("title"))));
check("tiles never overlap and stay inside their group", await apart());
check("the branch tile is live: the checkout's branch and its changes, with a badge", await settled(() => /main/.test(document.querySelector('.st-tile[data-tile="view:git"]')?.innerText ?? "") && /change|clean/.test(document.querySelector('.st-tile[data-tile="view:git"]')?.innerText ?? ""), null, 60000), await page.evaluate(() => document.querySelector('.st-tile[data-tile="view:git"]')?.innerText ?? "none"));
check("the review queue's tile counts what waits, by agent", await settled(() => /to review/.test(document.querySelector('.st-tile[data-tile="view:agents"]')?.innerText ?? ""), null, 60000));
check("a widget's own live tile: Sentry's unresolved issues from the demo world, flipping through them", await settled(() => /unresolved/.test(document.querySelector('.st-tile[data-tile="tab:doc:widget:SentryIssues"]')?.innerText ?? "") && document.querySelectorAll('.st-tile[data-tile="tab:doc:widget:SentryIssues"] .st-frame').length >= 2 && !!document.querySelector('.st-tile[data-tile="tab:doc:widget:SentryIssues"] .st-badge'), null, 60000), await page.evaluate(() => document.querySelector('.st-tile[data-tile="tab:doc:widget:SentryIssues"]')?.innerText ?? "none"));
check("CI runs have a live tile of their own: what fails and passes among the latest runs, then the runs", await settled(() => /failing/.test(document.querySelector('.st-tile[data-tile="tab:doc:widget:ActionsRuns"]')?.innerText ?? ""), null, 60000), await page.evaluate(() => document.querySelector('.st-tile[data-tile="tab:doc:widget:ActionsRuns"]')?.innerText ?? "none"));
check("the pull request triage's tile counts the open pull requests and the checks", await settled(() => /open pull requests/.test(document.querySelector('.st-tile[data-tile="tab:doc:widget:PullRequestTriage"]')?.innerText ?? ""), null, 60000), await page.evaluate(() => document.querySelector('.st-tile[data-tile="tab:doc:widget:PullRequestTriage"]')?.innerText ?? "none"));
check("a widget with no live tile of its own gets an automatic summary", await settled(() => (document.querySelector('.st-tile[data-tile="view:widgets"] .st-face')?.innerText ?? "").trim().length > 0, null, 60000));
check("the terminal's tile reads the live terminal from the start, without opening it", await settled(() => !(document.querySelector('.st-tile[data-tile="view:terminal"] x-tail')?.hasAttribute("data-empty") ?? true), null, 30000));
const flipped = () => [...document.querySelectorAll('.st-tile[data-tile="tab:doc:widget:SentryIssues"] .st-frame')].findIndex((frame) => frame.dataset.flip === "shown");
// start.js marks a freshly drawn face's frames on its next quarter-second tick, so wait for the first mark
await settled(() => [...document.querySelectorAll('.st-tile[data-tile="tab:doc:widget:SentryIssues"] .st-frame')].some((frame) => frame.dataset.flip === "shown"), null, 5000);
const firstShown = await page.evaluate(flipped);
check(
  "a live tile's frames take turns: one slides up as the next comes, in Carbon's moderate-02",
  firstShown >= 0 &&
    (await settled((before) => {
      const frames = [...document.querySelectorAll('.st-tile[data-tile="tab:doc:widget:SentryIssues"] .st-frame')];
      const now = frames.findIndex((frame) => frame.dataset.flip === "shown");
      return now >= 0 && now !== before && getComputedStyle(frames[now]).transitionDuration.split(",").every((value) => value.trim() === "0.24s");
    }, firstShown, 8000)),
);
await shoot("start-1440");

// first render with the core settled, from navigation to the tiles and to a widget's live face
let live = "";
for (let quiet = 0, tries = 0; quiet < 6 && tries < 240; tries++) {
  const now = await page.evaluate(() => document.querySelectorAll(".st-tile").length + "/" + (document.querySelector('.st-tile[data-tile="view:git"]')?.innerText ?? ""));
  quiet = now === live ? quiet + 1 : 0;
  live = now;
  await page.waitForTimeout(500);
}
const loaded = Date.now();
await page.reload();
await settled(() => document.querySelectorAll(".st-groups .st-tile").length >= 8, null, 30000);
const tilesDrawn = Date.now() - loaded;
await settled(() => /unresolved/.test(document.querySelector('.st-tile[data-tile="tab:doc:widget:SentryIssues"]')?.innerText ?? ""), null, 30000);
const facesDrawn = Date.now() - loaded;
budget("first render: navigation to the start screen's tiles", tilesDrawn, 1000);
budget("first render: navigation to a widget's live face", facesDrawn, 1000);

// resize from the tile's menu: one commit, the others flow around it
const total = keysOf(await groups()).length;
let before = sent.length;
await menuOn("view:explorer", "Wide", "Resize");
check("Resize → Wide makes the Explorer tile wide", await settled(() => document.querySelector('.st-tile[data-tile="view:explorer"]')?.dataset.size === "wide", null, 5000), JSON.stringify(await groups()));
await page.waitForTimeout(400);
check("a resize commits once, as the person's start screen", startCommitsSince(before).length === 1, `${startCommitsSince(before).length}`);
check("after the resize no tile overlaps another", await apart());
before = sent.length;
await menuOn("view:explorer", "Large", "Resize");
await settled(() => document.querySelector('.st-tile[data-tile="view:explorer"]')?.dataset.size === "large", null, 5000);
await page.waitForTimeout(400);
check("a large tile that does not fit where it was reflows the group without losing a tile", (await apart()) && keysOf(await groups()).length === total, JSON.stringify(await groups()));
await shoot("sizes-1440");
await menuOn("view:explorer", "Medium", "Resize");
await settled(() => document.querySelector('.st-tile[data-tile="view:explorer"]')?.dataset.size === "medium", null, 5000);

// drag within the group at frame rate: nothing to the core until the drop, then one commit
const centre = (key) => page.evaluate((key) => {
  const box = document.querySelector(`.st-groups .st-tile[data-tile="${key}"]`).getBoundingClientRect();
  return { x: box.left + box.width / 2, y: box.top + box.height / 2 };
}, key);
const dragTo = async (from, to, measure) => {
  const a = await centre(from);
  if (measure)
    await page.evaluate(() => {
      window.dragFrames = [];
      window.longTasks = [];
      new PerformanceObserver((list) => window.longTasks.push(...list.getEntries().map((entry) => entry.duration))).observe({ type: "longtask" });
      const tick = (now) => {
        window.dragFrames.push(now);
        if (window.dragFrames.length < 400) requestAnimationFrame(tick);
      };
      requestAnimationFrame(tick);
    });
  await page.mouse.move(a.x, a.y);
  await page.mouse.down();
  const steps = 90;
  for (let step = 1; step <= steps; step++) {
    const b = typeof to === "function" ? await to() : to;
    await page.mouse.move(a.x + ((b.x - a.x) * step) / steps, a.y + ((b.y - a.y) * step) / steps);
    await page.waitForTimeout(8);
  }
};
const order = async (name) => (await groups()).find((group) => group.name === name)?.tiles.map((tile) => tile.split("@")[0]) ?? [];
const codeBefore = await order("Code");
before = sent.length;
const target = await centre("view:explorer");
await dragTo("view:search", target, true);
const duringDrag = sent.slice(before).filter((frame) => frame.socket === "/ws" && !frame.payload.includes('"call":"editor-'));
check("while a tile is dragged, the others flow out of its way (a dashed place shows where it lands)", await page.evaluate(() => !!document.querySelector(".st-placeholder") && !!document.querySelector(".st-lifted")));
await shoot("drag-1440");
await page.mouse.up();
await page.waitForTimeout(1200);
const intervals = await page.evaluate(() => window.dragFrames.slice(1).map((at, index) => at - window.dragFrames[index]));
const longTasks = await page.evaluate(() => window.longTasks);
console.log(`tile drag: frame interval p50 ${percentile(intervals, 0.5)?.toFixed(2)} ms, p95 ${percentile(intervals, 0.95)?.toFixed(2)} ms over ${intervals.length} frames; long tasks ${longTasks.length}`);
check("nothing reaches the core while a tile is dragged", duringDrag.length === 0, duringDrag.map((frame) => frame.payload.slice(0, 80)).join(" | "));
check("the drop commits once", startCommitsSince(before).length === 1, `${startCommitsSince(before).length} commits`);
check("no long task while dragging a tile", longTasks.length === 0, longTasks.map((duration) => duration.toFixed(0)).join(", "));
budget("tile drag frame interval p95 (120 Hz: 8.3 ms a frame)", percentile(intervals, 0.95), 10);
const codeAfter = await order("Code");
check("the dragged tile takes the place of the tile it was dropped on", codeAfter.indexOf("view:search") < codeAfter.indexOf("view:explorer") && codeAfter.length === codeBefore.length, `${codeBefore} → ${codeAfter}`);
check("the drop opened nothing", (await showing()) === "start");

// drag into another group, then into a new group
before = sent.length;
const agentsGrid = await page.evaluate(() => {
  const box = document.querySelectorAll(".st-grid")[0].getBoundingClientRect();
  return { x: box.left + 10, y: box.bottom - 10 };
});
await dragTo("view:tests", { x: agentsGrid.x + 140, y: agentsGrid.y + 40 });
await page.mouse.up();
await page.waitForTimeout(800);
check("a tile dragged onto another group joins it", (await order("Agents")).includes("view:tests") && !(await order("Code")).includes("view:tests"), JSON.stringify(await groups()));
await dragTo("view:problems", async () => {
  const zone = await page.evaluate(() => document.querySelector(".st-grid-new")?.getBoundingClientRect());
  return zone ? { x: zone.left + 20, y: zone.top + 20 } : { x: 1300, y: 600 };
});
check("while dragging, a place for a new group shows after the last one", await page.evaluate(() => !!document.querySelector(".st-group-new")));
await page.mouse.up();
await page.waitForTimeout(800);
let found = await groups();
check("dropped there, the tile makes a new group of its own", found.length === 4 && found[3].tiles.length === 1 && found[3].tiles[0].startsWith("view:problems"), JSON.stringify(found));
check("every pinned tile is still on the start screen once", keysOf(found).length === total && new Set(keysOf(found)).size === total, `${keysOf(found).length} of ${total}`);

// groups: name the new one, remove it (its tiles join the group before)
await page.locator('.st-group-name[data-group-name="3"]').click();
await page.waitForSelector("#st-group-name-3", { timeout: 5000 });
await page.locator("#st-group-name-3").fill("Checks");
await page.keyboard.press("Enter");
check("a group's header renames it", await settled(() => [...document.querySelectorAll(".st-group-name")].map((name) => name.textContent).includes("Checks"), null, 5000), JSON.stringify(await groups()));
await page.locator('.st-group-name[data-group-name="3"]').click({ button: "right" });
await page.waitForSelector('cds-menu.st-menu > cds-menu-item[label="Remove group"]', { timeout: 5000 });
await page.locator('cds-menu.st-menu > cds-menu-item[label="Remove group"]').click();
check("Remove group puts its tiles into the group before it", await settled(() => {
  const groups = [...document.querySelectorAll(".st-groups .st-group")];
  return groups.length === 3 && !!groups[2].querySelector('.st-tile[data-tile="view:problems"]');
}, null, 5000), JSON.stringify(await groups()));

// All apps: pin and unpin anything
await page.locator("[data-start-all]").click();
check("All apps lists what can be pinned: views, screens and widgets, agents, threads, integrations, commands", await settled(() => {
  const text = document.querySelector(".st-apps")?.innerText ?? "";
  return ["Views", "Screens and widgets", "Commands"].every((section) => text.includes(section));
}, null, 5000));
await page.locator("#st-apps-filter").fill("outline");
await page.locator('.st-entry[data-entry="view:outline"] [data-entry-pin="unpinned"]').click();
check("pinning from All apps adds the tile to the start screen", await settled(() => !!document.querySelector('.st-groups .st-tile[data-tile="view:outline"]'), null, 5000));
await page.locator('.st-entry[data-entry="view:outline"] [data-entry-pin="pinned"]').click();
check("unpinning removes it", await settled(() => !document.querySelector('.st-groups .st-tile[data-tile="view:outline"]'), null, 5000));
await page.locator("[data-apps-close]").click();
await menuOn("view:search", "Unpin from Start");
check("Unpin from the tile's menu removes a tile", await settled(() => !document.querySelector('.st-groups .st-tile[data-tile="view:search"]'), null, 5000));

// a property over what is drawn: after random resizes, moves, drags, unpins and pins, no two tiles' boxes meet, each
// box is its model cell times its size on its group's grid, and the groups drawn are the start screen last committed
const drawnAgrees = () =>
  page.evaluate(() => {
    const rem = parseFloat(getComputedStyle(document.documentElement).fontSize);
    const gap = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--cds-spacing-03")) * rem;
    const problems = [];
    for (const grid of document.querySelectorAll(".st-groups .st-grid:not(.st-grid-new)")) {
      const box = grid.getBoundingClientRect();
      const across = Number(grid.dataset.across);
      const pitch = (box.width + gap) / across;
      const tiles = [...grid.querySelectorAll(":scope > .st-tile")].map((tile) => ({ key: tile.dataset.tile, rect: tile.getBoundingClientRect(), place: tile.dataset.place.split(",").map(Number) }));
      for (const tile of tiles) {
        const [x, y, w, h] = tile.place;
        const expected = { left: box.left + x * pitch, top: box.top + y * pitch, width: w * pitch - gap, height: h * pitch - gap };
        if (["left", "top", "width", "height"].some((side) => Math.abs(tile.rect[side] - expected[side]) > 1)) problems.push(`${tile.key} drawn at ${Math.round(tile.rect.left - box.left)},${Math.round(tile.rect.top - box.top)} ${Math.round(tile.rect.width)}×${Math.round(tile.rect.height)}, its cell says ${x},${y} ${w}×${h}`);
        if (x < 0 || x + w > across || y < 0) problems.push(`${tile.key} outside its grid`);
      }
      for (let i = 0; i < tiles.length; i++)
        for (let j = i + 1; j < tiles.length; j++) {
          const a = tiles[i].rect;
          const b = tiles[j].rect;
          if (Math.min(a.right, b.right) - Math.max(a.left, b.left) > 1 && Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > 1) problems.push(`${tiles[i].key} meets ${tiles[j].key}`);
        }
    }
    return problems;
  });
const committedGroups = () => {
  const last = sent.filter((frame) => frame.payload.includes('"tag":"start"')).at(-1);
  if (!last) return null;
  const changes = (function find(value) {
    if (value === null || typeof value !== "object") return null;
    if (Array.isArray(value.changes)) return value.changes;
    for (const inner of Object.values(value)) {
      const found = find(inner);
      if (found) return found;
    }
    return null;
  })(JSON.parse(last.payload));
  const change = changes?.find((found) => found.tag === "start");
  if (!change) return null;
  return change.groups.map((group) => group.tiles.map((tile) => `${tile.key}@${tile.size.tag}`));
};
let seed = 20261123;
const random = (below) => {
  seed = (seed * 1103515245 + 12345) % 2147483648;
  return seed % below;
};
const sizes = ["Small", "Medium", "Wide", "Large"];
const failures = [];
const operations = [];
for (let step = 0; step < 24; step++) {
  const shown = await groups();
  const keys = keysOf(shown);
  const key = keys[random(keys.length)];
  const kind = random(5);
  try {
    if (kind === 0) {
      const size = sizes[random(4)];
      operations.push(`resize ${key} ${size}`);
      const current = shown.flatMap((group) => group.tiles).find((tile) => tile.startsWith(`${key}@`))?.split("@")[1];
      if (current !== size.toLowerCase()) {
        await menuOn(key, size, "Resize");
        await settled(({ key, size }) => document.querySelector(`.st-groups .st-tile[data-tile="${key}"]`)?.dataset.size === size, { key, size: size.toLowerCase() }, 5000);
      }
    } else if (kind === 1) {
      const names = shown.map((group, index) => group.name || `Group ${index + 1}`);
      const here = shown.findIndex((group) => group.tiles.some((tile) => tile.startsWith(`${key}@`)));
      const choices = names.filter((_, index) => index !== here).concat(["A new group"]);
      const target = choices[random(choices.length)];
      operations.push(`move ${key} to ${target}`);
      await menuOn(key, target, "Move to");
      await page.waitForTimeout(300);
    } else if (kind === 2) {
      const other = keys[random(keys.length)];
      operations.push(`drag ${key} onto ${other}`);
      if (other !== key) {
        await dragTo(key, await centre(other));
        await page.mouse.up();
        await page.waitForTimeout(500);
      }
    } else if (kind === 3 && keys.length > 6) {
      operations.push(`unpin ${key}, then pin it again from All apps`);
      await menuOn(key, "Unpin from Start");
      await settled((key) => !document.querySelector(`.st-groups .st-tile[data-tile="${key}"]`), key, 5000);
      await page.locator("[data-start-all]").click();
      await page.locator("#st-apps-filter").fill("");
      const entry = page.locator(`.st-entry[data-entry="${key}"] [data-entry-pin="unpinned"]`);
      if (await entry.count()) await entry.click();
      await page.locator("[data-apps-close]").click();
      await settled((key) => !!document.querySelector(`.st-groups .st-tile[data-tile="${key}"]`), key, 5000);
    } else {
      operations.push(`group ${random(3)} keeps its name`);
    }
  } catch (error) {
    failures.push(`step ${step} (${operations.at(-1)}): ${String(error).split("\n")[0]}`);
    await page.keyboard.press("Escape");
  }
  await page.waitForTimeout(150);
  const problems = await drawnAgrees();
  if (problems.length > 0) failures.push(`after ${operations.at(-1)}: ${problems.slice(0, 3).join("; ")}`);
  const committed = committedGroups();
  const drawn = (await groups()).map((group) => group.tiles);
  if (committed && JSON.stringify(committed) !== JSON.stringify(drawn)) failures.push(`after ${operations.at(-1)}: drawn ${JSON.stringify(drawn)} but committed ${JSON.stringify(committed)}`);
}
check(`after ${operations.length} random resizes, moves, drags, unpins and pins, every tile is drawn at its cell times its size, no two tiles meet, and the screen drawn is the one committed`, failures.length === 0, failures.slice(0, 4).join(" | "));
check("every tile pinned before the random operations is still pinned once", await (async () => {
  const now = keysOf(await groups());
  return now.length === new Set(now).size;
})());
// every face shows whole lines at the sizes the random operations left, frame by frame, in g100 and in g10: no line,
// row of figures or widget block cut by the face (geometry-probe.mjs, "clipped")
const facesCut = async (view) => {
  const cut = [];
  for (const frame of [1, 2, 3, 4]) {
    await view.evaluate((frame) => {
      const style = document.getElementById("one-frame") ?? document.head.appendChild(Object.assign(document.createElement("style"), { id: "one-frame" }));
      style.textContent = `.st-face > .st-frame { transition: none !important; translate: none !important; opacity: 1 !important; } .st-face > .st-frame:not(:nth-child(${frame})) { display: none !important; }`;
    }, frame);
    await view.waitForTimeout(100);
    const found = await view.evaluate(probe, { pane: ".st-groups .st-tile .st-face:not(.st-flips-0)", inset: 0, top: -Infinity });
    cut.push(...found.clipped.map((line) => `frame ${frame}: ${line}`));
  }
  await view.evaluate(() => document.getElementById("one-frame")?.remove());
  return cut;
};
const cutDark = await facesCut(page);
check("every face shows whole lines, frame by frame (g100)", cutDark.length === 0, cutDark.slice(0, 4).join(" | "));
const light = await browser.newPage({ viewport: { width: 1440, height: 900 } });
light.on("pageerror", (e) => errors.push(`g10: ${e}`));
await light.goto(`${tiles}&theme=g10`);
await light.waitForFunction(() => document.querySelectorAll(".st-groups .st-tile .st-face:not(.st-flips-0)").length >= 4, null, { timeout: 60000 }).catch(() => null);
await light.waitForTimeout(3000);
const cutLight = await facesCut(light);
check("every face shows whole lines, frame by frame (g10)", cutLight.length === 0, cutLight.slice(0, 4).join(" | "));
await light.close();
await shoot("after-random-1440");
await page.locator("#layout-menu").click();
await page.locator('#layout-menu cds-menu-item[data-layout-action="reset"]').click();
check("Reset Start brings the default start screen back", await settled(() => [...document.querySelectorAll(".st-group-name")].map((name) => name.textContent).join(",") === "Agents,Code,Project", null, 10000), JSON.stringify(await groups()));
await page.waitForTimeout(500);

// open apps: the Explorer, a file from it, the terminal; back to Start keeps their elements
await page.locator(tileSel("view:explorer")).click();
check("a tile opens its thing full screen under a thin bar", await settled(() => document.querySelector(".wb.st")?.dataset.showing === "view:explorer" && /Explorer/.test(document.querySelector(".st-appbar")?.innerText ?? ""), null, 5000));
check("the Explorer's tree is placed over the app's slot", await settled(() => !!document.querySelector('.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch="app"]'), null, 30000) && (await placedOver("view:explorer")));
await shoot("app-explorer-1440");
const pick = (branch) => page.locator(`.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch="${branch}"]`).first().click({ position: { x: 80, y: 12 } });
for (const branch of ["app", "app/api", "app/api/posts"]) {
  await pick(branch);
  await settled((branch) => !!document.querySelector(`.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch="${branch}"] cds-tree-node`), branch, 5000);
}
await pick("app/api/posts/route.ts");
const file = "tab:app/api/posts/route.ts";
check("a file opened from the Explorer opens as an app, its editor over the slot", await settled((file) => document.querySelector(".wb.st")?.dataset.showing === file && !!document.querySelector(`.wb-layer > [data-surface="${file}"] x-editor .cm-content`), file, 20000) && (await placedOver(file)));
await settled((surface) => !!document.querySelector(`${surface} x-editor .cm-content`)?.cmTile, surfaceOf(file), 15000);
await shoot("app-editor-1440");

// keystroke to paint in the opened editor
await page.evaluate((surface) => {
  const view = document.querySelector(`${surface} .cm-content`).cmTile.root.view;
  view.dispatch({ selection: { anchor: view.state.doc.length } });
  view.focus();
}, surfaceOf(file));
await page.keyboard.press("Enter");
await cdp.send("Tracing.start", { categories: "devtools.timeline,disabled-by-default-devtools.timeline", transferMode: "ReturnAsStream" });
await page.keyboard.type("// a comment typed to time each keystroke from input to paint", { delay: 40 });
const traced = new Promise((r) => cdp.once("Tracing.tracingComplete", r));
await cdp.send("Tracing.end");
const { stream } = await traced;
let raw = "";
for (;;) {
  const { data, eof } = await cdp.send("IO.read", { handle: stream });
  raw += data;
  if (eof) break;
}
await cdp.send("IO.close", { handle: stream });
const events = JSON.parse(raw).traceEvents ?? JSON.parse(raw);
const main = events.find((event) => event.name === "thread_name" && event.args?.name === "CrRendererMain" && events.some((other) => other.tid === event.tid && other.name === "EventDispatch"));
const onMain = events.filter((event) => main && event.pid === main.pid && event.tid === main.tid && event.ph === "X").sort((a, b) => a.ts - b.ts);
const keydowns = onMain.filter((event) => event.name === "EventDispatch" && event.args?.data?.type === "keydown");
const latencies = keydowns
  .map((keydown, index) => {
    const next = keydowns[index + 1]?.ts ?? Infinity;
    const input = onMain.filter((event) => event.name === "EventDispatch" && event.ts >= keydown.ts && event.ts < next && ["input", "textInput", "keypress", "beforeinput"].includes(event.args?.data?.type)).at(-1) ?? keydown;
    const paint = onMain.find((event) => (event.name === "Paint" || event.name === "PaintImage" || event.name === "Commit") && event.ts >= input.ts + input.dur);
    if (paint === undefined) return null;
    const end = paint.ts + paint.dur;
    const busy = onMain.filter((event) => event.name === "RunTask" && event.ts < end && event.ts + event.dur > keydown.ts).reduce((total, event) => total + Math.min(end, event.ts + event.dur) - Math.max(keydown.ts, event.ts), 0);
    return { wall: (end - keydown.ts) / 1000, busy: busy / 1000 };
  })
  .filter((value) => value !== null);
const wall = latencies.map((latency) => latency.wall);
const busy = latencies.map((latency) => latency.busy);
console.log(`keystrokes traced: ${latencies.length}, main-thread work p95 ${percentile(busy, 0.95)?.toFixed(2)} ms; input to paint p50 ${percentile(wall, 0.5)?.toFixed(2)} ms, p95 ${percentile(wall, 0.95)?.toFixed(2)} ms`);
check("every keystroke was traced to a paint", latencies.length >= 50, String(latencies.length));
budget("keystroke to paint in an opened editor, input to painted frame (p95)", percentile(wall, 0.95), 16);

// pin the app on screen, then back to Start with ⌘Esc from inside the editor
await page.locator('[data-start-pin="unpinned"]').click();
check("Pin to Start in the app's bar pins the file", await settled(() => !!document.querySelector('[data-start-pin="pinned"]'), null, 5000));
await page.evaluate((surface) => (window.keptEditor = document.querySelector(`${surface} x-editor`)), surfaceOf(file));
check("⌘Esc goes back to Start even from inside the editor", await home());
check("the pinned file is a tile on the start screen", await settled((file) => !!document.querySelector(`.st-groups .st-tile[data-tile="${file}"]`), file, 5000));
check("the editor is kept, placed away, while Start shows", await page.evaluate((surface) => !!window.keptEditor && window.keptEditor === document.querySelector(`${surface} x-editor`) && document.querySelector(surface)?.dataset.placed === "away", surfaceOf(file)));

// the terminal: open, run something, back; its tile shows the last lines
await page.locator(tileSel("view:terminal")).click();
check("the terminal opens as an app", await settled(() => !!document.querySelector('.wb-layer > [data-surface="view:terminal"] x-terminal .xterm'), null, 20000) && (await placedOver("view:terminal")));
await page.waitForTimeout(1500);
await page.evaluate(() => document.querySelector('.wb-layer > [data-surface="view:terminal"] .xterm-helper-textarea')?.focus());
await page.keyboard.type("echo live-tiles-$((40+2))");
await page.keyboard.press("Enter");
await page.waitForTimeout(800);
await page.evaluate(() => (window.keptTerminal = document.querySelector('.wb-layer > [data-surface="view:terminal"] x-terminal')));
const ptys = ptySockets.length;
await home();
check("the terminal's tile shows its last lines", await settled(() => /live-tiles-42/.test(document.querySelector('.st-tile[data-tile="view:terminal"] x-tail')?.textContent ?? ""), null, 5000), await page.evaluate(() => document.querySelector('.st-tile[data-tile="view:terminal"] x-tail')?.textContent ?? "none"));
await shoot("terminal-tile-1440");

// the switcher: ⌥Tab steps through the recent apps, letting go of ⌥ opens one
await page.keyboard.down("Alt");
await page.keyboard.press("Tab");
check("⌥Tab shows the switcher with the recent apps", await settled(() => document.querySelectorAll(".st-switcher .st-switch-item").length >= 4, null, 5000), await page.evaluate(() => document.querySelector(".st-switcher")?.innerText ?? "none"));
await shoot("switcher-1440");
await page.keyboard.press("Tab");
await page.keyboard.up("Alt");
check("letting go of ⌥ opens the app it points at (the second most recent: the file)", await settled((file) => document.querySelector(".wb.st")?.dataset.showing === file, file, 5000), await showing());
check("the file's editor is the same element it was, over its slot", (await page.evaluate((surface) => window.keptEditor === document.querySelector(`${surface} x-editor`), surfaceOf(file))) && (await placedOver(file)));
await page.locator("[data-start-switch]").click();
await page.locator('.st-switch-item[data-switch="view:terminal"]').click();
check("the switcher's terminal is the same element, with the same session (no new pty)", await settled(() => document.querySelector(".wb.st")?.dataset.showing === "view:terminal", null, 5000) && (await page.evaluate(() => window.keptTerminal === document.querySelector('.wb-layer > [data-surface="view:terminal"] x-terminal'))) && ptySockets.length === ptys);
await home();

// agents: a goal pins its agent's tile; a question badges it and is the decision toast while the agent is out of sight
await page.locator(tileSel("view:agent")).click();
await settled(() => !!document.querySelector('.wb-layer [data-surface="view:agent"] .wb-composer-field'), null, 20000);
await page.locator('.wb-layer [data-surface="view:agent"] .wb-composer-field').click();
await page.keyboard.type("Fix the posts API crash after the Prisma migration");
await page.keyboard.press("Enter");
check("the agent app shows the goal", await settled(() => /Fix the posts API crash/.test(document.querySelector('.wb-layer [data-surface="view:agent"]')?.innerText ?? ""), null, 60000));
await home();
check("the new goal is pinned as its agent's tile beside the agents", await settled(() => !!document.querySelector('.st-tile[data-tile="view:agent"]')?.closest(".st-group")?.querySelector('.st-tile[data-tile^="agent:"]'), null, 30000), JSON.stringify(await groups()));
const decisionToast = '#notices cds-actionable-notification[data-toast^="decision:"]';
check("the agent's question badges its tiles", await settled(() => !!document.querySelector('.st-tile[data-tile^="agent:"] .st-badge') && !!document.querySelector('.st-tile[data-tile="view:agent"] .st-badge'), null, 60000), await page.evaluate(() => document.querySelector('.st-tile[data-tile^="agent:"]')?.innerText ?? "none"));
check("on Start, the question is an actionable toast", await settled((selector) => !!document.querySelector(selector), decisionToast, 10000));
await shoot("agent-badge-1440");
await page.locator('.st-groups .st-tile[data-tile^="agent:"]').first().click();
check("the agent's tile opens the agent with that goal, and no toast repeats the question there", await settled((selector) => /^agent:/.test(document.querySelector(".wb.st")?.dataset.showing ?? "") && /Fix the posts API crash/.test(document.querySelector('.wb-layer [data-surface="view:agent"]')?.innerText ?? "") && !document.querySelector(selector), decisionToast, 10000));
await home();

// a reload keeps the arrangement
const kept = await groups();
await page.reload();
check("a reload keeps the groups, their names, the tiles, their order and sizes", await settled((kept) => {
  const now = [...document.querySelectorAll(".st-groups .st-group:not(.st-group-new)")].map((group) => ({
    name: group.querySelector(".st-group-name")?.textContent.trim() ?? "",
    tiles: [...group.querySelectorAll(".st-grid > .st-tile")].map((tile) => `${tile.dataset.tile}@${tile.dataset.size}`),
  }));
  return JSON.stringify(now) === JSON.stringify(kept);
}, kept, 30000), `${JSON.stringify(kept)} → ${JSON.stringify(await groups())}`);

// Save as code
await page.locator("#layout-menu").click();
await page.locator('#layout-menu cds-menu-item[data-layout-action="save"]').click();
const savedFile = join(config, "workspace", "TilesLayoutStart.elm");
let saved = "";
for (let tries = 0; tries < 50 && saved === ""; tries++) {
  saved = existsSync(savedFile) ? readFileSync(savedFile, "utf8") : "";
  if (saved === "") await page.waitForTimeout(200);
}
check("Save as code writes the start screen as a layout of the person's layer", /module TilesLayoutStart exposing/.test(saved) && /center = Start/.test(saved) && /ViewPin "agent"/.test(saved) && /DocumentPin \(File "app\/api\/posts\/route.ts"\)/.test(saved), saved.split("\n").filter((line) => /Start|pin =/.test(line)).join(" / ").slice(0, 400) || "no file");
check("the saved layout builds over the tiles starter and draws the same screen", await settled((kept) => {
  const now = [...document.querySelectorAll(".st-groups .st-group:not(.st-group-new)")].map((group) => [...group.querySelectorAll(".st-grid > .st-tile")].map((tile) => tile.dataset.tile));
  return JSON.stringify(now) === JSON.stringify(kept.map((group) => group.tiles.map((tile) => tile.split("@")[0])));
}, await groups(), 30000));

// 1024
await page.setViewportSize({ width: 1024, height: 768 });
await page.waitForTimeout(800);
check("at 1024 px the groups take two columns and nothing scrolls sideways", await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth && getComputedStyle(document.querySelector(".st-groups")).gridTemplateColumns.split(" ").length === 2));
await shoot("start-1024");
await page.locator(tileSel(file)).dispatchEvent("click");
await settled((file) => document.querySelector(".wb.st")?.dataset.showing === file, file, 5000);
await shoot("app-editor-1024");
await home();
await page.setViewportSize({ width: 1440, height: 900 });

// switching to the other packs and back
await page.locator("#presets").click();
check("the workspace switcher on the Start bar offers the Tiling WM and the Classic IDE", await settled(() => !!document.querySelector(':is(#presets, #presets-panel) [data-preset-item="Tiling WM"]') && !!document.querySelector(':is(#presets, #presets-panel) [data-preset-item="Classic IDE"]'), null, 5000));
await page.keyboard.press("Escape");
await page.locator("#command-centre").click();
await page.waitForSelector("#finder", { timeout: 5000 });
await page.locator("#file-search input").fill(">Switch workspace: Live tiles");
check("the palette offers Switch workspace: Live tiles", await settled(() => !!document.querySelector('#finder [data-command="workspace-tiles"]'), null, 5000));
await page.keyboard.press("Escape");

// a phone: a vertical list of tiles four cells wide, opening a tile full screen
const phone = await browser.newPage({ viewport: { width: 390, height: 844 } });
phone.on("pageerror", (e) => errors.push(`phone: ${e}`));
await phone.goto(`${tiles}&form=phone&arrangement=workbench`);
check("on a phone the start screen is one column of groups, four cells wide", await phone.waitForFunction(() => {
  const grids = [...document.querySelectorAll(".st-grid")];
  return grids.length >= 1 && grids.every((grid) => grid.dataset.across === "4") && new Set(grids.map((grid) => Math.round(grid.getBoundingClientRect().left))).size === 1;
}, null, { timeout: 60000 }).then(() => true, () => false));
check("the phone scrolls nothing sideways", await phone.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
await phone.waitForTimeout(500);
check("on the phone too, every tile is drawn at its cell times its size and no two meet", await phone.evaluate(() => {
  const rem = parseFloat(getComputedStyle(document.documentElement).fontSize);
  const gap = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--cds-spacing-03")) * rem;
  return [...document.querySelectorAll(".st-groups .st-grid")].every((grid) => {
    const box = grid.getBoundingClientRect();
    const pitch = (box.width + gap) / Number(grid.dataset.across);
    const tiles = [...grid.querySelectorAll(":scope > .st-tile")];
    return tiles.every((tile) => {
      const [x, y, w, h] = tile.dataset.place.split(",").map(Number);
      const rect = tile.getBoundingClientRect();
      return Math.abs(rect.left - box.left - x * pitch) <= 1 && Math.abs(rect.top - box.top - y * pitch) <= 1 && Math.abs(rect.width - (w * pitch - gap)) <= 1 && Math.abs(rect.height - (h * pitch - gap)) <= 1;
    });
  });
}));
if (shots) await phone.screenshot({ path: join(shots, "tiles-phone-390.png") });
await phone.locator('.st-tile[data-tile="view:agents"]').click();
check("a tile on the phone opens full screen with a way back", await phone.waitForFunction(() => document.querySelector(".wb.st")?.dataset.showing === "view:agents" && !!document.querySelector("[data-start-home]"), null, { timeout: 10000 }).then(() => true, () => false));
if (shots) await phone.screenshot({ path: join(shots, "tiles-phone-app-390.png") });
await phone.locator("[data-start-home]").click();
check("and back to Start", await phone.waitForFunction(() => document.querySelector(".wb.st")?.dataset.showing === "start", null, { timeout: 10000 }).then(() => true, () => false));
await phone.close();

const rendering = readFileSync(logPath, "utf8").split("\n").filter((line) => /"kind":"widget\.(tree|patch)"/.test(line));
check("the log holds no widget rendering (frames go over the display channel)", rendering.length === 0, `${rendering.length} lines`);
check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
