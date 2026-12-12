// The Classic IDE workspace pack (packs/classic-ide) on a taxonomy clone with the replay agents: the pack draws the
// workbench (rail, docks, editor area, status bar) from its desktop; rail switching, the Explorer opening a file in the
// real editor, ⌘-hover inside the pack, a sash dragged at frame rate with no message to the core until it is let go,
// then kept across a reload, a tab moved and kept, the agent pane's question answered, the review tab's Accept, live
// status items, the named layouts, keystroke to paint and the first render; then the content half of the parity list:
// xs rows, Carbon's syntax tokens, widgets that fit the dock, the shell's places, the dropped palette, the status bar's
// messages and the Explorer's file operations.
// Usage: node workspace-pack.mjs [build dir] [screenshots dir]. PACK_WIDGETS=all copies every demo widget (Step 1's
// load) instead of the few the pack's views use.
import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, widgetSource } from "./harness.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, existsSync, readFileSync, readdirSync, writeFileSync, rmdirSync, symlinkSync } from "node:fs";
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
const project = mkdtempSync(join(tmpdir(), "teaide-pack-"));
rmdirSync(project);
execFileSync("git", ["clone", "-q", source, project]);
symlinkSync(join(modules, "node_modules"), join(project, "node_modules"));
writeFileSync(join(project, ".git/info/exclude"), ".teaide/\nwidgets/\nnode_modules\n", { flag: "a" });
mkdirSync(join(project, "widgets"));
const widgets =
  process.env.PACK_WIDGETS === "all" ? readdirSync(join(root, "demo/widgets")).filter((file) => file.endsWith(".elm")) : ["24-Search.elm", "26-SourceControl.elm", "29-Problems.elm"];
for (const file of widgets) writeFileSync(join(project, "widgets", file.replace(/^\d+-/, "")), widgetSource(root, file));
mkdirSync(join(project, ".teaide"));
writeFileSync(join(project, ".teaide/model.json"), JSON.stringify({ provider: "replay", script: join(root, "demo/agents/taxonomy.json") }));
writeFileSync(join(project, ".teaide/agents.json"), JSON.stringify({ edits: "ask_before_changes" }));
const logged = (kind) => readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter((line) => line.includes(`"kind":"${kind}"`));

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
const packed = `${url}&workspace=classic-ide&layout=Code`;
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
const errors = [];
const foreign = [];
const sent = [];
page.on("pageerror", (e) => errors.push(`${e}\n${e.stack ?? ""}`));
page.on("request", (r) => !r.url().startsWith(new URL(url).origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
const ptySockets = [];
page.on("websocket", (socket) => new URL(socket.url()).pathname.startsWith("/pty") && ptySockets.push(socket.url()));
page.on("websocket", (socket) => socket.on("framesent", (frame) => sent.push({ at: Date.now(), socket: new URL(socket.url()).pathname, payload: String(frame.payload) })));
const cdp = await page.context().newCDPSession(page);
const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const shoot = async (name) => shots && (await page.screenshot({ path: join(shots, `pack-${name}.png`) }));

await page.goto(packed);
check("the pack draws the workbench", await settled(() => document.querySelector("#rail") && document.querySelector(".wb-status"), null, 120000));
check("the rail lists the pack's views", (await page.locator("#rail cds-side-nav-link[data-view]").count()) === 10, String(await page.locator("#rail cds-side-nav-link[data-view]").count()));
check("the status bar shows the branch from git", await settled(() => /main|master/.test(document.querySelector('[data-status="branch"]')?.textContent ?? ""), null, 120000));
check("the Explorer view shows the project tree", await settled(() => !!document.querySelector('.wb-view[data-view="explorer"]:not([hidden]) cds-tree-node[data-branch="app"]'), null, 60000));

// first render, warm: the core has built the pack and every widget
let live = "";
for (let quiet = 0, tries = 0; quiet < 10 && tries < 240; tries++) {
  const now = await page.evaluate(() => document.querySelector('[data-status="widgets"]')?.textContent ?? "");
  quiet = now === live ? quiet + 1 : 0;
  live = now;
  await page.waitForTimeout(500);
}
console.log(`widgets before the reload: ${live}`);
const loaded = Date.now();
await page.reload();
await settled(() => document.querySelector("#rail") && document.querySelector(".wb-status-item"), null, 30000);
const chromeDrawn = Date.now() - loaded;
await settled(() => document.querySelector('cds-tree-node[data-branch="app"]'), null, 30000);
const explorerDrawn = Date.now() - loaded;
budget("first render: navigation to the pack's chrome drawn", chromeDrawn, 1000);
budget("first render: navigation to the Explorer's tree drawn", explorerDrawn, 1000);

// rail switching
const leftWidth = () => page.evaluate(() => document.querySelector('[data-region="left"]')?.getBoundingClientRect().width ?? 0);
await page.locator('#rail cds-side-nav-link[data-view="search"]').click();
check("a rail item shows its view in the left dock", await settled(() => !!document.querySelector('.wb-view[data-view="search"]:not([hidden])') && !!document.querySelector('#rail cds-side-nav-link[active][data-view="search"]'), null, 5000));
await page.locator('#rail cds-side-nav-link[data-view="search"]').click();
check("the current rail item again folds the dock away", await settled(() => (document.querySelector('[data-region="left"]')?.getBoundingClientRect().width ?? 0) === 0, null, 5000), String(await leftWidth()));
await page.locator('#rail cds-side-nav-link[data-view="explorer"]').click();
check("another rail item brings the dock back with its view", await settled(() => (document.querySelector('[data-region="left"]')?.getBoundingClientRect().width ?? 0) > 100 && !!document.querySelector('.wb-view[data-view="explorer"]:not([hidden])'), null, 5000));
await page.mouse.move(page.viewportSize().width / 2, page.viewportSize().height / 2);

// the Explorer opens a file in the real editor
const pick = async (branch) => {
  await page.locator(`.wb-view[data-view="explorer"] cds-tree-node[data-branch="${branch}"]`).first().click({ position: { x: 80, y: 12 } });
};
for (const branch of ["app", "app/api", "app/api/posts"]) {
  await pick(branch);
  await settled((branch) => !!document.querySelector(`cds-tree-node[data-branch="${branch}"] cds-tree-node`), branch, 5000);
}
await pick("app/api/posts/route.ts");
check("the Explorer opens a file as a tab of the editor area", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "app/api/posts/route.ts" && !!document.querySelector('.wb-layer .code-editor[data-path="app/api/posts/route.ts"]:not([hidden]) .cm-content'), null, 15000));
check("the breadcrumb sits under the tabs", await page.locator(".wb-editors .code-crumbs").first().isVisible());
check("the status bar reads the editor's language", await settled(() => document.querySelector('[data-status="language"]')?.textContent === "TypeScript", null, 5000));

// ⌘/Ctrl-hover inside the pack
for (const branch of ["components", "components/ui"]) {
  await pick(branch);
  await settled((branch) => !!document.querySelector(`cds-tree-node[data-branch="${branch}"] cds-tree-node`), branch, 5000);
}
await pick("components/ui/button.tsx");
await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "components/ui/button.tsx", null, 15000);
const text = readFileSync(join(project, "components/ui/button.tsx"), "utf8").split("\n");
const usage = text.findIndex((line) => line.includes("className={cn(")) + 1;
const column = text[usage - 1].indexOf("cn(") + 2;
const active = '.wb-layer .code-editor:not([hidden])';
await settled((selector) => !!document.querySelector(`${selector} .cm-content`)?.cmTile, active, 15000);
const coords = await page.evaluate(
  ({ selector, line, column }) => {
    const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
    const at = view.state.doc.line(line).from + column - 1;
    view.dispatch({ selection: { anchor: at }, scrollIntoView: true });
    const box = view.coordsAtPos(at);
    return { x: box.left + 2, y: (box.top + box.bottom) / 2 };
  },
  { selector: active, line: usage, column },
);
await page.waitForTimeout(500);
const mod = process.platform === "darwin" ? "Meta" : "Control";
await page.mouse.move(coords.x, coords.y);
await page.keyboard.down(mod);
check(`${mod}+hover underlines cn as a link inside the pack`, await settled(() => document.querySelector(".cm-teaide-link")?.textContent === "cn", null, 30000), await page.evaluate(() => document.querySelector(".cm-teaide-link")?.textContent ?? "none"));
await page.keyboard.up(mod);

