import { chromium } from "playwright-core";
import { execFileSync } from "node:child_process";
import { createInterface } from "node:readline";
import { start, stop, widgetSource } from "./harness.mjs";
import { builtinOnly } from "./chrome.mjs";
import { mkdtempSync, mkdirSync, copyFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const build = resolve(process.argv[2] || join(root, "_build/default"));
const shots = process.argv[3];
const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  if (!ok) console.log(`FAIL  ${name}${detail ? " — " + detail : ""}`);
};
const alive = (pid) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
};

const project = mkdtempSync(join(tmpdir(), "teaide-terminal-"));
mkdirSync(join(project, "widgets"));
mkdirSync(join(project, "src"));
writeFileSync(join(project, "README.md"), "# Terminal fixture\n");
writeFileSync(join(project, "src/main.ml"), 'let () = print_endline "fixture"\n');
writeFileSync(join(project, "fixture-marker.txt"), "marker\n");
writeFileSync(join(project, "widgets/Terminals.elm"), widgetSource(root, "72-Terminals.elm"));
copyFileSync(join(root, "demo/widgets/70-DevServer.elm"), join(project, "widgets/DevServer.elm"));
const child = start(join(build, "test/sandbox/sandbox.exe"), [project, join(build, "shell/www")], { stdio: ["ignore", "pipe", "inherit"] });
process.on("uncaughtException", (error) => {
  console.error(error);
  process.exit(1);
});
const url = await new Promise((r) => createInterface({ input: child.stdout }).once("line", r));
const browser = await chromium.launch({ channel: "chrome", headless: true });
const context = await browser.newContext({ viewport: { width: 1440, height: 1000 } });
const page = await context.newPage();
const errors = [];
page.on("pageerror", (e) => errors.push(String(e)));
page.on("console", (m) => m.type() === "error" && errors.push(m.text()));
await page.goto(builtinOnly(url));

