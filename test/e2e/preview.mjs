import { chromium } from "playwright-core";
import { createInterface } from "node:readline";
import { start, stop } from "./harness.mjs";
import { builtinOnly } from "./chrome.mjs";
import { createServer } from "node:net";
import { mkdtempSync, mkdirSync, copyFileSync, writeFileSync } from "node:fs";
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

const port = await new Promise((chosen) => {
  const probe = createServer();
  probe.listen(0, "127.0.0.1", () => {
    const { port } = probe.address();
    probe.close(() => chosen(port));
  });
});
const site = `http://127.0.0.1:${port}`;
const task = "npm: dev";

const project = mkdtempSync(join(tmpdir(), "teaide-preview-"));
mkdirSync(join(project, "widgets"));
mkdirSync(join(project, "site"));
writeFileSync(join(project, "site/index.html"), '<!doctype html><meta charset="utf-8"><title>Fixture</title><h1>Hello from the dev server</h1>\n');
writeFileSync(join(project, "site/other.html"), '<!doctype html><meta charset="utf-8"><title>Other</title><h1>Another page</h1>\n');
writeFileSync(
  join(project, "package.json"),
  JSON.stringify({ name: "preview-fixture", private: true, scripts: { dev: `python3 -u -m http.server ${port} --bind 127.0.0.1 --directory site` } }, null, 2),
);
copyFileSync(join(root, "demo/widgets/70-DevServer.elm"), join(project, "widgets/DevServer.elm"));
copyFileSync(join(root, "demo/widgets/71-Preview.elm"), join(project, "widgets/Preview.elm"));
const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], {
  stdio: ["ignore", "pipe", "inherit"],
  env: { ...process.env, npm_config_update_notifier: "false" },
});
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const page = await browser.newPage({ viewport: { width: 1440, height: 1000 } });
const errors = [];
const foreign = [];
const allowed = [new URL(url).origin, site];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
page.on("request", (r) => !r.url().startsWith("data:") && !allowed.includes(new URL(r.url()).origin) && foreign.push(r.url()));
await page.goto(builtinOnly(url));

const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const tool = (name, args) =>
  page.evaluate(
    async ({ name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `preview-${Math.random().toString(16).slice(2)}`;
      const reply = new Promise((answered) => {
        socket.onmessage = (message) => {
          const frame = JSON.parse(message.data);
          if (frame.reply && (frame.reply.kind === "tool.answered" || frame.reply.kind === "tool.refused") && frame.reply.payload.call === call)
            answered(frame.reply);
        };
      });
      socket.send(JSON.stringify({ kind: "tool.call", payload: { call, integration: "terminal", tool: name, arguments: args } }));
      const answer = await reply;
      socket.close();
      return answer;
    },
    { name, args },
  );
const until = async (probe, timeout = 15000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe();
    if (value || Date.now() > deadline) return value;
    await page.waitForTimeout(300);
  }
};
const listed = async () => {
  const reply = await tool("list_processes", {});
  return reply.kind === "tool.answered" ? reply.payload.result.processes.find((one) => one.name === task) : undefined;
};
const logs = async () => {
  const reply = await tool("process_logs", { name: task });
  return reply.kind === "tool.answered" ? reply.payload.result.lines : [];
};
const requests = (lines) => lines.filter((line) => /"GET \/(\?teaide-reload=\d+)? HTTP\/1\.1" (200|304)/.test(line)).length;
const frame = page.frameLocator("#screen x-preview iframe");
const heading = () => frame.locator("h1").textContent({ timeout: 8000 }).catch(() => "");
const address = page.locator("#screen x-preview cds-text-input input");
const command = (name) => page.locator(`#screen x-preview cds-button[data-command=${name}]`);
const disabled = (name) => page.evaluate((name) => document.querySelector(`#screen x-preview cds-button[data-command=${name}]`)?.hasAttribute("disabled"), name);

check("the Preview screen appears in the side navigation", await settled(() => [...document.querySelectorAll("cds-side-nav-link")].some((n) => /Preview/.test(n.innerText)), null, 45000));
await page.locator("cds-side-nav-link", { hasText: "Preview" }).click();
check(
  "with nothing running, the Preview offers to start the dev server",
  await settled(() => document.querySelector("#screen clabs-empty-state")?.getAttribute("title") === "Start the dev server", null, 30000),
);
if (shots) await page.screenshot({ path: join(shots, "preview-empty.png") });
await page.locator("#screen clabs-empty-state cds-button", { hasText: `Start ${task}` }).click();

const started = await until(async () => {
  const process = await listed();
  return process?.state === "running" && process.url ? process : null;
});
check("the started process appears in list_processes, running", started?.state === "running" && started?.command === "npm run dev", JSON.stringify(started));
check("list_processes reports the URL the server printed", started?.url === `${site}/`, JSON.stringify(started));