// keystroke to paint in the editor inside the pack
await page.evaluate((selector) => {
  const view = document.querySelector(`${selector} .cm-content`).cmTile.root.view;
  view.dispatch({ selection: { anchor: view.state.doc.length } });
  view.focus();
}, active);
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
console.log(`keystrokes traced: ${latencies.length}, main-thread work p95 ${percentile(busy, 0.95)?.toFixed(2)} ms, max ${Math.max(...busy).toFixed(2)} ms; input to paint p50 ${percentile(wall, 0.5)?.toFixed(2)} ms, p95 ${percentile(wall, 0.95)?.toFixed(2)} ms`);
check("every keystroke was traced to a paint", latencies.length >= 50, String(latencies.length));
budget("keystroke to paint in the pack's editor, input to painted frame (p95)", percentile(wall, 0.95), 16);
await page.keyboard.press(`${mod}+z`);

// a tab moved to the front of its group, kept across a reload
const order = () => page.evaluate(() => [...document.querySelectorAll("#code-tabs cds-tab")].map((tab) => tab.getAttribute("value")));
await page.locator('#code-tabs cds-tab[value="components/ui/button.tsx"]').dragTo(page.locator('#code-tabs cds-tab[value="app/api/posts/route.ts"]'));
check("dragging a tab onto another moves it before that tab", await settled(() => [...document.querySelectorAll("#code-tabs cds-tab")].map((tab) => tab.getAttribute("value")).join(",") === "components/ui/button.tsx,app/api/posts/route.ts", null, 5000), (await order()).join(","));

// a sash (the left dock's Carbon resizer handle) dragged at frame rate: no message to the core until it is let go, then one commit
const sash = await page.evaluate(() => {
  const box = document.querySelector('cds-resizer-handle[role="separator"][aria-label="Resize the left dock"]').getBoundingClientRect();
  return { x: box.left + box.width / 2, y: box.top + box.height / 2 };
});
const widthBefore = await leftWidth();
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
await page.mouse.move(sash.x, sash.y);
await page.mouse.down();
const during = sent.length;
for (let step = 1; step <= 60; step++) {
  await page.mouse.move(sash.x + step * 2, sash.y);
  await page.waitForTimeout(8);
}
const fromEditor = (frame) => frame.payload.includes('"call":"editor-');
const duringDrag = sent.slice(during).filter((frame) => frame.socket === "/ws" && !fromEditor(frame));
await page.mouse.up();
await page.waitForTimeout(1500);
const commits = sent.slice(during).filter((frame) => frame.payload.includes('"kind":"layout.commit"'));
const intervals = await page.evaluate(() => window.dragFrames.slice(1).map((at, index) => at - window.dragFrames[index]));
const longTasks = await page.evaluate(() => window.longTasks);
console.log(`drag: frame interval p50 ${percentile(intervals, 0.5)?.toFixed(2)} ms, p95 ${percentile(intervals, 0.95)?.toFixed(2)} ms over ${intervals.length} frames; long tasks ${longTasks.length}`);
check(
  "nothing reaches the core's program path while the sash moves (only the editor's own language calls and the terminal's size, on their sockets)",
  duringDrag.length === 0,
  duringDrag.map((frame) => frame.payload.slice(0, 80)).join(" | "),
);
console.log(
  `native surfaces' own traffic during the drag: ${sent.slice(during).filter(fromEditor).length} editor language calls, ${sent.slice(during).filter((frame) => frame.socket !== "/ws").length} frames on ${[...new Set(sent.slice(during).filter((frame) => frame.socket !== "/ws").map((frame) => frame.socket.replace(/\/[^/]+$/, "/…")))].join(", ") || "no other socket"}`,
);
check("letting go of the sash commits once", commits.length === 1, `${commits.length} commits`);
check("no long task while dragging", longTasks.length === 0, longTasks.map((duration) => duration.toFixed(0)).join(", "));
budget("drag frame interval p95 (120 Hz: 8.3 ms a frame)", percentile(intervals, 0.95), 10);
const widthAfter = await leftWidth();
check("the dragged sash widens the left dock", Math.abs(widthAfter - widthBefore - 120) <= 4, `${widthBefore} → ${widthAfter}`);
const keyed = sent.length;
await page.locator('cds-resizer-handle[aria-label="Resize the left dock"]').focus();
await page.keyboard.press("ArrowLeft");
await settled((width) => Math.abs((document.querySelector('[data-region="left"]')?.getBoundingClientRect().width ?? 0) - (width - 5)) <= 1, widthAfter, 5000);
await page.keyboard.press("ArrowLeft");
await settled((width) => Math.abs((document.querySelector('[data-region="left"]')?.getBoundingClientRect().width ?? 0) - (width - 10)) <= 1, widthAfter, 5000);
const widthKeyed = await leftWidth();
check("the arrow keys on the focused separator narrow the left dock, one commit a key", Math.abs(widthKeyed - (widthAfter - 10)) <= 1 && sent.slice(keyed).filter((frame) => frame.payload.includes('"kind":"layout.commit"')).length === 2, `${widthAfter} → ${widthKeyed}`);
await page.keyboard.press("Shift+ArrowRight");
await settled((width) => Math.abs((document.querySelector('[data-region="left"]')?.getBoundingClientRect().width ?? 0) - width) <= 1, widthKeyed + 25, 5000);
check("Shift and an arrow key take a large step", Math.abs((await leftWidth()) - (widthKeyed + 25)) <= 1, String(await leftWidth()));
const widthFinal = await leftWidth();
await page.reload();
await settled(() => document.querySelector("#rail") && document.querySelector('cds-tree-node[data-branch="app"]'), null, 30000);
await page.waitForTimeout(1500);
const widthReloaded = await leftWidth();
check("the dock keeps the dragged and keyed size across a reload", Math.abs(widthReloaded - widthFinal) <= 2, `${widthFinal} → ${widthReloaded}`);
check("the open tabs and their order come back after a reload", await settled(() => [...document.querySelectorAll("#code-tabs cds-tab")].map((tab) => tab.getAttribute("value")).join(",") === "components/ui/button.tsx,app/api/posts/route.ts", null, 15000), (await order()).join(","));