const settled = (fn, arg, timeout = 15000) => page.waitForFunction(fn, arg, { timeout }).then(() => true, () => false);
const tool = (name, args) =>
  page.evaluate(
    async ({ name, args }) => {
      const token = new URL(location.href).searchParams.get("token");
      const socket = new WebSocket(`ws://${location.host}/ws?token=${token}`);
      await new Promise((opened) => (socket.onopen = opened));
      const call = `terminal-${Math.random().toString(16).slice(2)}`;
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
const result = async (name, args) => {
  const reply = await tool(name, args);
  return reply.kind === "tool.answered" ? reply.payload.result : { refused: reply.payload };
};
const until = async (probe, timeout = 15000) => {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await probe();
    if (value || Date.now() > deadline) return value;
    await new Promise((later) => setTimeout(later, 150));
  }
};
const panes = "#screen x-terminal .w-terminal-pane:not([hidden])";
const rows = (index = 0) =>
  page.evaluate(
    ({ panes, index }) => [...(document.querySelectorAll(panes)[index]?.querySelectorAll(".xterm-rows > div") ?? [])].map((row) => row.textContent.replace(/ /g, " ").trimEnd()),
    { panes, index },
  );
const shows = (wanted, index = 0, timeout = 10000) => until(async () => (await rows(index)).some((row) => wanted(row)), timeout);
const tabs = () => page.evaluate(() => [...document.querySelectorAll("#screen x-terminal cds-tab")].map((tab) => tab.textContent.trim()));
const command = (name) => page.locator(`#screen x-terminal cds-button[data-command=${name}]`).click();
const typed = async (text, index = 0) => {
  await page.locator(panes).nth(index).locator(".xterm-screen").click();
  await page.keyboard.type(text);
  await page.keyboard.press("Enter");
};
const sessions = async () => (await result("pty_list", {})).sessions ?? [];

check("the Terminal screen appears in the side navigation", await settled(() => [...document.querySelectorAll("cds-side-nav-link")].some((n) => /Terminal/.test(n.innerText)), null, 45000));
await page.locator("cds-side-nav-link", { hasText: "Terminal" }).click();
check("the screen draws an x-terminal with a tab bar", await settled(() => !!document.querySelector("#screen x-terminal cds-tabs"), null, 20000));
const first = await until(async () => (await sessions()).find((session) => session.command === null && session.state === "running"));
check("opening the screen starts a login shell session, listed by pty_list", !!first, JSON.stringify(await sessions()));
check("the tab is labelled with the shell", await until(async () => (await tabs())[0] === first?.title), JSON.stringify(await tabs()));
check("the shell prints its prompt into the terminal", await shows((row) => row.length > 0, 0, 15000));
if (shots) await page.screenshot({ path: join(shots, "terminal-prompt.png") });

await typed("echo hi");
check("typing echo hi shows hi", await shows((row) => row === "hi"), JSON.stringify(await rows()));
await typed("ls");
check("ls in the project shows its files", await shows((row) => row.includes("README.md") && row.includes("fixture-marker.txt") && row.includes("src")), JSON.stringify(await rows()));
const screen = await result("pty_screen", { id: first.id });
check("pty_screen has the same text and a cursor", screen.lines?.includes("hi") && screen.cursor?.row >= 1 && screen.buffer === "main", JSON.stringify(screen).slice(0, 400));

const opened = page.evaluate(
  () => new Promise((heard) => document.addEventListener("teaide-open-file", (event) => heard(event.detail), { once: true })),
);
const link = await page.evaluate((panes) => {
  const pane = document.querySelector(panes);
  for (const row of pane.querySelectorAll(".xterm-rows > div")) {
    const walker = document.createTreeWalker(row, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      const at = node.textContent.indexOf("README.md");
      if (at >= 0) {
        const range = document.createRange();
        range.setStart(node, at);
        range.setEnd(node, at + 4);
        const box = range.getBoundingClientRect();
        return { x: box.x + box.width / 2, y: box.y + box.height / 2 };
      }
    }
  }
  return null;
}, panes);
if (link) {
  await page.mouse.move(link.x, link.y);
  await page.waitForTimeout(300);
  await page.mouse.click(link.x, link.y);
}
const file = await Promise.race([opened, page.waitForTimeout(3000).then(() => null)]);
check("a file name in the output is a link that asks to open the file", file?.path === "README.md" && file?.line === 1, JSON.stringify(file));
check(
  "the link opens the file in the Code screen",
  await settled(() => !document.querySelector("#code")?.hidden && document.querySelector("#code-tabs")?.getAttribute("value") === "README.md", null, 10000),
);
await page.locator("cds-side-nav-link", { hasText: "Terminal" }).click();
await settled(() => document.querySelector("#code")?.hidden, null, 5000);
await page.locator(panes).first().locator(".xterm-screen").click();

const before = (await sessions()).find((session) => session.id === first.id);
await page.setViewportSize({ width: 1000, height: 700 });
const resized = await until(async () => {
  const now = (await sessions()).find((session) => session.id === first.id);
  return now && now.cols < before.cols && now.rows < before.rows ? now : null;
});
check("resizing the page resizes the session's terminal", !!resized, JSON.stringify({ before, after: (await sessions()).find((session) => session.id === first.id) }));
await typed("tput cols");
check("the shell sees the new width", await shows((row) => row === String(resized?.cols)), JSON.stringify(await rows()));
await page.setViewportSize({ width: 1440, height: 1000 });

const latency = await page.evaluate(async (id) => {
  const token = new URL(location.href).searchParams.get("token");
  const socket = new WebSocket(`ws://${location.host}/pty/${id}?token=${token}`);
  socket.binaryType = "arraybuffer";
  const decoder = new TextDecoder();
  let waiting = null;
  socket.onmessage = (message) => {
    if (typeof message.data !== "string" && waiting && decoder.decode(message.data).includes(waiting.char)) waiting.done(performance.now());
  };
  await new Promise((opened) => (socket.onopen = opened));
  await new Promise((r) => setTimeout(r, 500));
  const samples = [];
  for (const char of "abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwx") {
    const started = performance.now();
    const ended = await new Promise((done) => {
      waiting = { char, done };
      socket.send(new TextEncoder().encode(char));
    });
    samples.push(ended - started);
  }
  socket.send(new TextEncoder().encode("\u0015"));
  socket.close();
  samples.sort((a, b) => a - b);
  return { median: samples[samples.length >> 1], p95: samples[Math.floor(samples.length * 0.95)], max: samples[samples.length - 1] };
}, first.id);
check("a keystroke echoes over /pty in under 30 ms (median and p95)", latency.median < 30 && latency.p95 < 30, JSON.stringify(latency));
const drawn = await page.evaluate(async (panes) => {
  const pane = document.querySelector(panes);
  const target = pane.querySelector(".xterm-rows");
  pane.querySelector(".xterm-helper-textarea").focus();
  const samples = [];
  for (const char of "qwertyuiopqwertyuiop") {
    const started = performance.now();
    await new Promise((done) => {
      const observer = new MutationObserver(() => {
        if (target.textContent.includes(char)) {
          observer.disconnect();
          done();
        }
      });
      observer.observe(target, { childList: true, subtree: true, characterData: true });
      pane.querySelector(".xterm-helper-textarea").dispatchEvent(new KeyboardEvent("keydown", { key: char, code: `Key${char.toUpperCase()}`, keyCode: char.toUpperCase().charCodeAt(0), bubbles: true }));
    });
    samples.push(performance.now() - started);
  }
  pane.querySelector(".xterm-helper-textarea").dispatchEvent(new KeyboardEvent("keydown", { key: "u", code: "KeyU", ctrlKey: true, keyCode: 85, bubbles: true }));
  samples.sort((a, b) => a - b);
  return { median: samples[samples.length >> 1], p95: samples[Math.floor(samples.length * 0.95)], max: samples[samples.length - 1] };
}, panes);
check("a key pressed in the element is drawn back in under 30 ms (median)", drawn.median < 30, JSON.stringify(drawn));
console.log(`latency  socket echo median ${latency.median.toFixed(2)} ms, p95 ${latency.p95.toFixed(2)} ms; key to screen median ${drawn.median.toFixed(2)} ms, p95 ${drawn.p95.toFixed(2)} ms`);

await page.locator(panes).first().locator(".xterm-screen").click();
await page.keyboard.press("Meta+K");
check("Cmd+K clears the terminal", await until(async () => !(await rows()).includes("hi"), 5000), JSON.stringify(await rows()));
await page.evaluate((panes) => {
  const area = document.querySelector(panes).querySelector(".xterm-helper-textarea");
  const data = new DataTransfer();
  data.setData("text/plain", "echo pasted-text");
  area.dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }));
}, panes);
await page.keyboard.press("Enter");
check("pasting sends the text to the shell", await shows((row) => row === "pasted-text"), JSON.stringify(await rows()));

