// The Tiled workspace pack (packs/tiled) on a taxonomy clone with the replay agents: the whole centre is tiles over
// workspaces, driven from the keyboard after the leader (⌘; / Ctrl+;) and with the mouse. The journey: the status line
// and the first workspace's tiles; a file opened from the Explorer takes the keys tile over; focus moves, swaps,
// layouts, monocle, the other axis, promote, resize and close from the leader; workspaces and sending a tile there and
// back; mouse: a title bar dropped on another tile swaps them, on an edge puts it beside, on a workspace's tag sends it;
// a gap dragged at 120 Hz with nothing to the core until one commit; the editor and the terminal keep their elements
// (undo history, pty) through every retiling; an agent's change lands on the Agents workspace and marks it; a reload
// keeps the tiling; Save as code; first render with every widget, keystroke to paint, no rendering in the log, no page
// errors.
// Usage: node workspace-tiled.mjs [build dir] [screenshots dir]. PACK_WIDGETS=all copies every demo widget.
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start } from "./harness.mjs";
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
const project = mkdtempSync(join(tmpdir(), "teaide-tiled-"));
rmdirSync(project);
execFileSync("git", ["clone", "-q", source, project]);
symlinkSync(join(modules, "node_modules"), join(project, "node_modules"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\nnode_modules\n", { flag: "a" });
mkdirSync(join(project, "widgets"));
const widgets =
  process.env.PACK_WIDGETS === "all" ? readdirSync(join(root, "demo/widgets")).filter((file) => file.endsWith(".elm")) : ["24-Search.elm", "26-SourceControl.elm", "29-Problems.elm"];
for (const file of widgets) copyFileSync(join(root, "demo/widgets", file), join(project, "widgets", file.replace(/^\d+-/, "")));
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
const logPath = join(project, ".teaide/log/events.jsonl");
const logged = (kind) => readFileSync(logPath, "utf8").split("\n").filter((line) => line.includes(`"kind":"${kind}"`));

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
const tiled = `${url}&workspace=tiled`;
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
const shoot = async (name) => shots && (await page.screenshot({ path: join(shots, `tiled-${name}.png`) }));
const mod = process.platform === "darwin" ? "Meta" : "Control";
const lead = async (...keys) => {
  for (const key of keys) {
    await page.keyboard.press(`${mod}+Semicolon`);
    await page.keyboard.press(key);
  }
};
const state = () =>
  page.evaluate(() => ({
    space: document.querySelector(".wb-tiles")?.dataset.space ?? "",
    tiling: document.querySelector(".wb-tiles")?.dataset.tiling ?? "",
    tiles: [...document.querySelectorAll(".wb-tiles .wb-tile")].map((tile) => tile.dataset.tile),
    focused: document.querySelector(".wb-tile-focused")?.dataset.tile ?? "",
  }));

const tileSel = (key) => `.wb-tiles .wb-tile[data-tile="${key}"]`;
const surfaceOf = (key) => `.wb-layer > [data-surface="${key}"]`;
const file = "tab:app/api/posts/route.ts";
const placedOver = (key) =>
  page.evaluate(
    ({ tile, surface }) => {
      const slot = document.querySelector(`${tile} x-slot`)?.getBoundingClientRect();
      const placed = document.querySelector(surface);
      const box = placed?.getBoundingClientRect();
      return !!slot && !!box && placed.dataset.placed === "here" && Math.abs(slot.left - box.left) <= 1 && Math.abs(slot.top - box.top) <= 1 && Math.abs(slot.width - box.width) <= 1 && Math.abs(slot.height - box.height) <= 1;
    },
    { tile: tileSel(key), surface: surfaceOf(key) },
  );
const commitsSince = (from) => sent.slice(from).filter((frame) => frame.payload.includes('"kind":"layout.commit"'));

await page.goto(tiled);
check(
  "the tiled pack draws only its status line and its tiles: no header, no rail, no docks",
  await settled(() => document.querySelector(".wb-tiles .wb-tile") && document.querySelector(".wb-status [data-status='spaces']") && !document.querySelector(".wb-rail") && !document.querySelector(".wb > cds-header") && !document.querySelector(".wb-stack"), null, 120000),
);
check("workspace 1 opens with the keys, the Explorer and a terminal, laid out master and stack", await settled(() => {
  const tiles = [...document.querySelectorAll(".wb-tiles .wb-tile")].map((tile) => tile.dataset.tile).join(",");
  return tiles === "view:hints,view:explorer,view:terminal" && document.querySelector(".wb-tiles")?.dataset.tiling === "Master" && document.querySelector(".wb-tiles")?.dataset.space === "1";
}, null, 30000), JSON.stringify(await state()));
check("the status line names the workspaces, the layout and the focused tile", await settled(() => /1\s*Code/.test(document.querySelector('[data-status="spaces"]')?.innerText ?? "") && /2\s*Agents/.test(document.querySelector('[data-status="spaces"]')?.innerText ?? "") && document.querySelector('[data-status="tiling"]')?.getAttribute("label") === "Master" && /Keys/.test(document.querySelector('[data-status="focused"]')?.textContent ?? ""), null, 10000));
check("the keys tile lists the leader's keys", await settled(() => /Focus the tile/.test(document.querySelector('.wb-layer [data-surface="view:hints"]')?.innerText ?? "") && /Show workspace 1–9/.test(document.querySelector('.wb-layer [data-surface="view:hints"]')?.innerText ?? ""), null, 10000));
check("the Explorer's tree shows in its tile", await settled(() => !!document.querySelector('.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch="app"]'), null, 60000));
check("the focused tile has the interactive edge", await page.evaluate(() => getComputedStyle(document.querySelector(".wb-tile-focused .wb-tile-edge")).boxShadow.includes("inset")));
await shoot("start-1440");

// first render with the core settled
let live = "";
for (let quiet = 0, tries = 0; quiet < 6 && tries < 240; tries++) {
  const now = await page.evaluate(() => document.querySelectorAll(".wb-layer > *").length + "/" + (document.querySelector('[data-status="branch"]')?.textContent ?? ""));
  quiet = now === live ? quiet + 1 : 0;
  live = now;
  await page.waitForTimeout(500);
}
const loaded = Date.now();
await page.reload();
await settled(() => document.querySelector(".wb-tiles .wb-tile") && document.querySelector(".wb-status-item"), null, 30000);
const chromeDrawn = Date.now() - loaded;
await settled(() => document.querySelector('.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch="app"]'), null, 30000);
const explorerDrawn = Date.now() - loaded;
budget("first render: navigation to the tiles drawn", chromeDrawn, 1000);
budget("first render: navigation to the Explorer's tree in its tile", explorerDrawn, 1000);

// a file opened from the Explorer takes the keys tile over: the editor tile is where the keys were
const pick = (branch) => page.locator(`.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch="${branch}"]`).first().click({ position: { x: 80, y: 12 } });
for (const branch of ["app", "app/api", "app/api/posts"]) {
  await pick(branch);
  await settled((branch) => !!document.querySelector(`.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch="${branch}"] cds-tree-node`), branch, 5000);
}
await pick("app/api/posts/route.ts");
check("a file opened from the Explorer takes the keys tile over, in its place", await settled((file) => [...document.querySelectorAll(".wb-tiles .wb-tile")].map((tile) => tile.dataset.tile).join(",") === `${file},view:explorer,view:terminal`, file, 15000), JSON.stringify(await state()));
check("its editor is the real editor, placed over the tile's slot", await settled((surface) => !!document.querySelector(`${surface} x-editor .cm-content`), surfaceOf(file), 15000) && (await placedOver(file)));
check("the file's tile is focused and named in the status line", await settled(() => /route\.ts/.test(document.querySelector('[data-status="focused"]')?.textContent ?? "") && document.querySelector(".wb-tile-focused")?.dataset.tile === "tab:app/api/posts/route.ts", null, 5000));
await pick("app/api/posts/[postId]");
await settled(() => !!document.querySelector('.wb-layer [data-surface="view:explorer"] cds-tree-node[data-branch="app/api/posts/[postId]"] cds-tree-node'), null, 5000);
await pick("app/api/posts/[postId]/route.ts");
check(
  "another file from the Explorer opens in the workspace's editor tile, not in a new tile",
  await settled(() => [...document.querySelectorAll(".wb-tiles .wb-tile")].map((tile) => tile.dataset.tile).join(",") === "tab:app/api/posts/[postId]/route.ts,view:explorer,view:terminal", null, 15000),
  JSON.stringify(await state()),
);
const second = "tab:app/api/posts/[postId]/route.ts";
await settled((surface) => !!document.querySelector(`${surface} x-editor .cm-content`)?.cmTile, surfaceOf(second), 15000);

// keystroke to paint in a tile's editor
await page.evaluate((surface) => {
  const view = document.querySelector(`${surface} .cm-content`).cmTile.root.view;
  view.dispatch({ selection: { anchor: view.state.doc.length } });
  view.focus();
}, surfaceOf(second));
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
budget("keystroke to paint in a tile's editor, input to painted frame (p95)", percentile(wall, 0.95), 16);
const typed = await page.evaluate((surface) => document.querySelector(`${surface} .cm-content`).cmTile.root.view.state.doc.toString().includes("a comment typed"), surfaceOf(second));
check("the typed text is in the tile's editor", typed);

// the native surfaces whose identity must survive every retiling
await page.evaluate(({ editor, terminal }) => {
  window.keptEditor = document.querySelector(`${editor} x-editor`);
  window.keptTerminal = document.querySelector(`${terminal} x-terminal`);
}, { editor: surfaceOf(second), terminal: surfaceOf("view:terminal") });
const ptyBefore = ptySockets.length;
const same = () => page.evaluate(({ editor, terminal }) => !!window.keptEditor && window.keptEditor === document.querySelector(`${editor} x-editor`) && !!window.keptTerminal && window.keptTerminal === document.querySelector(`${terminal} x-terminal`), { editor: surfaceOf(second), terminal: surfaceOf("view:terminal") });

// the keyboard: focus, swap, layouts, monocle, the other axis, promote, resize, a new terminal, close
const committed = sent.length;
await lead("l");
check("⌘; L focuses the tile on the right", await settled(() => document.querySelector(".wb-tile-focused")?.dataset.tile === "view:explorer", null, 5000), JSON.stringify(await state()));
check("the keyboard's focus follows into the tile", await settled(() => !!document.activeElement?.closest?.('[data-surface="view:explorer"]') || document.activeElement?.dataset?.surface === "view:explorer", null, 5000), await page.evaluate(() => document.activeElement?.outerHTML.slice(0, 100) ?? ""));
await lead("j");
check("⌘; J focuses the tile below", await settled(() => document.querySelector(".wb-tile-focused")?.dataset.tile === "view:terminal", null, 5000));
await lead("h");
check("⌘; H comes back to the master: left then right is the same tile", await settled((second) => document.querySelector(".wb-tile-focused")?.dataset.tile === second, second, 5000));
check("moving the focus commits the tiling, one commit a key", commitsSince(committed).length >= 3, `${commitsSince(committed).length} commits`);
await lead("Shift+L");
check("⌘; ⇧L swaps the focused tile with its right neighbour; the focus stays on it", await settled((second) => [...document.querySelectorAll(".wb-tiles .wb-tile")].map((tile) => tile.dataset.tile)[1] === second && document.querySelector(".wb-tile-focused")?.dataset.tile === second, second, 5000), JSON.stringify(await state()));
check("after a swap the editor and the terminal are the same elements, over their slots", (await same()) && (await placedOver(second)) && (await placedOver("view:terminal")));
await lead("Enter");
check("⌘; Enter makes the focused tile the master", await settled((second) => [...document.querySelectorAll(".wb-tiles .wb-tile")].map((tile) => tile.dataset.tile)[0] === second, second, 5000));
const tilings = [];
for (let step = 0; step < 4; step++) {
  await lead("Space");
  await page.waitForTimeout(250);
  tilings.push(await page.evaluate(() => document.querySelector(".wb-tiles")?.dataset.tiling));
  await shoot(`layout-${tilings.at(-1).replace(/[^A-Za-z]+/g, "-").toLowerCase()}`);
}
check("⌘; Space walks the layouts: columns, rows, monocle, dwindle", tilings.join(",") === "Columns,Rows,Monocle,Dwindle", tilings.join(","));
check("every layout keeps the tiles and the editor's element", (await same()) && (await state()).tiles.length === 3);
await lead("s");
check("⌘; S turns the layout the other way (dwindle down first)", await settled(() => document.querySelector(".wb-tiles > * > x-split, .wb-tiles x-split")?.dataset.axis === "down", null, 5000), await page.evaluate(() => document.querySelector(".wb-tiles x-split")?.dataset.axis));
await lead("s");
await lead("m");
check("⌘; M shows the focused tile alone, with a switcher of the workspace's tiles", await settled((second) => document.querySelectorAll(".wb-tiles .wb-tile").length === 1 && document.querySelectorAll(".wb-tile-switcher cds-tab").length === 3 && document.querySelector(".wb-tile")?.dataset.tile === second, second, 5000));
check("in monocle the hidden tiles keep their surfaces, hidden, not destroyed", await page.evaluate(() => document.querySelector('.wb-layer > [data-surface="view:explorer"]')?.dataset.placed === "away") && (await same()));
await shoot("monocle-1440");
await lead("Tab");
check("⌘; Tab steps to the next tile in monocle", await settled(() => document.querySelector(".wb-tile")?.dataset.tile !== "tab:app/api/posts/[postId]/route.ts", null, 5000));
await lead("Shift+Tab");
await lead("m");
check("⌘; M again comes back to the layout", await settled(() => document.querySelectorAll(".wb-tiles .wb-tile").length === 3 && document.querySelector(".wb-tiles")?.dataset.tiling === "Dwindle", null, 5000));
await lead("v");
check("⌘; V lays the workspace out as master and stack", await settled(() => document.querySelector(".wb-tiles")?.dataset.tiling === "Master", null, 5000));
const masterWidth = () => page.evaluate(() => document.querySelector(".wb-tiles .wb-tile")?.getBoundingClientRect().width ?? 0);
const before = await masterWidth();
const resizing = sent.length;
await page.evaluate(() => {
  window.resizeLog = [];
  for (const name of ["leader-armed", "leader-key", "leader-done", "split-nudge", "split-resized"]) document.addEventListener(name, (event) => window.resizeLog.push(name), true);
});
await page.keyboard.press(`${mod}+Semicolon`);
await page.keyboard.press("Alt+ArrowRight");
check("⌘; ⌥→ moves the master's edge right", await settled((before) => (document.querySelector(".wb-tiles .wb-tile")?.getBoundingClientRect().width ?? 0) >= before + 30, before, 5000), `${before} → ${await masterWidth()}`);
const once = await masterWidth();
await page.waitForTimeout(800);
await page.keyboard.press(`${mod}+Semicolon`);
await page.keyboard.press("Alt+ArrowRight");
check("⌘; ⌥→ again moves it again", await settled((once) => (document.querySelector(".wb-tiles .wb-tile")?.getBoundingClientRect().width ?? 0) >= once + 30, once, 5000), `${once} → ${await masterWidth()}`);
await page.keyboard.press("Escape");
await page.waitForTimeout(500);
console.log("resize events:", await page.evaluate(() => window.resizeLog.join(",")));
const resizes = commitsSince(resizing).filter((frame) => frame.payload.includes('"resized"'));
check("each keyboard resize commits its sizes once", resizes.length === 2, `${resizes.length} commits of sizes: ${resizes.map((frame) => frame.payload.slice(150, 260)).join(" | ")}`);
await lead("t");
check("⌘; T opens a new terminal in a new tile", await settled(() => !!document.querySelector('.wb-tiles .wb-tile[data-tile="view:terminal~2"]') && !!document.querySelector('.wb-layer > [data-surface="view:terminal~2"] x-terminal'), null, 10000), JSON.stringify(await state()));
check("the new terminal starts its own shell", await settled(() => true, null, 100).then(async () => {
  for (let tries = 0; tries < 50; tries++) {
    if (ptySockets.length > ptyBefore) return true;
    await page.waitForTimeout(200);
  }
  return false;
}), `${ptyBefore} → ${ptySockets.length} pty sockets`);
await shoot("four-tiles-1440");
await lead("x");
check("⌘; X closes the focused tile", await settled(() => !document.querySelector('.wb-tiles .wb-tile[data-tile="view:terminal~2"]'), null, 5000));

// workspaces: show one, send a tile there and back
await lead("2");
check("⌘; 2 shows the Agents workspace", await settled(() => document.querySelector(".wb-tiles")?.dataset.space === "2" && !!document.querySelector('.wb-tiles .wb-tile[data-tile="view:agent"]') && !!document.querySelector(".wb-tag-current[data-space='2']"), null, 10000), JSON.stringify(await state()));
check("the other workspace's editor is kept, hidden", await page.evaluate((surface) => document.querySelector(surface)?.dataset.placed === "away", surfaceOf(second)) && (await same()));
await shoot("agents-1440");
await lead("1");
await settled(() => document.querySelector(".wb-tiles")?.dataset.space === "1", null, 5000);
const orderOn1 = (await state()).tiles.join(",");
await page.locator(`${tileSel("view:explorer")} .wb-tile-bar`).click();
await page.evaluate(() => {
  window.focusLog = [];
  document.addEventListener("surface-focus", (event) => window.focusLog.push(event.detail.surface), true);
});
const sending = sent.length;
await lead("Shift+3");
await page.waitForTimeout(500);
console.log("surface-focus after the send:", await page.evaluate(() => window.focusLog.join(",")), commitsSince(sending).map((frame) => frame.payload.slice(0, 300)).join(" | "));
check("⌘; ⇧3 sends the focused tile to workspace 3 and the person stays", await settled(() => !document.querySelector('.wb-tiles .wb-tile[data-tile="view:explorer"]') && document.querySelector(".wb-tiles")?.dataset.space === "1", null, 5000), JSON.stringify(await state()));
await lead("3");
check("on workspace 3 the Explorer is there and the editor and the terminal are the same elements, no new shell", await settled(() => !!document.querySelector('.wb-tiles .wb-tile[data-tile="view:explorer"]'), null, 5000) && (await same()) && ptySockets.length === ptyBefore + 1);
await lead("Shift+1");
await lead("1");
check("sent back, the workspace is as it was, the tile focused", await settled((order) => [...document.querySelectorAll(".wb-tiles .wb-tile")].map((tile) => tile.dataset.tile).join(",") === order && document.querySelector(".wb-tile-focused")?.dataset.tile === "view:explorer", orderOn1, 5000), `${orderOn1} → ${(await state()).tiles.join(",")}`);

// the mouse: a title bar onto another tile's middle swaps them; onto an edge puts it beside; onto a tag sends it
const centre = (selector, where = "middle") =>
  page.evaluate(
    ({ selector, where }) => {
      const box = document.querySelector(selector).getBoundingClientRect();
      return { x: box.left + box.width / 2, y: where === "bottom" ? box.bottom - box.height * 0.08 : box.top + box.height / 2 };
    },
    { selector, where },
  );
const drag = async (from, to, where) => {
  const start = await centre(from);
  const end = await centre(to, where);
  await page.mouse.move(start.x, start.y);
  await page.mouse.down();
  await page.mouse.move(start.x + 12, start.y + 12, { steps: 3 });
  await page.waitForTimeout(100);
  await page.mouse.move(end.x, end.y, { steps: 8 });
  await page.waitForTimeout(100);
  await page.mouse.up();
  await page.waitForTimeout(300);
};
const swapBefore = (await state()).tiles;
await drag(`${tileSel(swapBefore[1])} .wb-tile-bar`, tileSel(swapBefore[0]));
check("dropping a title bar on another tile's middle swaps the two", await settled((expected) => [...document.querySelectorAll(".wb-tiles .wb-tile")].map((tile) => tile.dataset.tile).join(",") === expected, [swapBefore[1], swapBefore[0], swapBefore[2]].join(","), 5000), `${swapBefore.join(",")} → ${(await state()).tiles.join(",")}`);
const besideBefore = (await state()).tiles;
await drag(`${tileSel(besideBefore[0])} .wb-tile-bar`, tileSel(besideBefore[2]), "bottom");
check("dropping it on a tile's bottom edge puts it after that tile", await settled((expected) => [...document.querySelectorAll(".wb-tiles .wb-tile")].map((tile) => tile.dataset.tile).join(",") === expected, [besideBefore[1], besideBefore[2], besideBefore[0]].join(","), 5000), `${besideBefore.join(",")} → ${(await state()).tiles.join(",")}`);
check("after the mouse moved the tiles the native elements are the same", await same());
await drag(`${tileSel("view:explorer")} .wb-tile-bar`, '.wb-tag[data-space="4"]');
check("dropping a title bar on a workspace's tag sends the tile there", await settled(() => !document.querySelector('.wb-tiles .wb-tile[data-tile="view:explorer"]'), null, 5000));
await lead("4");
await settled(() => document.querySelector(".wb-tiles")?.dataset.space === "4", null, 5000);
check("the Explorer is on workspace 4 with the Checks", await settled(() => !!document.querySelector('.wb-tiles .wb-tile[data-tile="view:explorer"]'), null, 5000), JSON.stringify(await state()));
await page.locator(`${tileSel("view:explorer")} .wb-tile-bar`).click();
await lead("Shift+1");
await lead("1");
await settled(() => !!document.querySelector('.wb-tiles .wb-tile[data-tile="view:explorer"]'), null, 5000);

// a gap dragged at frame rate: nothing reaches the core until it is let go, then one commit
const gap = await page.evaluate(() => {
  const box = document.querySelector(".wb-tiles x-split").shadowRoot.querySelector(".sash:not([hidden])").getBoundingClientRect();
  return { x: box.left + box.width / 2, y: box.top + box.height * 0.2, axis: document.querySelector(".wb-tiles x-split").dataset.axis };
});
const firstWidth = await masterWidth();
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
await page.mouse.move(gap.x, gap.y);
await page.mouse.down();
const during = sent.length;
for (let step = 1; step <= 60; step++) {
  await page.mouse.move(gap.x - step * 2, gap.y);
  await page.waitForTimeout(8);
}
const fromNative = (frame) => frame.payload.includes('"call":"editor-') || frame.socket !== "/ws";
const duringDrag = sent.slice(during).filter((frame) => !fromNative(frame));
await page.mouse.up();
await page.waitForTimeout(1500);
const dragCommits = commitsSince(during);
const intervals = await page.evaluate(() => window.dragFrames.slice(1).map((at, index) => at - window.dragFrames[index]));
const longTasks = await page.evaluate(() => window.longTasks);
console.log(`gap drag: frame interval p50 ${percentile(intervals, 0.5)?.toFixed(2)} ms, p95 ${percentile(intervals, 0.95)?.toFixed(2)} ms over ${intervals.length} frames; long tasks ${longTasks.length}`);
check("nothing reaches the core while a gap moves", duringDrag.length === 0, duringDrag.map((frame) => frame.payload.slice(0, 80)).join(" | "));
check("letting go of the gap commits once", dragCommits.length === 1, `${dragCommits.length} commits`);
console.log("gap", JSON.stringify(gap), dragCommits.map((frame) => frame.payload.slice(150, 400)).join(" | "));
check("no long task while dragging a gap", longTasks.length === 0, longTasks.map((duration) => duration.toFixed(0)).join(", "));
budget("gap drag frame interval p95 (120 Hz: 8.3 ms a frame)", percentile(intervals, 0.95), 10);
const draggedWidth = await masterWidth();
check("the dragged gap narrows the master", Math.abs(firstWidth - draggedWidth - 120) <= 4, `${firstWidth} → ${draggedWidth}`);
check("after the drag the editor is the same element, over its slot", (await same()) && (await placedOver((await state()).tiles[0])));

// a reload keeps the tiling: the workspaces, the order, the layout, the focus, the sizes; the editor's file
const kept = await state();
await page.reload();
await settled(() => document.querySelector(".wb-tiles .wb-tile"), null, 30000);
check("a reload keeps the tiling: tiles, order, layout and focus", await settled((kept) => {
  const tiles = [...document.querySelectorAll(".wb-tiles .wb-tile")].map((tile) => tile.dataset.tile).join(",");
  return tiles === kept.tiles.join(",") && document.querySelector(".wb-tiles")?.dataset.tiling === kept.tiling && document.querySelector(".wb-tile-focused")?.dataset.tile === kept.focused;
}, kept, 30000), `${JSON.stringify(kept)} → ${JSON.stringify(await state())}`);
await page.waitForTimeout(1500);
check("a reload keeps the dragged size", Math.abs((await masterWidth()) - draggedWidth) <= 2, `${draggedWidth} → ${await masterWidth()}`);
check("the file comes back in its tile's editor", await settled((surface) => !!document.querySelector(`${surface} x-editor .cm-content`), surfaceOf(second), 20000));

// agents: a goal from the Agents workspace; its question while the agent tile is out of sight is a toast; its change
// lands on the Agents workspace and marks it
await lead("2");
await settled(() => document.querySelector(".wb-tiles")?.dataset.space === "2", null, 5000);
await page.locator('.wb-layer [data-surface="view:agent"] .wb-composer-field').click();
await page.keyboard.type("Fix the posts API crash after the Prisma migration");
await page.keyboard.press("Enter");
check("the agent tile shows the goal and its agents", await settled(() => /Fix the posts API crash/.test(document.querySelector('.wb-layer [data-surface="view:agent"]')?.innerText ?? ""), null, 60000));
const answer = page.locator('.wb-layer [data-surface="view:agent"] .wb-ruling', { hasText: "Yes, both routes" });
check("the agent's question comes with its rulings in the agent tile", await answer.first().waitFor({ timeout: 60000 }).then(() => true, () => false));
const decisionToast = '#notices cds-actionable-notification.wb-decision[data-pending^="decision:"]';
check("while the agent tile shows the question, no toast repeats it", await page.evaluate((selector) => !document.querySelector(selector), decisionToast));
check("the status line counts what waits", await settled(() => /^[1-9]\d* needs? you/.test(document.querySelector('[data-status="waiting"]')?.textContent ?? "") && document.querySelector("#queue-action")?.textContent.trim() !== "0", null, 10000));
await lead("1");
check("on another workspace, the question is an actionable toast over the tiles", await settled((selector) => !!document.querySelector(selector), decisionToast, 10000));
await shoot("decision-toast-1440");
await page.locator(`${decisionToast} cds-actionable-notification-button`).first().click();
check("the toast's Review opens the queue on the question", await settled(() => /both routes/.test(document.querySelector("#queue")?.innerText ?? ""), null, 5000));
await page.locator("#queue :is(cds-button, button)", { hasText: "Yes, both routes" }).first().click();
check("answering in the queue answers the agent", await settled(() => true, null, 100).then(async () => {
  for (let tries = 0; tries < 50; tries++) {
    if (logged("decision.answered").some((line) => line.includes("Yes, both routes"))) return true;
    await page.waitForTimeout(200);
  }
  return false;
}));
await page.keyboard.press("Escape");
await settled(() => !document.querySelector("#queue"), null, 5000);
check("the agent's change lands on the Agents workspace as a review tile beside the agent", await settled(() => true, null, 100).then(async () => {
  for (let tries = 0; tries < 600; tries++) {
    const landed = logged("arrangement.committed").some((line) =>
      (JSON.parse(line).payload.changes ?? []).some((change) => change.tag === "tiled" && change.spaces.some((space) => space.space === 2 && space.tiles.some((tile) => tile.startsWith("tab:doc:review:")))),
    );
    if (landed) return true;
    await page.waitForTimeout(200);
  }
  return false;
}));
// a document of a kind another workspace takes lands there without moving the person, and marks its tag
await page.locator("#command-centre").click();
await page.waitForSelector("#finder", { timeout: 5000 });
await page.locator("#file-search input").fill(">Open the agents board");
await page.locator('#finder [data-command="desktop:tile-board"]').click();
check("the agents board opened from workspace 1 lands on the Screens workspace (it takes the shell's places) and marks its tag; the person stays", await settled(() => !!document.querySelector('.wb-tag[data-space="3"] .wb-tag-urgent') && document.querySelector(".wb-tiles")?.dataset.space === "1", null, 15000), `${await page.locator('[data-status="spaces"]').innerText()} / ${JSON.stringify(await state())}`);
await shoot("urgent-1440");
await lead("3");
check("on the Screens workspace the board is a tile and the mark is gone", await settled(() => !!document.querySelector('.wb-tiles .wb-tile[data-tile="tab:doc:board"]') && !document.querySelector(".wb-tag-urgent"), null, 10000), JSON.stringify(await state()));
await lead("2");
check("on the Agents workspace the review is a tile beside the agent", await settled(() => [...document.querySelectorAll(".wb-tiles .wb-tile")].some((tile) => /^tab:doc:review:/.test(tile.dataset.tile)), null, 10000), JSON.stringify(await state()));
const reviewKey = (await state()).tiles.find((key) => key.startsWith("tab:doc:review:"));
check("the review tile lists its files with their diffs", await settled((surface) => !!document.querySelector(`${surface} .wb-review-file x-diff .cm-content`), surfaceOf(reviewKey), 15000));
await shoot("review-1440");
await page.locator(`${surfaceOf(reviewKey)} .wb-review-bar .wb-ruling`, { hasText: "Accept" }).click();
let accepted = false;
for (let tries = 0; tries < 50 && !accepted; tries++) {
  accepted = logged("diff.accepted").length > 0;
  if (!accepted) await page.waitForTimeout(200);
}
check("Accept in the review tile accepts the diff", accepted);
await page.setViewportSize({ width: 1024, height: 768 });
await page.waitForTimeout(800);
await shoot("agents-1024");
await lead("1");
await page.waitForTimeout(500);
await shoot("code-1024");
await page.setViewportSize({ width: 1440, height: 900 });

// the palette: the leader's commands with their keys; Save as code; Reset
await page.locator("#command-centre").click();
await page.waitForSelector("#finder", { timeout: 5000 });
await page.locator("#file-search input").fill(">Focus the tile left");
check("the palette offers the tiled commands with the leader's keys", await settled(() => /⌘\s*;\s*H/.test(document.querySelector('#finder [data-command="desktop:tile-focus-left"]')?.innerText ?? ""), null, 5000), await page.evaluate(() => document.querySelector('#finder [data-command="desktop:tile-focus-left"]')?.innerText ?? "none"));
await page.keyboard.press("Escape");
const savedBefore = (await state()).tiles;
await page.locator('[data-status="tiling"]').click();
await page.locator('[data-status="tiling"] cds-menu-item[label="Save Tiles as code"]').click();
const savedFile = join(config, "workspace", "TiledLayoutTiles.elm");
let saved = "";
for (let tries = 0; tries < 50 && saved === ""; tries++) {
  saved = existsSync(savedFile) ? readFileSync(savedFile, "utf8") : "";
  if (saved === "") await page.waitForTimeout(200);
}
check("Save as code writes the tiling as a layout of the person's layer", /module TiledLayoutTiles exposing/.test(saved) && /center = Tiles/.test(saved) && /ViewTile "explorer"/.test(saved), saved.split("\n").filter((line) => /Tiles|name = "Code"/.test(line)).join(" / ").slice(0, 300) || "no file");
check("the core builds the saved layout over the tiled starter only", await settled(() => true, null, 100).then(async () => {
  for (let tries = 0; tries < 150; tries++) {
    const built = logged("workspace.built");
    if (built.some((line) => line.includes("TiledLayoutTiles") && line.includes("Tiled.elm")) && !built.some((line) => line.includes("TiledLayoutTiles") && line.includes("ClassicIde.elm"))) return true;
    await page.waitForTimeout(200);
  }
  return false;
}));
await page.locator('[data-status="tiling"]').click();
await page.locator('[data-status="tiling"] cds-menu-item[label="Reset Tiles"]').click();
check("after Reset the saved code's tiling shows: the same tiles of workspace 1", await settled((expected) => [...document.querySelectorAll(".wb-tiles .wb-tile")].map((tile) => tile.dataset.tile).filter((key) => key.startsWith("view:")).join(",") === expected, savedBefore.filter((key) => key.startsWith("view:")).join(","), 30000), `${savedBefore.join(",")} → ${(await state()).tiles.join(",")}`);

// switching workspaces: the layout menu offers the Classic IDE pack and back
await page.locator('[data-status="tiling"]').click();
await page.locator('[data-status="tiling"] cds-menu-item[label="Workspace: Classic IDE"]').click();
check("the layout menu switches to the Classic IDE pack", await settled(() => !!document.querySelector(".wb-rail") && !document.querySelector(".wb-tiles"), null, 30000));
await page.locator("#command-centre").click();
await page.waitForSelector("#finder", { timeout: 5000 });
await page.locator("#file-search input").fill(">Switch workspace: Tiled pack");
await page.locator('#finder [data-command="workspace-tiled"]').click();
check("the palette switches back to the Tiled pack, its tiling kept", await settled(() => !!document.querySelector(".wb-tiles .wb-tile") && !document.querySelector(".wb-rail"), null, 30000));

// a phone: one tile at a time with a switcher
const phone = await browser.newPage({ viewport: { width: 390, height: 844 } });
phone.on("pageerror", (e) => errors.push(`phone: ${e}`));
await phone.goto(`${tiled}&form=phone&arrangement=workbench`);
check("on a phone asked for the workbench, the tiled pack shows one tile at a time with a switcher", await phone.waitForFunction(() => document.querySelectorAll(".wb-tiles .wb-tile").length === 1 && document.querySelectorAll(".wb-tile-switcher cds-tab").length >= 2, null, { timeout: 60000 }).then(() => true, () => false));
check("the phone scrolls nothing sideways", await phone.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
if (shots) await phone.screenshot({ path: join(shots, "tiled-phone-390.png") });
await phone.close();

const rendering = readFileSync(logPath, "utf8").split("\n").filter((line) => /"kind":"widget\.(tree|patch)"/.test(line));
check("the log holds no widget rendering (frames go over the display channel)", rendering.length === 0, `${rendering.length} lines`);
check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