// the agent pane: a goal from its composer, the question answered with a decision only the person makes
check("the status bar shows no waiting count while nothing waits", await settled(() => !document.querySelector('[data-status="waiting"]') && /Agents/.test(document.querySelector('[data-status="running"]')?.textContent ?? ""), null, 5000), (await page.locator(".wb-status").innerText()).replace(/\s+/g, " "));
await page.locator(".wb-composer-field").click();
await page.keyboard.type("Fix the posts API crash after the Prisma migration");
await page.keyboard.press("Enter");
check("the agent pane shows the goal and its agents", await settled(() => /Fix the posts API crash/.test(document.querySelector('.wb-view[data-view="agent"]')?.innerText ?? "") && document.querySelectorAll('.wb-view[data-view="agent"] .w-row').length >= 3, null, 60000));
const answer = page.locator('.wb-view[data-view="agent"] .wb-ruling', { hasText: "Yes, both routes" });
check("the agent's question comes with its options as the person's rulings", await answer.first().waitFor({ timeout: 60000 }).then(() => true, () => false));
check("the status bar counts what waits, live", await settled(() => /^[1-9]\d* needs? you/.test(document.querySelector('[data-status="waiting"]')?.textContent ?? ""), null, 10000), await page.locator('[data-status="waiting"]').innerText());
check("the token count in the status bar moves", await settled(() => !/^0 tokens/.test(document.querySelector('[data-status="tokens"]')?.textContent ?? "0 tokens"), null, 10000), await page.locator('[data-status="tokens"]').innerText());
// a decision that cannot wait: while the agent pane shows it, nothing repeats it; out of sight, an actionable toast in the
// one toast host, at the top right under the header (C-P-NOTIF-4)
const decisionToast = '#notices cds-actionable-notification[data-toast^="decision:"]';
await page.waitForTimeout(1000);
check("while the agent pane shows the question, no toast repeats it", await page.evaluate((selector) => !document.querySelector(selector), decisionToast));
await page.locator('[data-region="right"] [data-dock-close]').first().click();
check("with the agent pane out of sight, a question that blocks an agent is an actionable toast", await settled((selector) => !!document.querySelector(selector), decisionToast, 10000));
const toastPlace = await page.evaluate((selector) => {
  const box = (element) => element?.getBoundingClientRect().toJSON();
  return { toast: box(document.querySelector(selector)), stack: box(document.querySelector("#notices > *")), header: box(document.querySelector(".wb-header, cds-header")), width: innerWidth, toasts: document.querySelectorAll('#notices :is([data-toast^="decision:"], [data-toast^="consent:"], [data-toast^="access:"])').length };
}, decisionToast);
check(
  "the decision toast sits in the toast stack at the top right, 16 px in, the stack under the header",
  !!toastPlace.toast && !!toastPlace.stack && Math.abs(toastPlace.width - 16 - toastPlace.toast.right) <= 1 && (!toastPlace.header || toastPlace.stack.top >= toastPlace.header.bottom + 15) && toastPlace.stack.top <= 48 + 16 + 1,
  JSON.stringify(toastPlace),
);
check("at most two decision toasts show", toastPlace.toasts <= 2, String(toastPlace.toasts));
check("a decision toast does not take the focus from what the person is doing", await page.evaluate(() => !document.querySelector("#notices")?.contains(document.activeElement)), await page.evaluate(() => document.activeElement?.outerHTML.slice(0, 120) ?? ""));
await shoot("code-question-1440");
check("the toast names the agent that asks, and offers its chat", await page.evaluate((selector) => / asks you$/.test(document.querySelector(selector)?.querySelector("[slot=title]")?.textContent.trim() ?? "") && /^An agent/.test(document.querySelector(selector)?.querySelector("[slot=title]")?.textContent.trim() ?? "") === false && document.querySelector(`${selector} cds-actionable-notification-button`)?.textContent === "Open chat", decisionToast), await page.evaluate((selector) => document.querySelector(selector)?.querySelector("[slot=title]")?.textContent.trim() ?? "", decisionToast));
await page.locator(`${decisionToast} cds-actionable-notification-button`).first().click();
check("Open chat shows the agents' chat with the question inline, and the toast goes", await settled((selector) => !!document.querySelector('.wb-view[data-view="agent"]')?.checkVisibility() && /Yes, both routes/.test(document.querySelector('.wb-view[data-view="agent"]')?.innerText ?? "") && !document.querySelector(selector), decisionToast, 5000));
await page.locator('[data-region="right"] [data-dock-close]').first().click();
await settled((selector) => !!document.querySelector(selector), decisionToast, 10000);
await page.locator(`${decisionToast} .cds--actionable-notification__close-button`).first().click();
check(
  "Not now puts the toast away while the question still waits",
  await settled((selector) => !document.querySelector(selector), decisionToast, 5000) && /^[1-9]\d* needs? you/.test((await page.locator('[data-status="waiting"]').textContent()) ?? ""),
);
await page.locator('[data-status="running"]').click();
await answer.first().waitFor({ timeout: 10000 });
await answer.first().click();
check("answering in the agent pane answers the agent", await settled(() => true, null, 100).then(async () => {
  for (let tries = 0; tries < 50; tries++) {
    if (logged("decision.answered").some((line) => line.includes("Yes, both routes"))) return true;
    await page.waitForTimeout(200);
  }
  return false;
}));