await command("new");
check("New terminal adds a second tab", await until(async () => (await tabs()).length === 2), JSON.stringify(await tabs()));
const second = await until(async () => (await sessions()).find((session) => session.id !== first.id && session.command === null && session.state === "running"));
check("the second tab runs its own session", !!second, JSON.stringify(await sessions()));
await shows((row) => row.length > 0);
await typed("echo second-tab");
check("the second tab shows what was typed in it", await shows((row) => row === "second-tab"), JSON.stringify(await rows()));
await page.locator("#screen x-terminal cds-tab").first().click();
check(
  "switching back to the first tab shows its own output",
  await until(async () => {
    const now = await rows();
    return now.includes("pasted-text") && !now.includes("second-tab");
  }),
  JSON.stringify(await rows()),
);

await command("split");
check("Split shows two panes side by side", await until(async () => (await page.locator(panes).count()) === 2), String(await page.locator(panes).count()));
const third = await until(async () => (await sessions()).find((session) => ![first.id, second?.id].includes(session.id) && session.command === null));
check("the split pane runs a third session", !!third, JSON.stringify(await sessions()));
await shows((row) => row.length > 0, 1);
await typed("echo right-pane", 1);
check("the right pane takes its own keys", await shows((row) => row === "right-pane", 1), JSON.stringify(await rows(1)));
const boxes = await page.evaluate((panes) => [...document.querySelectorAll(panes)].map((pane) => pane.getBoundingClientRect().x), panes);
check("the split panes sit side by side", boxes.length === 2 && boxes[1] > boxes[0] + 100, JSON.stringify(boxes));
if (shots) await page.screenshot({ path: join(shots, "terminal-split.png") });

const run = await result("pty_run", { command: "printf 'one\\ntwo\\n'; ls; exit 3", timeout: 10 });
check("pty_run through tool.call returns the transcript and exit code", run.exitCode === 3 && run.transcript?.includes("one\ntwo") && run.transcript?.includes("README.md") && run.timedOut === null, JSON.stringify(run));
const slow = await result("pty_run", { command: "sleep 30", timeout: 1 });
check("pty_run stops at its timeout", slow.exitCode === 124 && slow.timedOut?.seconds === 1, JSON.stringify(slow));
const missing = await tool("pty_write", { id: "t999", data: "x" });
check("an unknown session is refused with a typed code", missing.kind === "tool.refused" && JSON.stringify(missing.payload).includes("unknown_session"), JSON.stringify(missing));
const wrong = await tool("pty_open", { cols: 0 });
check("a bad size is refused with a typed code", wrong.kind === "tool.refused" && JSON.stringify(wrong.payload).includes("invalid_size"), JSON.stringify(wrong));
await result("pty_write", { id: first.id, data: "echo from-the-model\r" });
check("pty_write from a tool types into the session the person sees", await shows((row) => row === "from-the-model"), JSON.stringify(await rows()));