check("the Preview element frames the running server's URL", await settled((wanted) => document.querySelector("#screen x-preview iframe:not([hidden])")?.src === wanted, `${site}/`, 20000));
check("the framed page renders", (await heading()) === "Hello from the dev server");
check(
  "the frame is sandboxed and sends no referrer",
  await page.evaluate(() => {
    const iframe = document.querySelector("#screen x-preview iframe");
    return iframe.getAttribute("sandbox") === "allow-scripts allow-same-origin allow-forms allow-popups allow-modals" && iframe.getAttribute("referrerpolicy") === "no-referrer";
  }),
);
check("the address field shows the URL", (await address.inputValue()) === `${site}/`);
check("back and forward wait for history, reload and open are on", (await disabled("back")) && (await disabled("forward")) && !(await disabled("reload")) && !(await disabled("launch")));
if (shots) await page.screenshot({ path: join(shots, "preview-page.png") });

const first = await until(async () => {
  const lines = await logs();
  return lines.some((line) => line.includes(`Serving HTTP on 127.0.0.1 port ${port}`)) && requests(lines) >= 1 ? lines : null;
});
check("process_logs has the server's output and the frame's request", !!first, JSON.stringify(await logs()));
await command("reload").click();
check("reload loads the page again", (await until(async () => requests(await logs()) > requests(first ?? []), 10000)) && (await heading()) === "Hello from the dev server");

await address.fill(`${site}/other.html`);
await address.press("Enter");
check("a local address typed in the field opens in the frame", await until(async () => (await heading()) === "Another page", 8000));
check("back turns on after a navigation in the frame", await settled(() => !document.querySelector("#screen x-preview cds-button[data-command=back]")?.hasAttribute("disabled"), null, 8000));
await command("back").click();
check("back returns the frame to the previous page", await until(async () => (await heading()) === "Hello from the dev server", 8000));
check("forward turns on after going back", await settled(() => !document.querySelector("#screen x-preview cds-button[data-command=forward]")?.hasAttribute("disabled"), null, 8000));

await address.fill("https://example.com/");
await address.press("Enter");
check(
  "an address outside localhost is refused with a Carbon notification",
  await settled(() => {
    const notice = document.querySelector("#screen x-preview cds-inline-notification");
    return !!notice && !notice.hidden && /example\.com/.test(notice.getAttribute("subtitle") ?? "") && document.querySelector("#screen x-preview iframe").hidden;
  }, null, 5000),
);
check("reload and open are off for a refused address", (await disabled("reload")) && (await disabled("launch")));
if (shots) await page.screenshot({ path: join(shots, "preview-refused.png") });
await address.fill(`${site}/`);
await address.press("Enter");
check("a local address brings the frame back", await settled(() => !document.querySelector("#screen x-preview iframe").hidden && document.querySelector("#screen x-preview cds-inline-notification").hidden, null, 5000));

await page.locator("cds-side-nav-link", { hasText: "Widgets" }).click();
const devServer = page.locator("#w-DevServer");
await until(async () => (await devServer.count()) > 0, 20000);
await devServer.scrollIntoViewIfNeeded().catch(() => {});
check(
  "the DevServer widget lists the task and the running process",
  await settled((task) => {
    const text = document.getElementById("w-DevServer")?.textContent ?? "";
    return text.includes(task) && text.includes("npm run dev") && text.includes("running") && text.includes("Restart");
  }, task, 20000),
);
check(
  "the DevServer widget streams the log tail of the process",
  await settled(() => /"GET \/other\.html HTTP\/1\.1" 200/.test(document.getElementById("w-DevServer")?.textContent ?? ""), null, 20000),
);
if (shots) await devServer.screenshot({ path: join(shots, "preview-devserver.png") }).catch(() => {});

await page.locator("cds-side-nav-link", { hasText: "Preview" }).click();
await page.locator("#screen .cds--page-header cds-button", { hasText: "Stop" }).click();
const stopped = await until(async () => {
  const process = await listed();
  return process?.state === "exited" ? process : null;
});
check("Stop ends the process", stopped?.state === "exited" && typeof stopped?.exitCode === "number" && stopped?.url === undefined, JSON.stringify(stopped));
check("the server no longer answers", await fetch(`${site}/`).then(() => false, () => true));
check("the Preview returns to its empty state", await settled(() => document.querySelector("#screen clabs-empty-state")?.getAttribute("title") === "Start the dev server", null, 15000));
const again = await tool("stop_process", { name: task });
check("stopping a stopped process is refused with a typed code", again.kind === "tool.refused" && JSON.stringify(again.payload).includes("not_running"), JSON.stringify(again));

check("no requests outside the core origin and the previewed origin", foreign.length === 0, JSON.stringify(foreign));
check("no page errors", errors.length === 0, JSON.stringify(errors));
await browser.close();
stop(child);
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