// the review as a tab, accepted from its bar
const review = page.locator('.wb-view[data-view="agent"] cds-button[kind="ghost"][size="sm"]', { hasText: "Review the change" });
check("a staged change offers its review", await review.first().waitFor({ timeout: 90000 }).then(() => true, () => false));
await review.first().click();
check("the review opens as a tab of the editor area", await settled(() => !!document.querySelector(".wb-layer .wb-document:not([hidden]) .wb-review") && /^doc:review:/.test(document.querySelector("#code-tabs")?.getAttribute("value") ?? ""), null, 10000));
check("the review lists its files with their diffs", await settled(() => document.querySelectorAll(".wb-review-file").length >= 1 && !!document.querySelector(".wb-review-file x-diff .cm-content"), null, 10000));
check("the review says where its changes stand", await settled(() => /Change \d+ of \d+/.test(document.querySelector('[data-review="position"]')?.textContent ?? ""), null, 10000), await page.locator('[data-review="position"]').innerText());
await page.locator(".wb-review-file .wb-review-viewed").first().click();
check("Viewed folds a file away", await settled(() => !document.querySelector(".wb-review-file x-diff"), null, 5000) || (await page.locator(".wb-review-file").count()) > 1);
await shoot("review-tab-1440");
await page.locator(".wb-review-bar .wb-ruling", { hasText: "Accept" }).click();
let accepted = false;
for (let tries = 0; tries < 50 && !accepted; tries++) {
  accepted = logged("diff.accepted").length > 0;
  if (!accepted) await page.waitForTimeout(200);
}
check("Accept in the review's bar accepts the diff", accepted);
check("an accepted review offers no Accept any more", await settled(() => !document.querySelector(".wb-review-bar .wb-ruling"), null, 10000));

// the agent picked in the agent pane is each person's own: a guest and the owner pick apart
// The agents' rows, not the chats' in the rail beside them
const pickedIn = (target) => target.evaluate(() => document.querySelector('.wb-view[data-view="agent"] .w-row-picked:not(.w-chat) .w-row-title')?.textContent ?? "");
const agentRows = '.wb-view[data-view="agent"] .w-row[role="button"]:not(.w-chat)';
await page.locator("#invite-action").click();
await page.mouse.move(page.viewportSize().width / 2, page.viewportSize().height / 2);
await page.locator("#people .invite").click();
await page.locator(".invite-name input").fill("Ada");
await page.locator(".invite-create").click();
const invite = await page.waitForFunction(() => document.querySelector(".invite-link")?.textContent.trim(), null, { timeout: 10000 }).then((handle) => handle.jsonValue(), () => "");
await page.locator(".invite-modal cds-modal-close-button").click().catch(() => null);
const guestContext = await browser.newContext({ viewport: { width: 1440, height: 900 } });
const guest = await guestContext.newPage();
guest.on("pageerror", (e) => errors.push(`guest: ${e}`));
await guest.goto(`${invite}&workspace=classic-ide&layout=Code`);
await guest.waitForFunction((rows) => document.querySelectorAll(rows).length >= 3, agentRows, { timeout: 60000 }).catch(() => null);
const guestDefault = await pickedIn(guest);
const rowTitles = await page.locator(agentRows).locator(".w-row-title").allTextContents();
const another = rowTitles.find((title) => title !== guestDefault) ?? "";
await page.locator(agentRows, { hasText: another }).first().click();
check("the owner picks another agent in the agent pane", await settled((title) => document.querySelector('.wb-view[data-view="agent"] .w-row-picked:not(.w-chat) .w-row-title')?.textContent === title, another, 5000), `${await pickedIn(page)} (wanted ${another})`);
await guest.waitForTimeout(1500);
check("the guest's agent pane keeps the guest's own pick", (await pickedIn(guest)) === guestDefault && guestDefault !== "", `${await pickedIn(guest)} (was ${guestDefault})`);
await guest.locator(agentRows, { hasText: rowTitles.find((title) => title !== another && title !== guestDefault) ?? guestDefault }).first().click();
await page.waitForTimeout(1500);
check("the guest's pick does not move the owner's", (await pickedIn(page)) === another, await pickedIn(page));
await guestContext.close();

// named layouts
const switchTo = async (name) => {
  await page.locator("#layout-menu").click();
  await page.locator(`cds-header-menu-item[data-layout="${name}"]`).click();
};
await switchTo("Review");
check("the Review layout shows the evidence beside the review", await settled(() => document.querySelector(".wb")?.dataset.layout === "Review" && !!document.querySelector('.wb-view[data-view="evidence"]:not([hidden]) .wb-evidence'), null, 10000));
await shoot("review-layout-1440");
await switchTo("Screens");
check("the Screens layout shows the widgets panel", await settled(() => document.querySelector(".wb")?.dataset.layout === "Screens" && !!document.querySelector('.wb-view[data-view="widgets"]:not([hidden])'), null, 10000));
await switchTo("Code");
check("back to the Code layout, its dock sizes are its own", await settled(() => document.querySelector(".wb")?.dataset.layout === "Code", null, 10000));

