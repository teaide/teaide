import { chromium } from "playwright-core";
import { spawnSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import { builtinOnly } from "./chrome.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, cpSync, existsSync, symlinkSync, writeFileSync } from "node:fs";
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
  if (!ok) console.log(`FAIL  ${name}${detail ? " — " + detail : ""}`);
};

const fixture = join(root, "test/fixtures/vitest");
if (!existsSync(join(fixture, "node_modules/.bin/vitest"))) {
  const installed = spawnSync("npm", ["ci", "--no-audit", "--no-fund"], { cwd: fixture, stdio: "inherit" });
  if (installed.status !== 0) process.exit(1);
}

const project = mkdtempSync(join(tmpdir(), "teaide-tests-"));
mkdirSync(join(project, "widgets"));
mkdirSync(join(project, "web"));
cpSync(join(fixture, "src"), join(project, "web/src"), { recursive: true });
copyFileSync(join(fixture, "package.json"), join(project, "web/package.json"));
symlinkSync(join(fixture, "node_modules"), join(project, "web/node_modules"));
mkdirSync(join(project, "test"));
writeFileSync(join(project, "dune-project"), "(lang dune 3.0)\n");
writeFileSync(join(project, "test/dune"), "(test\n (name check))\n");
writeFileSync(
  join(project, "test/check.ml"),
  'let () =\n  print_endline "ok    parses a price";\n  print_endline "FAIL  rounds cents: values differ";\n  print_endline "ok    formats a total";\n  exit 1\n',
);
copyFileSync(join(root, "demo/widgets/40-TestExplorer.elm"), join(project, "widgets/TestExplorer.elm"));
copyFileSync(join(root, "demo/widgets/41-TestTrends.elm"), join(project, "widgets/TestTrends.elm"));

const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } });
const errors = [];
const foreign = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
page.on("request", (r) => !r.url().startsWith(new URL(url).origin) && !r.url().startsWith("data:") && foreign.push(r.url()));
await page.goto(builtinOnly(url));

const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const tool = (name, args) =>
  page.evaluate(
    async ({ name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `tests-${Math.random().toString(16).slice(2)}`;
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused") && frame.reply.payload.call === call)
            answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration: "tests", tool: name, arguments: args } }));
      const answer = await reply;
      socket.close();
      return answer;
    },
    { name, args },
  );
const answered = async (name, args) => {
  const reply = await tool(name, args);
  return reply.kind === "tool.answered" ? reply.payload.result : { refused: reply.payload };
};
const until = async (probe, timeout = 60000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe();
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(500);
  }
};
const finished = (run) => until(async () => {
  const result = await answered("tests_results", { run });
  return result.state && !["running", "watching"].includes(result.state) ? result : null;
});
const screen = (selector, options) => page.locator(`#screen ${selector}`, options);
const screenText = () => page.evaluate(() => document.getElementById("screen")?.innerText ?? "");

check("the Tests screen appears in the side navigation", await settled(() => [...document.querySelectorAll("cds-side-nav-link")].some((n) => /^\s*Tests\s*$/.test(n.innerText)), null, 60000));
await page.locator("cds-side-nav-link", { hasText: "Tests" }).first().click();

const discovered = await until(async () => {
  const result = await answered("tests_discover", {});
  return result.suites?.length >= 2 ? result : null;
});
const vitest = discovered?.suites?.find((suite) => suite.id === "vitest:web");
const dune = discovered?.suites?.find((suite) => suite.id === "dune:test/check");
check("tests_discover finds the Vitest suite with its tests, files and lines", vitest?.framework === "vitest" && vitest.tests.length === 6 && vitest.tests.some((t) => t.name === "cart > summarises the order" && t.path === "web/src/cart.test.js" && t.line === 18), JSON.stringify(vitest));
check("tests_discover finds the dune test stanza", dune?.framework === "dune" && dune.path === "test", JSON.stringify(dune));
check(
  "the explorer's tree lists the suites and the discovered tests",
  await settled(() => {
    const nodes = [...document.querySelectorAll("#screen cds-tree-node")].map((n) => n.getAttribute("label"));
    return nodes.some((l) => /vitest/.test(l)) && nodes.some((l) => /dune/.test(l)) && nodes.includes("cart > adds up the lines");
  }, null, 30000),
);
check("before any run the explorer says so", /No runs yet/.test(await screenText()));
if (shots) await page.screenshot({ path: join(shots, "tests-discovered.png") });

await screen("cds-button", { hasText: "Run all" }).click();
check(
  "Run all starts a run the explorer follows, with a progress indicator",
  await settled(() => /r1 · (running|failed)/.test(document.getElementById("screen")?.innerText ?? ""), null, 20000),
);
const first = await finished("r1");
check("the run ends failed with the passed, failed and skipped counts", first?.state === "failed" && first.passed === 6 && first.failed === 2 && first.skipped === 1, JSON.stringify(first && { ...first, results: undefined }));
const failure = first?.results?.find((r) => r.name === "cart > summarises the order");
check(
  "tests_results carries the failure's message, expected and actual, file and line",
  failure?.status === "failed" && /deeply equal/.test(failure.message) && /USD/.test(failure.expected) && /EUR/.test(failure.actual) && failure.path === "web/src/cart.test.js" && failure.line === 18,
  JSON.stringify(failure),
);
check(
  "the dune line protocol is read as results",
  first?.results?.some((r) => r.suite === "dune:test/check" && r.name === "rounds cents" && r.status === "failed" && r.message === "values differ") &&
    first?.results?.some((r) => r.suite === "dune:test/check" && r.name === "parses a price" && r.status === "passed"),
);
check("the explorer shows the finished run", await settled(() => /r1 · failed · 6 passed, 2 failed, 1 skipped/.test(document.getElementById("screen")?.innerText ?? ""), null, 20000));
check(
  "the tree marks results with Carbon status icons",
  await settled(() => document.querySelectorAll("#screen cds-tree-node x-icon.tone-danger").length >= 2 && document.querySelectorAll("#screen cds-tree-node x-icon.tone-good").length >= 6, null, 10000),
);