await page.reload();
await page.locator("cds-side-nav-link", { hasText: "Terminal" }).click({ timeout: 30000 });
check("after a reload the tabs come back", await until(async () => (await tabs()).length === 2, 20000), JSON.stringify(await tabs()));
check("after a reload the split comes back with both panes", await until(async () => (await page.locator(panes).count()) === 2), String(await page.locator(panes).count()));
check("after a reload the left pane keeps its scrollback", await shows((row) => row === "from-the-model", 0, 15000), JSON.stringify(await rows()));
check("after a reload the right pane keeps its scrollback", await shows((row) => row === "right-pane", 1), JSON.stringify(await rows(1)));
check("after a reload no session was opened again", (await sessions()).filter((session) => session.command === null).length === 3, JSON.stringify(await sessions()));
await typed("echo after-reload");
check("the reattached pane still takes keys", await shows((row) => row === "after-reload"), JSON.stringify(await rows()));
await page.locator("#screen x-terminal cds-tab").nth(1).click();
check("the second tab comes back with its own scrollback", await shows((row) => row === "second-tab"), JSON.stringify(await rows()));
await page.locator("#screen x-terminal cds-tab").nth(0).click();
await until(async () => (await page.locator(panes).count()) === 2);

await page.locator(panes).nth(1).locator(".xterm-screen").click();
await command("close");
check("closing the focused pane ends its session", await until(async () => !(await sessions()).some((session) => session.id === third?.id)), JSON.stringify(await sessions()));
check("the tab goes back to one pane", await until(async () => (await page.locator(panes).count()) === 1), String(await page.locator(panes).count()));

const started = await result("start_process", { name: "ticker", command: "while true; do echo tick-$((n=n+1)); sleep 0.3; done" });
check("start_process names the process's terminal session", typeof started.session === "string", JSON.stringify(started));
const listed = await until(async () => (await result("list_processes", {})).processes?.find((one) => one.name === "ticker" && one.state === "running"));
check("list_processes carries the session too", listed?.session === started.session, JSON.stringify(listed));
check("the process shows up in pty_list as its session", (await sessions()).some((session) => session.id === started.session && session.process === "ticker"), JSON.stringify(await sessions()));
const open = page.locator("#screen .cds--page-header cds-button", { hasText: "Open ticker" });
check("the Terminal screen offers to open the running process", await until(async () => (await open.count()) === 1, 10000));
await open.click();
check("opening the process attaches a tab to its terminal", await until(async () => (await tabs()).length === 3), JSON.stringify(await tabs()));
check("the process tab shows its live output", await shows((row) => /^tick-\d+$/.test(row), 0, 10000), JSON.stringify(await rows()));
await page.locator(panes).first().locator(".xterm-screen").click();
await page.keyboard.press("Control+C");
const interrupted = await until(async () => (await result("list_processes", {})).processes?.find((one) => one.name === "ticker" && one.state !== "running"), 10000);
check("Ctrl+C in the process's terminal reaches the process", !!interrupted, JSON.stringify(await result("list_processes", {})));
check("the tab says the session ended", await shows((row) => row.includes("The session ended"), 0, 5000), JSON.stringify(await rows()));

await page.locator("cds-side-nav-link", { hasText: "Widgets" }).click();
await result("start_process", { name: "ticker", command: "while true; do echo tock-$((n=n+1)); sleep 0.3; done" });
const devServer = page.locator("#w-DevServer");
await until(async () => (await devServer.count()) > 0, 20000);
await devServer.scrollIntoViewIfNeeded().catch(() => {});
const openTerminal = devServer.locator("cds-link", { hasText: "Open its terminal" });
check("the DevServer widget offers the process's terminal", await until(async () => (await openTerminal.count()) === 1, 15000));
await openTerminal.click();
check(
  "the DevServer widget shows the process's live terminal",
  await settled(() => [...(document.querySelectorAll("#w-DevServer x-terminal .xterm-rows > div") ?? [])].some((row) => /tock-\d+/.test(row.textContent)), null, 15000),
);
if (shots) await devServer.screenshot({ path: join(shots, "terminal-devserver.png") }).catch(() => {});
await result("stop_process", { name: "ticker" });

const shells = (await sessions()).filter((session) => session.state === "running").map((session) => session.pid);
check("no page errors", errors.length === 0, JSON.stringify(errors));
await browser.close();
stop(child);
check("every session is killed when the core exits", await until(async () => !shells.some(alive), 15000), JSON.stringify(shells.filter(alive)));
const left = execFileSync("sh", ["-c", `ps -A -o pid=,command= | grep -F "${project}" | grep -v grep || true`]).toString().trim();
check("nothing started in the project outlives the core", left === "", left);
for (const r of results) if (r.ok) console.log(`ok    ${r.name}`);
process.exit(results.every((r) => r.ok) ? 0 : 1);