// the surface layer: an editor tab moved to another group keeps its element, its text and its undo history
const editorOf = (key) => `.wb-layer > [data-surface="tab:${key}"] x-editor`;
const inEditor = (key, body, arg) => page.evaluate(({ selector, body, arg }) => new Function("view", "arg", body)(document.querySelector(`${selector} .cm-content`).cmTile.root.view, arg), { selector: editorOf(key), body, arg });
await page.locator('.code-group[data-group="1"] cds-tab[value="components/ui/button.tsx"]').click();
await settled((selector) => !!document.querySelector(`${selector} .cm-content`)?.cmTile, editorOf("components/ui/button.tsx"), 15000);
const original = await inEditor("components/ui/button.tsx", "return view.state.doc.toString()");
await page.evaluate((selector) => {
  window.keptEditor = document.querySelector(selector);
}, editorOf("components/ui/button.tsx"));
await settled((selector) => getComputedStyle(document.querySelector(selector).closest("[data-surface]")).visibility === "visible", editorOf("components/ui/button.tsx"), 5000);
await inEditor("components/ui/button.tsx", "view.dispatch({ selection: { anchor: 0 } }); view.focus()");
await page.keyboard.type("// kept across groups\n");
await page.locator('.code-group[data-group="1"] cds-tab[value="app/api/posts/route.ts"]').click();
await page.keyboard.press(`${mod}+Backslash`);
check("⌘\\ splits the pack's editor area into a second group", await settled(() => document.querySelectorAll(".wb-editors .code-group").length === 2, null, 5000));
await page.locator('.code-group[data-group="1"] cds-tab[value="components/ui/button.tsx"]').dragTo(page.locator('.code-group[data-group="2"] cds-tabs'));
check(
  "a tab dragged onto the other group moves there",
  await settled(() => !!document.querySelector('.code-group[data-group="2"] cds-tab[value="components/ui/button.tsx"]') && !document.querySelector('.code-group[data-group="1"] cds-tab[value="components/ui/button.tsx"]'), null, 5000),
);
check("the moved editor is the same element: nothing was recreated", await page.evaluate((selector) => document.querySelector(selector) === window.keptEditor && window.keptEditor.isConnected, editorOf("components/ui/button.tsx")));
check(
  "the moved editor sits over its slot in the second group",
  await settled(() => {
    const slot = document.querySelector('.code-group[data-group="2"] x-slot:not([hidden])')?.getBoundingClientRect();
    const surface = document.querySelector('.wb-layer > [data-surface="tab:components/ui/button.tsx"]')?.getBoundingClientRect();
    return !!slot && !!surface && slot.width > 100 && Math.abs(slot.left - surface.left) <= 1 && Math.abs(slot.top - surface.top) <= 1 && Math.abs(slot.width - surface.width) <= 1;
  }, null, 5000),
);
await inEditor("components/ui/button.tsx", "view.focus()");
for (let tries = 0; tries < 6 && (await inEditor("components/ui/button.tsx", "return view.state.doc.toString()")) !== original; tries++) await page.keyboard.press(`${mod}+z`);
check("undo in the moved editor takes back what was typed before the move", (await inEditor("components/ui/button.tsx", "return view.state.doc.toString()")) === original);
await switchTo("Review");
await switchTo("Code");
check("switching layouts and back keeps the editor's element", await settled((selector) => document.querySelector(selector) === window.keptEditor, editorOf("components/ui/button.tsx"), 5000));

// the palette's layout commands
const command = async (query) => {
  await page.locator("#command-centre").click();
  await page.waitForSelector("#finder", { timeout: 5000 });
  await page.locator("#file-search input").fill(`>${query}`);
  await settled((query) => [...document.querySelectorAll("#finder [role=option]")].some((option) => option.innerText.includes(query)), query, 5000);
  await page.locator("#finder [role=option]", { hasText: query }).first().click();
  await settled(() => !document.querySelector("#finder"), null, 5000);
};
await command("Toggle the maximized editor area");
check("the palette maximizes the editor area", await settled(() => document.querySelector(".wb")?.dataset.maximized === "editors" && (document.querySelector('.wb-pane[data-pane="bottom"]')?.getBoundingClientRect().height ?? 1) === 0, null, 5000));
await command("Toggle the maximized editor area");
check("and restores it", await settled(() => document.querySelector(".wb")?.dataset.maximized === "", null, 5000));
await command("Move Output to the right dock");
check("the palette moves a view to another dock", await settled(() => !!document.querySelector('.ui-ide-stack[data-view-drop="right"] [data-view-drag="output"]'), null, 5000));
// the waiting decisions' toasts stand at the top right over the right dock's tab bar; a person puts them away first (Not now)
for (const close of await page.locator("#notices cds-actionable-notification .cds--actionable-notification__close-button").all()) await close.click({ timeout: 2000 }).catch(() => null);
await page.locator('.ui-ide-stack[data-view-drop="right"] [data-view-menu="output"]').click();
await page.locator('.ui-ide-stack[data-view-drop="right"] [data-view-menu="output"] cds-menu-item[label="Reset location"]').click();
check("Reset location puts the view back where the pack placed it", await settled(() => !!document.querySelector('.ui-ide-tabbar cds-tab[data-view="output"]'), null, 5000));

// a view moved to another dock keeps its element; the terminal its session
const ptyBefore = ptySockets.length;
await page.evaluate(() => {
  window.keptTerminal = document.querySelector('.wb-layer > [data-surface="view:terminal"] x-terminal');
});
const committedBefore = sent.filter((frame) => frame.payload.includes('"kind":"layout.commit"')).length;
await page.locator('.ui-ide-tabbar [data-view-menu="terminal"]').click();
await page.locator('.ui-ide-tabbar [data-view-menu="terminal"] cds-menu-item[label="Move to the right dock"]').click();
check("the view menu moves the terminal to the right dock", await settled(() => document.querySelector('.ui-ide-stack[data-view-drop="right"] > cds-contained-list')?.getAttribute("label") === "Terminal", null, 5000));
check("the moved terminal is the same element", await page.evaluate(() => !!window.keptTerminal && document.querySelector('.wb-layer > [data-surface="view:terminal"] x-terminal') === window.keptTerminal));
check("the moved terminal attached no new pty", ptySockets.length === ptyBefore, `${ptyBefore} → ${ptySockets.length}`);
await page.waitForTimeout(300);
const movedCommits = sent.filter((frame) => frame.payload.includes('"kind":"layout.commit"')).length - committedBefore;
check("moving a view is one gesture and one commit", movedCommits === 1, String(movedCommits));
await page.locator('.ui-ide-tabbar cds-tab[data-view="problems"]').dragTo(page.locator('.ui-ide-stack[data-view-drop="left/0"] > cds-contained-list'));
check("a bottom tab dragged onto the left dock's header moves the view there", await settled(() => document.querySelector('.ui-ide-stack[data-view-drop="left/0"] > cds-contained-list')?.getAttribute("label") === "Problems", null, 5000));