await screen("cds-tree-node[data-branch='vitest:web::web/src/cart.test.js::cart > summarises the order']").click();
check(
  "a failed test shows its message and expected/actual as a diff",
  await settled(
    () =>
      /USD/.test(document.querySelector("#screen x-diff .cm-merge-a .cm-content")?.textContent ?? "") &&
      /EUR/.test(document.querySelector("#screen x-diff .cm-merge-b .cm-content")?.textContent ?? "") &&
      /deeply equal/.test(document.getElementById("screen")?.innerText ?? ""),
    null,
    15000,
  ),
);
check("the failure's location is shown", /web\/src\/cart\.test\.js:18/.test(await screenText()));
if (shots) await page.screenshot({ path: join(shots, "tests-failure.png") });

await screen("cds-button", { hasText: "Run failed (2)" }).click();
const second = await until(async () => {
  const result = await answered("tests_results", { run: "latest" });
  return result.run === "r2" && !["running", "watching"].includes(result.state) ? result : null;
});
check(
  "Run failed reruns only the failed tests",
  second?.state === "failed" && second.failed === 2 && second.results.every((r) => r.status === "failed" || r.suite === "dune:test/check") &&
    second.results.filter((r) => r.suite === "vitest:web").length === 1,
  JSON.stringify(second && second.results.map((r) => [r.id, r.status])),
);
check("the explorer follows the rerun", await settled(() => /r2 · failed/.test(document.getElementById("screen")?.innerText ?? ""), null, 20000));

const unknown = await tool("tests_results", { run: "r99" });
check("an unknown run is refused with a typed code", unknown.kind === "tool.refused" && JSON.stringify(unknown.payload).includes("unknown_run"), JSON.stringify(unknown));
const none = await tool("tests_run", { ids: ["vitest:web::nothing"] });
check("an unknown test id is refused with a typed code", none.kind === "tool.refused" && JSON.stringify(none.payload).includes("unknown_test"), JSON.stringify(none));

const watching = await answered("tests_run", { ids: ["vitest:web"], watch: true });
check("a watching run starts", watching.run === "r3" && watching.state === "watching", JSON.stringify(watching));
const watched = await until(async () => {
  const result = await answered("tests_results", { run: "r3" });
  return result.state === "watching" && result.done === 6 ? result : null;
});
check("a watching run reports its first pass and keeps watching", watched?.failed === 1, JSON.stringify(watched && { ...watched, results: undefined }));
const stopped = await answered("tests_stop", { run: "r3" });
check("tests_stop stops a watching run", stopped.state === "stopped", JSON.stringify(stopped));
const again = await tool("tests_stop", { run: "r3" });
check("stopping a stopped run is refused with a typed code", again.kind === "tool.refused" && JSON.stringify(again.payload).includes("not_running"));

const runs = await answered("tests_runs", {});
check("tests_runs lists the runs newest first", runs.runs?.map((r) => r.id).join(",") === "r3,r2,r1" && runs.runs[2].state === "failed", JSON.stringify(runs));

await page.locator("#command-line input").fill("widget from tests.tests_results run=latest");
await page.locator("#command-line input").press("Enter");
await page.locator("cds-side-nav-link", { hasText: "Widgets" }).click();
const drawn = async (widget, selector, timeout = 45000) => {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const card = page.locator(`#w-${widget}`);
    if ((await card.count()) > 0) {
      await card.scrollIntoViewIfNeeded().catch(() => {});
      if ((await page.locator(`#w-${widget} ${selector}`).count()) > 0) return true;
    }
    await page.waitForTimeout(400);
  }
  return false;
};
check("widget from tests.tests_results makes an Auto widget with the results as a table", await drawn("TestResults", "cds-table-row"));
check("the Auto widget shows statuses as tags", await drawn("TestResults", "cds-table-row .cds--tag"));
if (shots) await page.locator("#w-TestResults").screenshot({ path: join(shots, "tests-auto.png") }).catch(() => {});
check("the trends widget charts pass rate and duration over runs", await drawn("TestTrends", "x-chart svg") && (await page.locator("#w-TestTrends x-chart").count()) === 2);
if (shots) await page.locator("#w-TestTrends").screenshot({ path: join(shots, "tests-trends.png") }).catch(() => {});

check("no requests outside the core origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.length === 0, JSON.stringify(errors));
await browser.close();
stop(child);
await new Promise((done) => setTimeout(done, 1500));
const leftover = spawnSync("pgrep", ["-f", project]).stdout.toString().trim();
check("no test process outlives the core", leftover === "", leftover);
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