// maximize and restore
const leftBefore = await leftWidth();
await page.locator(".ui-ide-tabbar").dblclick({ position: { x: 400, y: 10 } });
check("a double click on the bottom panel's strip maximizes it", await settled(() => document.querySelector(".wb")?.dataset.maximized === "bottom" && (document.querySelector('[data-region="left"]')?.getBoundingClientRect().width ?? 0) === 0, null, 5000));
await page.locator(".ui-ide-tabbar").dblclick({ position: { x: 400, y: 10 } });
check("a second double click restores every pane to its size", await settled((width) => document.querySelector(".wb")?.dataset.maximized === "" && Math.abs((document.querySelector('[data-region="left"]')?.getBoundingClientRect().width ?? 0) - width) <= 2, leftBefore, 5000), `${leftBefore} → ${await leftWidth()}`);

// a view floating over the workbench, moved by its header and kept across a reload
await page.locator('.ui-ide-stack[data-view-drop="left/0"] [data-view-menu="problems"]').click();
await page.locator('.ui-ide-stack[data-view-drop="left/0"] [data-view-menu="problems"] cds-menu-item[label="Float"]').click();
check("Float puts the view in a panel over the workbench", await settled(() => !!document.querySelector('.wb-float[data-view="problems"]'), null, 5000));
const handle = await page.locator('.wb-float[data-view="problems"] [data-float-handle]').boundingBox();
await page.mouse.move(handle.x + 40, handle.y + 12);
await page.mouse.down();
for (let step = 1; step <= 10; step++) await page.mouse.move(handle.x + 40 + step * 12, handle.y + 12 + step * 6);
await page.mouse.up();
const floated = await page.evaluate(() => document.querySelector('.wb-float[data-view="problems"]')?.getBoundingClientRect().toJSON());
check("the floating panel moves with its header", Math.abs(floated.x - handle.x - 120) <= 2, `${handle.x} → ${floated.x}`);
check(
  "the floating view's surface sits inside its panel",
  await settled(() => {
    const panel = document.querySelector('.wb-float[data-view="problems"]')?.getBoundingClientRect();
    const surface = document.querySelector('.wb-layer > [data-surface="view:problems"]')?.getBoundingClientRect();
    return !!panel && !!surface && surface.left >= panel.left && surface.right <= panel.right + 1 && surface.top > panel.top && surface.bottom <= panel.bottom + 1;
  }, null, 5000),
);
await page.waitForTimeout(800);
await page.reload();
await settled(() => document.querySelector("#rail") && document.querySelector('cds-tree-node[data-branch="app"]'), null, 30000);
check("after a reload the terminal is still in the right dock", await settled(() => document.querySelector('.ui-ide-stack[data-view-drop="right"] > cds-contained-list')?.getAttribute("label") === "Terminal", null, 15000));
check("after a reload the floating view is where it was let go", await settled((x) => Math.abs((document.querySelector('.wb-float[data-view="problems"]')?.getBoundingClientRect().x ?? 0) - x) <= 2, floated.x, 15000));

// another desktop of the same person gets the placements, not the documents; a tablet keeps its own arrangement
const other = await browser.newContext({ viewport: { width: 1440, height: 900 } });
const desktop = await other.newPage();
desktop.on("pageerror", (e) => errors.push(`second desktop: ${e}`));
await desktop.goto(packed);
check("a second desktop of the same person shows the terminal where the person moved it", await desktop.waitForFunction(() => document.querySelector('.ui-ide-stack[data-view-drop="right"] > cds-contained-list')?.getAttribute("label") === "Terminal", null, { timeout: 60000 }).then(() => true, () => false));
check("a second desktop has its own documents", await desktop.evaluate(() => !document.querySelector('cds-tab[value="components/ui/button.tsx"]')));
const tablet = await (await browser.newContext({ viewport: { width: 1280, height: 900 } })).newPage();
tablet.on("pageerror", (e) => errors.push(`tablet: ${e}`));
await tablet.goto(`${packed}&form=tablet&arrangement=workbench`);
check(
  "a tablet keeps its own arrangement: the terminal where the pack put it",
  await tablet.waitForFunction(() => !!document.querySelector('.ui-ide-tabbar cds-tab[data-view="terminal"]') && !document.querySelector('.wb-float[data-view="problems"]'), null, { timeout: 60000 }).then(() => true, () => false),
);
await tablet.locator('.ui-ide-tabbar [data-view-menu]').first().click();
await tablet.locator('.ui-ide-tabbar cds-menu-item[label="Maximize"]').first().click();
await tablet.waitForFunction(() => document.querySelector(".wb")?.dataset.maximized === "bottom", null, { timeout: 5000 }).catch(() => null);
await page.waitForTimeout(1500);
check("the tablet's maximize does not reach the desktop", await page.evaluate(() => document.querySelector(".wb")?.dataset.maximized === ""));
await other.close();
await tablet.context().close();

// Save layout as code: the arrangement becomes an Elm layout in the person's layer, which the pack then draws
await page.locator("#layout-menu").click();
await page.locator('cds-header-menu-item[data-layout-action="save"]').click();
const savedFile = join(config, "workspace", "ClassicIdeLayoutCode.elm");
let saved = "";
for (let tries = 0; tries < 50 && saved === ""; tries++) {
  saved = existsSync(savedFile) ? readFileSync(savedFile, "utf8") : "";
  if (saved === "") await page.waitForTimeout(200);
}
check("Save layout as code writes the layout into the person's layer", /module ClassicIdeLayoutCode exposing/.test(saved) && /right = .*"terminal"/.test(saved), saved.split("\n").find((line) => line.includes("right =")) ?? `no file; toasts: ${await page.evaluate(() => [...document.querySelectorAll("cds-toast-notification")].map((toast) => toast.getAttribute("subtitle") ?? toast.textContent).join(" | "))}`);
check("the saved layout puts the floating view back in its default place", /"problems"/.test(saved.split("\n").find((line) => line.includes("bottom =")) ?? ""));
check("the core builds the saved layout as a layer of the workspace program", await settled(() => true, null, 100).then(async () => {
  for (let tries = 0; tries < 150; tries++) {
    if (logged("workspace.built").some((line) => line.includes("ClassicIdeLayoutCode"))) return true;
    await page.waitForTimeout(200);
  }
  return false;
}));
await page.locator("#layout-menu").click();
await page.locator('cds-header-menu-item[data-layout-action="reset"]').click();
check("after Reset the floating view is gone and the saved code keeps the terminal in the right dock", await settled(() => !document.querySelector('.wb-float[data-view="problems"]') && document.querySelector('.ui-ide-stack[data-view-drop="right"] > cds-contained-list')?.getAttribute("label") === "Terminal", null, 30000));
await page.setViewportSize({ width: 1920, height: 1080 });
await page.waitForTimeout(1000);
await shoot("code-1920");

// the content half of the parity list: dense rows, Carbon's syntax tokens, widgets that read in a dock, the shell's
// places as documents and panels, the palette dropped from the command centre, routine news in the status bar, and
// the Explorer's file operations
await page.setViewportSize({ width: 1440, height: 900 });
const showView = async (view) => {
  if (!(await page.evaluate((view) => !!document.querySelector(`.wb-view[data-view="${view}"]`), view))) await page.locator(`#rail cds-side-nav-link[data-view="${view}"]`).click();
  await page.mouse.move(page.viewportSize().width / 2, page.viewportSize().height / 2);
  await settled((view) => !!document.querySelector(`.wb-view[data-view="${view}"]:not([hidden])`), view, 10000);
};
await showView("explorer");
await settled(() => !!document.querySelector('.wb-view[data-view="explorer"]:not([hidden]) cds-tree-node[data-branch="app"]'), null, 10000);
await page.locator('#code-tabs cds-tab[value="app/api/posts/route.ts"]').click();
await settled(() => !!document.querySelector('.wb-layer .code-editor[data-path="app/api/posts/route.ts"]:not([hidden]) .cm-content'), null, 10000);
check(
  "the Explorer's tree has xs rows (24 px)",
  await page.evaluate(() => {
    const tree = document.querySelector('.wb-view[data-view="explorer"] cds-tree-view');
    const node = tree?.querySelector('cds-tree-node[data-branch="app"]');
    const label = node?.shadowRoot?.querySelector(".cds--tree-node__label");
    return tree?.getAttribute("size") === "xs" && Math.round(label?.getBoundingClientRect().height ?? 0) === 24;
  }),
);
check(
  "the editor colours code with Carbon's $syntax-* tokens, not One Dark",
  await settled(() => {
    const probe = document.createElement("span");
    document.body.append(probe);
    const tokens = ["keyword", "module-keyword", "control-keyword", "definition-keyword", "string", "variable-name", "property-name"].map((name) => {
      probe.style.color = `var(--cds-syntax-${name})`;
      return getComputedStyle(probe).color;
    });
    probe.remove();
    const colours = new Set([...document.querySelectorAll(".wb-layer .code-editor:not([hidden]) .cm-content span")].map((span) => getComputedStyle(span).color));
    return tokens.some((colour) => colours.has(colour)) && !colours.has("rgb(198, 120, 221)") && !colours.has("rgb(152, 195, 121)");
  }, null, 10000),
);

// widgets made for pages read in the 17 rem dock: nothing scrolls sideways or reaches past the dock's edge
for (const view of ["search", "scm"]) {
  await showView(view);
  await settled((view) => !!document.querySelector(`.wb-view[data-view="${view}"]:not([hidden]) .cds--stack-vertical`), view, 10000);
  await page.waitForTimeout(1500);
  const overflow = await page.evaluate((view) => {
    const pane = document.querySelector(`.wb-view[data-view="${view}"]`);
    const edge = pane.getBoundingClientRect().right;
    return [...pane.querySelectorAll("*")]
      .filter((element) => {
        const box = element.getBoundingClientRect();
        const style = getComputedStyle(element);
        const sideways = /auto|scroll/.test(style.overflowX) && element.scrollWidth > element.clientWidth + 1;
        return box.width > 0 && style.visibility !== "hidden" && (sideways || box.right > edge + 1);
      })
      .map((element) => `${element.localName}.${String(element.className).split(" ")[0]}`)
      .slice(0, 5);
  }, view);
  check(`the ${view} widget fits the dock: no sideways scroller, nothing past its edge`, overflow.length === 0, overflow.join(", "));
}
await showView("search");
await page.locator('.wb-view[data-view="search"] cds-search').first().click();
await page.keyboard.type("posts");
await page.keyboard.press("Enter");
check("Search's matches act through icon buttons in the dock", await settled(() => !!document.querySelector('.wb-view[data-view="search"] .w-excerpt') && !!document.querySelector('.wb-view[data-view="search"] cds-icon-button'), null, 15000));
check(
  "Search's results fit the dock",
  await page.evaluate(() => {
    const pane = document.querySelector('.wb-view[data-view="search"]');
    const edge = pane.getBoundingClientRect().right;
    return ![...pane.querySelectorAll(".cds--structured-list-row, cds-link")].some((element) => element.getBoundingClientRect().right > edge + 1);
  }),
);
await shoot("search-dock-1440");

// the shell's places: the agents board from the rail, the gallery of cards, the projects, the Ask threads
await page.locator('#rail cds-side-nav-link[data-view="board"]').click();
check("the rail's agents board opens as a document with its canvas", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "doc:board" && !!document.querySelector(".wb-document:not([hidden]) .wb-board :is(x-canvas, .board-empty)"), null, 10000), await page.evaluate(() => document.querySelector("#code-tabs")?.getAttribute("value")));
await showView("widgets");
await page.locator('.ui-ide-stack cds-icon-button', { hasText: "Every widget as a card" }).click();
check("the Widgets panel opens the gallery of cards as a document", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "doc:gallery" && document.querySelectorAll(".wb-document:not([hidden]) .wb-gallery x-lazy").length > 0, null, 10000));
await page.locator('cds-header-menu[data-menu="project-menu"]').click();
await page.locator("cds-header-menu-item", { hasText: "Projects and hosts" }).click();
check("the project menu opens the projects and hosts as a document", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "doc:projects" && !!document.querySelector(".wb-document:not([hidden]) .wb-projects"), null, 10000));
await page.locator('.ui-ide-tabbar cds-tab[value="threads"]').click();
check("the Ask threads sit in the bottom panel", await settled(() => !!document.querySelector('.wb-view[data-view="threads"] .threads-pane :is(#threads-list, #threads-empty)'), null, 10000));
await shoot("places-1440");

// the palette drops from the command centre
const summon = async () => {
  await page.locator("#command-centre").click();
  await settled(() => document.activeElement?.id === "file-search", null, 5000);
};
await summon();
check(
  "the palette is a floating layer under the command centre, not a modal",
  await settled(() => {
    const layer = document.querySelector(".wb-palette#finder");
    const centre = document.querySelector("#command-centre")?.getBoundingClientRect();
    return !!layer && !document.querySelector("cds-modal#finder") && Math.abs(layer.getBoundingClientRect().top - centre.bottom) <= 8;
  }, null, 5000),
);
await page.keyboard.type(">");
check("the palette's commands carry their keys as chips", await settled(() => document.querySelectorAll(".wb-palette .palette-keys .wb-key").length > 3, null, 5000));
await shoot("palette-1440");
await page.keyboard.press("Escape");
check("Escape closes the dropped palette", await settled(() => !document.querySelector(".wb-palette"), null, 5000));

// routine news and cautions go to the status bar beside the bell and fade; toasts only for errors
await summon();
await page.keyboard.type(">Open changes against HEAD");
await settled(() => /Open changes against HEAD/.test(document.querySelector('.wb-palette [role="option"]')?.textContent ?? ""), null, 5000);
await page.keyboard.press("Enter");
check(
  "a caution is said in the status bar, not toasted",
  await settled(() => /Open a file first/.test(document.querySelector(".wb-status .wb-status-message")?.textContent ?? "") && !document.querySelector("#notices cds-toast-notification"), null, 5000),
  await page.evaluate(() => document.querySelector(".wb-status")?.innerText ?? ""),
);
check("the status message fades by itself", await settled(() => !document.querySelector(".wb-status .wb-status-message"), null, 12000));
check("no info toast in the pack", (await page.locator('#notices cds-toast-notification[kind="info"]').count()) === 0);

// the Explorer's file operations
await showView("explorer");
await pick("lib");
await settled(() => !!document.querySelector('cds-tree-node[data-branch="lib"] cds-tree-node'), null, 5000);
await page.locator('.ui-ide-stack cds-icon-button', { hasText: "New file" }).click();
check("New file types the name in place, in the selected folder", await settled(() => !!document.querySelector('.wb-view[data-view="explorer"] cds-tree-node[data-branch=":new"] x-naming'), null, 10000));
await page.locator('.wb-view[data-view="explorer"] x-naming input').fill("pack-note.ts");
await page.locator('.wb-view[data-view="explorer"] x-naming input').press("Enter");
check("Enter creates the file on disk and opens it", await settled(() => document.querySelector("#code-tabs")?.getAttribute("value") === "lib/pack-note.ts", null, 15000) && existsSync(join(project, "lib/pack-note.ts")));
// A pane header's overflow menu, picked once it is open and on top: the Explorer redraws its header while a new
// file settles, and a menu opened on the header it replaces is gone before the click (it was a flake at "Rename").
const paneMenu = async (label) => {
  const item = page.locator(".ui-ide-stack :is(cds-overflow-menu-item, cds-menu-item)", { hasText: label }).first();
  const onTop = () =>
    item.evaluate((node) => {
      const box = node.getBoundingClientRect();
      const at = document.elementFromPoint(box.left + box.width / 2, box.top + box.height / 2);
      return box.width > 0 && !!at && (at === node || node.contains(at) || at.contains(node));
    });
  for (let tries = 0; tries < 6; tries++) {
    await page.locator('.wb-view[data-view="explorer"]').evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))));
    await page.locator(".ui-ide-stack cds-overflow-menu").first().click();
    const ready = (await item.waitFor({ state: "visible", timeout: 2000 }).then(() => true, () => false)) && (await onTop().catch(() => false));
    if (ready && (await item.click({ timeout: 2000 }).then(() => true, () => false))) return;
    await page.keyboard.press("Escape");
    await page.waitForTimeout(300);
  }
  throw new Error(`the pane menu never offered ${label} on top`);
};
await paneMenu("Rename");
check("Rename types the new name in place", await settled(() => !!document.querySelector('.wb-view[data-view="explorer"] cds-tree-node[data-branch="lib/pack-note.ts"] x-naming'), null, 10000));
await page.locator('.wb-view[data-view="explorer"] x-naming input').fill("pack-renamed.ts");
await page.locator('.wb-view[data-view="explorer"] x-naming input').press("Enter");
check("Enter renames the file on disk", await settled(() => !!document.querySelector('.wb-view[data-view="explorer"] cds-tree-node[data-branch="lib/pack-renamed.ts"]'), null, 15000) && existsSync(join(project, "lib/pack-renamed.ts")) && !existsSync(join(project, "lib/pack-note.ts")));
await paneMenu("Delete");
check("Delete asks in a Carbon danger modal", await settled(() => !!document.querySelector('.wb-view[data-view="explorer"] cds-modal[open][danger]'), null, 5000));
await page.locator('.wb-view[data-view="explorer"] cds-modal[open] cds-modal-footer-button[kind="danger"]').click();
check("confirming moves the file to the project's trash", await settled(() => !document.querySelector('.wb-view[data-view="explorer"] cds-tree-node[data-branch="lib/pack-renamed.ts"]'), null, 15000) && !existsSync(join(project, "lib/pack-renamed.ts")) && existsSync(join(project, ".teaide/trash")));

const rendering = readFileSync(join(project, ".teaide/log/events.jsonl"), "utf8").split("\n").filter((line) => /"kind":"widget\.(tree|patch)"/.test(line));
check("the log holds no widget rendering (frames go over the display channel)", rendering.length === 0, `${rendering.length} lines`);
check("no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
check("no requests outside the core", foreign.length === 0, foreign.slice(0, 3).join(", "));
await browser.close();
const failed = results.filter((result) => !result.ok);
console.log(`${results.length - failed.length}/${results.length} passed`);
process.exit(failed.length === 0 ? 0 : 1);
